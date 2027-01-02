require 'rails_helper'

RSpec.describe RepresentativeService do
  let!(:service_provider) { register_representative_service(friendly_name: 'Benefits') }

  it 'has what is registered, by name' do
    first = register_representative_service(friendly_name: 'Archives')
    register_representative_service(active: false)
    create(:service_provider)

    expect(described_class.all.map(&:issuer)).to eq([first.issuer, service_provider.issuer])
  end

  it 'finds a registered service and no other' do
    expect(described_class.find(service_provider.issuer).name).to eq('Benefits')
    expect(described_class.find(create(:service_provider).issuer)).to be_nil
    expect(described_class.find(nil)).to be_nil
  end

  it 'has no services while representatives are turned off' do
    allow(IdentityConfig.store).to receive(:representatives_enabled).and_return(false)

    expect(described_class.all).to be_empty
    expect(described_class.find(service_provider.issuer)).to be_nil
  end

  it 'describes a scope in the current language, or else in English' do
    service = described_class.find(service_provider.issuer)

    expect(service.description('records:read')).to eq('See your records')
    I18n.with_locale(:es) do
      expect(service.description('records:read')).to eq('Ver sus registros')
      expect(service.description('records:file')).to eq('File for you')
    end
  end
end
