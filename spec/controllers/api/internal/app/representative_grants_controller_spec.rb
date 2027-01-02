require 'rails_helper'

RSpec.describe Api::Internal::App::RepresentativeGrantsController do
  let(:representative) { create(:user, :proofed) }
  let(:person) { create(:user, :proofed) }
  let(:user) { person }
  let(:service) { register_representative_service(friendly_name: 'Benefits') }
  let(:issuer) { service.issuer }

  before do
    create(:service_provider_identity, user: person, service_provider_record: service)
    stub_analytics
    sign_in(user)
  end

  # Signs in with a password, which unlocks the name that was verified.
  def sign_in(user, first_name: 'Jordan', last_name: 'Rivera')
    stub_sign_in(user)
    return if !user.active_profile

    Pii::Cacher.new(user, controller.user_session)
      .save_decrypted_pii({ first_name:, last_name: }, user.active_profile.id)
  end

  def json
    JSON.parse(response.body, symbolize_names: true)
  end

  describe '#create' do
    let(:user) { representative }

    before { sign_in(representative, first_name: 'Dana', last_name: 'Cruz') }

    def request_grant(service: issuer, scopes: %w[records:read])
      post :create, params: { service:, scopes: }, as: :json
    end

    it 'gives the representative a code to hand over' do
      request_grant

      expect(response.status).to eq(201)
      grant = representative.grants_as_representative.sole
      expect(json).to include(
        id: grant.uuid,
        service: {
          id: issuer,
          name: 'Benefits',
          scopes: [{ id: 'records:read', description: 'See your records' }],
        },
        name: nil,
        approved_at: nil,
      )
      expect(RepresentativeGrant.waiting_for(json[:code])).to eq(grant)
      expect(grant.representative_name).to eq('Dana Cruz')
      expect(response.headers['X-CSRF-Token']).to be_kind_of(String)
      expect(@analytics).to have_logged_event(
        :representative_grant_requested,
        success: true,
        issuer:,
        grant_id: grant.uuid,
        scopes: %w[records:read],
      )
    end

    it 'refuses a service or a scope that is not registered' do
      request_grant(service: create(:service_provider).issuer)
      expect(response.status).to eq(422)
      expect(json).to eq(error: 'unknown_service')

      request_grant(scopes: %w[records:read records:delete])
      expect(json).to eq(error: 'unknown_scope')

      request_grant(scopes: [])
      expect(json).to eq(error: 'unknown_scope')

      request_grant(scopes: ['records:read', false])
      expect(json).to eq(error: 'unknown_scope')
      expect(RepresentativeGrant.count).to eq(0)
    end

    it 'limits how many requests can wait at once' do
      create_list(
        :representative_grant, RepresentativeGrant::MAX_WAITING, representative:, issuer:
      )
      request_grant

      expect(json).to eq(error: 'too_many_waiting')
    end

    context 'when the identity is not verified' do
      let(:representative) { create(:user, :fully_registered) }

      it 'refuses' do
        request_grant

        expect(response.status).to eq(422)
        expect(json).to eq(error: 'not_verified')
      end
    end
  end

  describe '#lookup' do
    let!(:grant) { create(:representative_grant, representative:, issuer:, code: 'ABCD2345') }

    def look_up(code = 'abcd 2345')
      post :lookup, params: { code: }, as: :json
    end

    it 'shows who is asking, and for what' do
      look_up

      expect(response.status).to eq(200)
      expect(json).to include(
        id: grant.uuid,
        name: 'Dana Cruz',
        service: include(name: 'Benefits'),
      )
      expect(@analytics).to have_logged_event(
        :representative_grant_code_entered,
        success: true,
        issuer:,
        grant_id: grant.uuid,
      )
    end

    it 'stops after too many wrong codes' do
      IdentityConfig.store.representative_code_max_attempts.times do
        look_up('ABCD2346')
        expect(json).to eq(error: 'unknown_code')
      end
      look_up

      expect(response.status).to eq(422)
      expect(json).to eq(error: 'rate_limited')
    end

    it 'refuses a person who has never signed in to the service' do
      person.identities.sole.update!(deleted_at: Time.zone.now)
      look_up

      expect(json).to eq(error: 'unknown_to_service')
    end

    context "with the representative's own code" do
      let(:user) { representative }

      it 'refuses' do
        look_up

        expect(json).to eq(error: 'own_request')
      end
    end
  end

  describe '#approve' do
    let!(:grant) do
      create(
        :representative_grant,
        representative:, issuer:, code: 'ABCD2345', scopes: %w[records:read records:file],
      )
    end

    def approve(scopes: %w[records:read], days: 30)
      post :approve, params: { code: 'ABCD2345', scopes:, days: }, as: :json
    end

    it 'lets the representative act for the person, for what they chose and for as long' do
      freeze_time { approve }

      expect(response.status).to eq(200)
      expect(grant.reload).to have_attributes(
        active?: true,
        person:,
        person_name: 'Jordan Rivera',
        scopes: %w[records:read],
        expires_at: be_within(5.seconds).of(30.days.from_now),
      )
      expect(person.events.pluck(:event_type)).to include('representative_added')
      expect_delivered_email(
        to: [person.email_addresses.first.email],
        subject: t('user_mailer.representative_added.subject', service: 'Benefits'),
      )
      expect(@analytics).to have_logged_event(
        :representative_grant_approved,
        success: true,
        issuer:,
        grant_id: grant.uuid,
        scopes: %w[records:read],
        days: 30,
      )
    end

    it 'refuses more than was asked, and a time that is not allowed' do
      approve(scopes: %w[records:read records:delete])
      expect(json).to eq(error: 'unknown_scope')

      approve(scopes: ['records:read', false])
      expect(json).to eq(error: 'unknown_scope')

      [0, 366, '30', nil].each do |days|
        approve(days:)
        expect(json).to eq(error: 'invalid_days')
      end
      expect(grant.reload.waiting?).to eq(true)
    end

    it 'needs a recent sign-in' do
      expire_reauthn_window
      approve

      expect(response.status).to eq(401)
      expect(grant.reload.waiting?).to eq(true)
    end
  end

  describe '#index' do
    it "lists the person's representatives, the people they act for, and the services" do
      last_used_at = Time.zone.now.change(usec: 0)
      representing = create(:representative_grant, :approved, person:, issuer:, last_used_at:)
      represented = create(:representative_grant, :approved, representative: person, issuer:)
      waiting = create(:representative_grant, representative: person, issuer:)
      create(:representative_grant, :approved, person:, issuer:, ended_at: Time.zone.now)
      create(:representative_grant, :approved, issuer:)

      get :index, format: :json

      expect(json[:services].sole).to include(id: issuer, name: 'Benefits')
      expect(json[:representatives].sole).to include(
        id: representing.uuid, name: 'Dana Cruz', last_used_at: last_used_at.as_json,
      )
      expect(json[:people].map { it.slice(:id, :name) }).to match_array(
        [{ id: represented.uuid, name: 'Jordan Rivera' }, { id: waiting.uuid, name: nil }],
      )
    end
  end

  describe '#destroy' do
    let!(:grant) { create(:representative_grant, :approved, representative:, person:, issuer:) }

    it 'lets the person end it' do
      delete :destroy, params: { id: grant.uuid }, as: :json

      expect(response.status).to eq(204)
      expect(grant.reload.active?).to eq(false)
      expect(person.events.pluck(:event_type)).to include('representative_removed')
      expect(@analytics).to have_logged_event(
        :representative_grant_ended,
        issuer:,
        grant_id: grant.uuid,
        ended_by: 'person',
      )
    end

    context 'as the representative' do
      let(:user) { representative }

      it "ends it, and tells the person without the representative's device" do
        delete :destroy, params: { id: grant.uuid }, as: :json

        expect(grant.reload.active?).to eq(false)
        event = person.events.representative_removed.sole
        expect(event).to have_attributes(device: nil, ip: nil)
        expect(representative.events).to be_empty
      end
    end

    context 'as anyone else' do
      let(:user) { create(:user) }

      it 'does not find it' do
        delete :destroy, params: { id: grant.uuid }, as: :json

        expect(response.status).to eq(404)
        expect(grant.reload.active?).to eq(true)
      end
    end
  end

  it 'answers unauthorized before the second factor' do
    stub_sign_in_before_2fa(person)
    get :index, format: :json

    expect(response.status).to eq(401)
  end

  it 'is not found with the feature off' do
    allow(IdentityConfig.store).to receive(:representatives_enabled).and_return(false)
    get :index, format: :json

    expect(response.status).to eq(404)
  end
end
