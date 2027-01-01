require 'rails_helper'

RSpec.describe Funnel::DocAuth::RegisterStep do
  let(:user) { create(:user) }
  let(:issuer) { 'urn:gov:gsa:openidconnect:sp:test' }

  subject(:register_step) { described_class.new(user.id, issuer) }

  def doc_auth_log
    DocAuthLog.find_by(user_id: user.id)
  end

  it 'does not create a log for a step after the welcome step' do
    register_step.call('ssn', :view, true)

    expect(doc_auth_log).to be_nil
  end

  context 'after the welcome step' do
    before { register_step.call('welcome', :view, true) }

    it 'records a view of the document capture step' do
      register_step.call('document_capture', :view, true)

      expect(doc_auth_log.document_capture_view_at).to be_present
      expect(doc_auth_log.document_capture_view_count).to eq(1)
    end

    %w[
      socure_document_capture
      hybrid_mobile_socure_document_capture
      incode_document_capture
    ].each do |token|
      it "records a view of #{token} as the document capture step" do
        register_step.call(token, :view, true)

        expect(doc_auth_log.document_capture_view_at).to be_present
        expect(doc_auth_log.document_capture_view_count).to eq(1)
        expect(doc_auth_log.issuer).to eq(issuer)
      end

      it "records a submission of #{token} as the document capture step" do
        register_step.call(token, :update, true)

        expect(doc_auth_log.document_capture_submit_count).to eq(1)
        expect(doc_auth_log.document_capture_submit_at).to be_present
      end
    end

    it 'ignores a step that is not in the allowlist' do
      expect { register_step.call('not_a_step', :view, true) }
        .not_to(change { doc_auth_log.reload.attributes })
    end
  end
end
