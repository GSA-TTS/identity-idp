# frozen_string_literal: true

module RepresentativesHelper
  # Turns representatives on, and registers a service where people can have one.
  # @return [ServiceProvider]
  def register_representative_service(**attributes)
    service_provider = create(:service_provider, :active, **attributes)
    allow(IdentityConfig.store).to receive(:representatives_enabled).and_return(true)
    allow(IdentityConfig.store).to receive(:representative_services).and_return(
      IdentityConfig.store.representative_services.merge(
        service_provider.issuer => {
          'records:read' => { 'en' => 'See your records', 'es' => 'Ver sus registros' },
          'records:file' => { 'en' => 'File for you' },
        },
      ),
    )
    service_provider
  end
end

RSpec.configure { |config| config.include RepresentativesHelper }
