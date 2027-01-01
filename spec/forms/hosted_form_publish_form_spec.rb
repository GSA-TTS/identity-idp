require 'rails_helper'

RSpec.describe HostedFormPublishForm do
  let(:service_provider) { create(:service_provider, :active, :idv) }
  let(:agency) { HostedForms::Agency.new(service_provider) }
  let(:uuid) { SecureRandom.uuid }
  let(:form) do
    {
      '$schema' => described_class::SCHEMA,
      'name' => 'Weekly claim',
      'fields' => [{ 'name' => 'worked', 'type' => 'yesno' }],
    }
  end
  let(:version) do
    {
      number: 1,
      definition: form.to_json,
      acr_values: Saml::Idp::Constants::IAL_VERIFIED_ACR,
      prefill: [],
      retention_days: 30,
      sign_in_again: false,
    }
  end

  before do
    allow(IdentityConfig.store).to receive(:hosted_forms_allowed_issuers)
      .and_return([service_provider.issuer])
    create(:hosted_form_key, issuer: service_provider.issuer)
  end

  def publish(retired: false, **changes)
    described_class.new(
      agency:, uuid:, version: version.merge(changes), retired:,
    ).submit
  end

  def refusal(**changes)
    result = publish(**changes)
    expect(result.success?).to eq(false)
    expect(HostedFormVersion.count).to eq(0)
    result.to_h[:error_details]
  end

  it 'keeps the definition exactly as it was sent' do
    spaced = JSON.pretty_generate(form)
    result = publish(definition: spaced)

    expect(result.to_h).to eq(
      success: true, issuer: agency.issuer, form_id: uuid, form_version: 1, retired: false,
    )
    expect(HostedForm.find_by(uuid:).open_version).to have_attributes(
      name: 'Weekly claim', definition: spaced, retention_days: 30,
    )
  end

  it 'takes each newer version, and the same one again' do
    publish
    expect(publish.success?).to eq(true)
    expect(publish(number: 3, retention_days: 7).success?).to eq(true)

    expect(HostedForm.find_by(uuid:).versions.pluck(:number)).to eq([1, 3])
    expect(HostedForm.find_by(uuid:).open_version.number).to eq(3)
  end

  it 'never changes a version that people may have filled in' do
    publish
    {
      definition: form.merge('name' => 'Another').to_json,
      retention_days: 7,
      sign_in_again: true,
      acr_values: Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
      prefill: ['email'],
    }.each do |name, value|
      result = publish(name => value)
      expect(result.to_h[:error_details]).to eq(number: { published: true })
    end

    publish(number: 3)
    expect(publish(number: 2).to_h[:error_details]).to eq(number: { not_newer: true })
  end

  it 'retires a form, and opens it again with the next version' do
    publish
    retired = described_class.new(agency:, uuid:, retired: true).submit
    expect(retired.success?).to eq(true)
    expect(HostedForm.find_by(uuid:).open_version).to be_nil

    publish(number: 2)
    expect(HostedForm.find_by(uuid:).open_version.number).to eq(2)
  end

  it 'does not touch another agency’s form' do
    theirs = create(:hosted_form, uuid:)

    expect(publish.to_h[:error_details]).to eq(id: { taken: true })
    expect(described_class.new(agency:, uuid:, retired: true).submit.success?).to eq(false)
    expect(theirs.reload).to_not be_retired
  end

  it 'needs an agency that may publish and has a key' do
    HostedFormKey.delete_all
    expect(refusal).to eq(keys: { missing: true })

    allow(IdentityConfig.store).to receive(:hosted_forms_allowed_issuers).and_return([])
    expect(refusal).to eq(issuer: { not_allowed: true }, keys: { missing: true })
  end

  it 'needs a version the first time, and an ID that is a UUID' do
    expect(described_class.new(agency:, uuid:).submit.to_h[:error_details])
      .to eq(version: { blank: true })
    expect(described_class.new(agency:, uuid: 'weekly', version:).submit.to_h[:error_details])
      .to eq(id: { invalid: true })
  end

  it 'refuses a definition it could not serve' do
    [
      nil,
      form,
      'not json',
      '[]',
      form.except('$schema').to_json,
      form.merge('$schema' => 'https://example.gov/other.json').to_json,
      form.except('name').to_json,
      form.merge('name' => 'a' * 201).to_json,
      form.merge('fields' => []).to_json,
      form.merge('notice' => 'a' * 400_000).to_json,
    ].each do |definition|
      expect(refusal(definition:)).to eq(definition: { invalid: true })
    end
  end

  it 'refuses a form that cannot be sent from one phone' do
    [
      form.merge('finish' => 'ink'),
      form.merge('finish' => 'notary'),
      form.merge('signers' => [{ 'who' => 'Spouse', 'name' => 'spouse' }]),
    ].each do |definition|
      expect(refusal(definition: definition.to_json)).to eq(definition: { not_sendable: true })
    end

    expect(publish(definition: form.merge('finish' => 'sealed').to_json).success?).to eq(true)
  end

  it 'refuses a fact that Login.gov does not have, wherever it is in the form' do
    definition = form.merge(
      'fields' => [
        {
          'name' => 'married',
          'type' => 'yesno',
          'then' => [{ 'name' => 'spouse', 'type' => 'fact', 'fact' => 'SpouseName' }],
        },
      ],
    ).to_json

    expect(refusal(definition:)).to eq(definition: { unknown_fact: true })
  end

  it 'needs the form to ask for what its facts are made of' do
    definition = form.merge(
      'fields' => [
        {
          'name' => 'you',
          'type' => 'section',
          'fields' => [{ 'name' => 'name', 'type' => 'fact', 'fact' => 'FullName' }],
        },
      ],
    ).to_json

    expect(refusal(definition:, prefill: ['given_name'])).to eq(prefill: { incomplete: true })
    expect(publish(definition:, prefill: %w[given_name family_name]).success?).to eq(true)
  end

  it 'only shares verified information when the form needs a verified person' do
    acr_values = Saml::Idp::Constants::IAL_AUTH_ONLY_ACR

    expect(refusal(acr_values:, prefill: ['birthdate'])).to eq(prefill: { unverified: true })
    expect(refusal(prefill: ['passport_number'])).to eq(prefill: { invalid: true })
    expect(refusal(prefill: 'email')).to eq(prefill: { invalid: true })
    expect(publish(acr_values:, prefill: ['email']).success?).to eq(true)
  end

  it 'holds an agency to the level its integration is allowed' do
    service_provider.update!(ial: 1)

    expect(refusal).to eq(acr_values: { not_allowed: true })
    expect(refusal(acr_values: 'urn:acr.login.gov:verified-facial-match-required'))
      .to eq(acr_values: { invalid: true })
  end

  it 'refuses settings that are out of range' do
    [0, 91, '30', nil].each do |retention_days|
      expect(refusal(retention_days:)).to eq(retention_days: { invalid: true })
    end
    [0, -1, '1', nil].each do |number|
      expect(refusal(number:)).to include(number: { invalid: true })
    end
    expect(refusal(sign_in_again: 'yes')).to eq(sign_in_again: { invalid: true })
  end
end
