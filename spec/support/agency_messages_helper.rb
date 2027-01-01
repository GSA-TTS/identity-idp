# frozen_string_literal: true

module AgencyMessagesHelper
  # Registers a system of a new agency. With a user, that person has signed in to the agency.
  # @return [ServiceProvider]
  def register_message_sender(user: nil, signing_key: new_sealing_key)
    sender = create(:service_provider, :active)
    allow(IdentityConfig.store).to receive(:agency_messages_senders).and_return(
      IdentityConfig.store.agency_messages_senders.merge(
        sender.issuer => {
          'key' => public_jwk_for(signing_key).stringify_keys,
          'templates' => {
            'letter-ready' => {
              'category' => 'status',
              'title' => { 'en' => 'A letter is ready', 'es' => 'Una carta está lista' },
            },
          },
        },
      ),
    )
    if user
      service_provider_record = create(:service_provider, agency: sender.agency)
      create(:service_provider_identity, user:, service_provider_record:)
    end
    sender
  end
end

RSpec.configure { |config| config.include AgencyMessagesHelper }
