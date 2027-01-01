require 'rails_helper'

# spec/requests/api/agency_messages_spec.rb covers what goes through. These are the refusals.
RSpec.describe AgencyMessageForm do
  let(:user) { create(:user) }
  let(:service_provider) { register_message_sender(user:) }
  let(:recipient) do
    AgencyIdentity.create!(user:, agency: service_provider.agency, uuid: SecureRandom.uuid).uuid
  end
  let(:params) do
    {
      sender: AgencyMessageSender.find(service_provider),
      idempotency_key: SecureRandom.uuid,
      request_digest: 'digest',
      recipient:,
      template: 'letter-ready',
      envelopes: {},
    }
  end

  {
    { idempotency_key: nil } => 'no_idempotency_key',
    { idempotency_key: '1234567' } => 'no_idempotency_key',
    { template: 'unregistered' } => 'unknown_template',
    { template: nil } => 'unknown_template',
    { reference: 'Jordan Rivera' } => 'bad_reference',
    { recipient: SecureRandom.uuid } => 'unknown_recipient',
    { recipient: nil } => 'unknown_recipient',
    { envelopes: nil } => 'bad_envelope',
  }.each do |changes, code|
    it "refuses #{changes} with #{code}" do
      result = described_class.new(**params, **changes).submit

      expect(result.first_error_message).to eq(code)
      expect(AgencyMessage.count).to eq(0)
    end
  end

  it 'saves one message when the same request arrives twice at once' do
    first = described_class.new(**params)
    other = described_class.new(**params)
    allow(AgencyMessage).to receive(:find_by).and_wrap_original do |find_by, *args|
      found = find_by.call(*args)
      # The other request gets in between this one's look for an earlier message and its save.
      late, other = other, nil
      late&.submit
      found
    end

    expect(first.submit).to be_success
    expect(first.replayed?).to eq(true)
    expect(AgencyMessage.count).to eq(1)
  end
end
