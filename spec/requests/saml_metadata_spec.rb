require 'rails_helper'

RSpec.describe 'SAML metadata without a year' do
  let(:enabled) { true }
  let(:key_2026) { SamlEndpoint::SAML_YEAR_SECRET_KEYS['2026'] }
  let(:key_2027) { OpenSSL::PKey::RSA.new(2048) }
  let(:cert_2026) { build_cert(key_2026, Time.zone.parse('2027-04-01T00:00:00Z')) }
  let(:cert_2027) { build_cert(key_2027, Time.zone.parse('2028-04-01T00:00:00Z')) }
  let(:switch_at) { Time.zone.parse('2027-03-02T15:00:00Z') }
  let(:configs) do
    [{ suffix: '2026' }, { suffix: '2027', metadata_starts_at: switch_at.iso8601 }]
  end
  let(:metadata) { Nokogiri::XML(response.body, &:strict).remove_namespaces! }
  let(:idp) { metadata.at_xpath('/EntityDescriptor/IDPSSODescriptor') }
  let(:listed_certs) { idp.xpath('KeyDescriptor[@use="signing"]//X509Certificate').map(&:text) }

  before do
    allow(IdentityConfig.store).to receive(:saml_metadata_without_year_enabled).and_return(enabled)
    allow(IdentityConfig.store).to receive(:saml_endpoint_configs).and_return(configs)
    stub_const('SamlEndpoint::SAML_YEARS', %w[2026 2027])
    stub_const(
      'SamlEndpoint::METADATA_START_TIMES',
      SamlEndpoint.build_metadata_start_times,
    )
    stub_const(
      'SamlEndpoint::SAML_YEAR_CERTS',
      { '2026' => cert_2026.to_pem, '2027' => cert_2027.to_pem },
    )
    stub_const('SamlEndpoint::SAML_YEAR_SECRET_KEYS', { '2026' => key_2026, '2027' => key_2027 })
  end

  def build_cert(key, not_after)
    OpenSSL::X509::Certificate.new.tap do |cert|
      cert.version = 2
      cert.serial = 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=saml.example')
      cert.public_key = key.public_key
      cert.not_before = not_after - 15.months
      cert.not_after = not_after
      cert.sign(key, OpenSSL::Digest.new('SHA256'))
    end
  end

  def base64(cert)
    Base64.strict_encode64(cert.to_der)
  end

  def locations(name)
    idp.xpath(name).map { |node| [node['Binding'].split(':').last, URI(node['Location']).path] }
  end

  def signed_by?(cert)
    XMLSecurity::SignedDocument.new(response.body).validate_document(
      OpenSSL::Digest::SHA256.hexdigest(cert.to_der),
      true,
      fingerprint_alg: XMLSecurity::Document::SHA256,
    )
  end

  context 'when it is turned off' do
    let(:enabled) { false }

    it 'answers that the year is missing' do
      get '/api/saml/metadata'

      expect(response).to be_bad_request
      expect(response.body).to eq('Invalid Year')
    end
  end

  context 'before the new year starts' do
    before { travel_to(switch_at - 1.second) { get '/api/saml/metadata' } }

    it 'lists the certificate in use first, then the next one' do
      expect(response).to be_ok
      expect(response.media_type).to eq('text/xml')
      expect(listed_certs).to eq([base64(cert_2026), base64(cert_2027)])
    end

    it 'has the sign-in and logout addresses of the year in use' do
      expect(locations('SingleSignOnService')).to eq(
        [['HTTP-POST', '/api/saml/auth2026'], ['HTTP-Redirect', '/api/saml/auth2026']],
      )
      expect(locations('SingleLogoutService')).to eq(
        [['HTTP-POST', '/api/saml/logout2026'], ['HTTP-Redirect', '/api/saml/logout2026']],
      )
    end

    it 'says how long it is valid and when to read it again' do
      expect(metadata.root['validUntil']).to eq('2027-04-01T00:00:00Z')
      expect(metadata.root['cacheDuration']).to eq('P1D')
    end

    it 'is signed with the key in use' do
      expect(signed_by?(cert_2026)).to eq(true)
      expect(signed_by?(cert_2027)).to eq(false)
    end

    it 'follows the SAML metadata schema' do
      schema_dir = File.join(Gem.loaded_specs['ruby-saml'].full_gem_path, 'lib/schemas')
      schema = Dir.chdir(schema_dir) do
        Nokogiri::XML::Schema(File.read('saml-schema-metadata-2.0.xsd'))
      end

      expect(schema.validate(Nokogiri::XML(response.body)).map(&:message)).to eq([])
    end

    it 'gives SAML software both certificates and the addresses' do
      settings = OneLogin::RubySaml::IdpMetadataParser.new.parse_to_hash(response.body)

      expect(settings[:idp_cert_multi][:signing]).to eq([base64(cert_2026), base64(cert_2027)])
      expect(settings[:idp_sso_service_url]).to end_with('/api/saml/auth2026')
      expect(settings[:idp_slo_service_url]).to end_with('/api/saml/logout2026')
    end
  end

  context 'when the new year has started' do
    before { travel_to(switch_at + 1.second) { get '/api/saml/metadata' } }

    it 'uses the key, dates and addresses of the new year' do
      expect(signed_by?(cert_2027)).to eq(true)
      expect(metadata.root['validUntil']).to eq('2028-04-01T00:00:00Z')
      expect(locations('SingleSignOnService').map(&:last).uniq).to eq(['/api/saml/auth2027'])
      expect(locations('SingleLogoutService').map(&:last).uniq).to eq(['/api/saml/logout2027'])
    end

    it 'still lists the old certificate, for people who are in the middle of signing in' do
      expect(listed_certs).to eq([base64(cert_2027), base64(cert_2026)])
    end
  end

  it 'stops listing the old certificate when it expires' do
    travel_to(cert_2026.not_after + 1.second) { get '/api/saml/metadata' }

    expect(listed_certs).to eq([base64(cert_2027)])
  end

  context 'when the new year has no start time' do
    let(:configs) { [{ suffix: '2026' }, { suffix: '2027' }] }

    it 'lists its certificate and keeps using the old year' do
      travel_to(switch_at + 1.week) { get '/api/saml/metadata' }

      expect(listed_certs).to eq([base64(cert_2026), base64(cert_2027)])
      expect(signed_by?(cert_2026)).to eq(true)
    end
  end

  it 'has the same entity ID as the yearly file, and leaves that file as it was' do
    get '/api/saml/metadata'
    entity_id = metadata.root['entityID']
    get '/api/saml/metadata2026'
    yearly = Nokogiri::XML(response.body).remove_namespaces!

    expect(yearly.root['entityID']).to eq(entity_id)
    expect(yearly.root['validUntil']).to be_nil
    expect(yearly.xpath('//SingleLogoutService')).to be_empty
    expect(yearly.xpath('//IDPSSODescriptor/KeyDescriptor').length).to eq(1)
  end
end
