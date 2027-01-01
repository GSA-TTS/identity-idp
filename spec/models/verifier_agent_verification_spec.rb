require 'rails_helper'

RSpec.describe VerifierAgentVerification do
  describe 'what the document said' do
    let(:verification) { create(:verifier_agent_verification) }
    let(:held) { VerifierAgents::HeldEvidence.load(verification) }

    before { VerifierAgents::HeldEvidence.store(verification, { first_name: 'Sample' }) }

    it 'is kept while the verification is open' do
      verification.update!(attested_at: Time.zone.now)

      expect(held).to eq(first_name: 'Sample')
    end

    {
      'is cancelled' => ->(verification) { verification.cancel! },
      'times out' => ->(verification) { verification.expire! },
      'is stopped for review' => ->(verification) { verification.stop_for_review! },
      'is flagged' => ->(verification) { verification.flag_fraud!('other') },
    }.each do |ending, finish|
      it "is deleted when the verification #{ending}" do
        finish.call(verification)

        expect(held).to be_nil
      end
    end
  end
end
