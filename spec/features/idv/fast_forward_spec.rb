require 'rails_helper'

# Specs tagged :skip_earlier_idv_steps start partway through identity verification. This checks that
# they start from what the earlier pages really leave behind. If it fails after a change to one of
# those pages, update IdvFastForwardHelper to match.
RSpec.feature 'starting partway through identity verification', :js do
  include IdvStepHelper

  # Times and identifiers that differ every time
  let(:varying) do
    %w[
      applicant.consent_given_at
      applicant.uuid
      document_capture_session_uuid
      idv_consent_given_at
      proofing_started_at
      threatmetrix_session_id
    ]
  end

  def saved_state
    user_session = nil
    Warden.on_next_request { |proxy| user_session = proxy.session(:user).to_h.deep_dup }
    visit page.current_path

    idv = flatten(JSON.parse(user_session['idv'].to_json)).compact
    record = DocumentCaptureSession.find_by(uuid: idv['document_capture_session_uuid'])
    {
      session: idv.to_h { |key, value| [key, varying.include?(key) ? 'present' : value] },
      document_capture_session: record.attributes.slice('issuer', 'document_type_requested'),
      doc_auth_log: DocAuthLog.find_by(user_id: record.user_id).attributes.except(
        'id', 'user_id', 'created_at', 'updated_at'
      ).select { |_key, value| value.present? && value != 0 }
        .to_h { |key, value| [key, comparable_log_value(key, value)] },
    }
  end

  # These pages reload while they wait for a result, so how often they are viewed varies
  let(:varying_log_counts) { %w[verify_view_count verify_phone_view_count] }

  def comparable_log_value(key, value)
    key.end_with?('_at') || varying_log_counts.include?(key) ? 'present' : value
  end

  def flatten(hash, prefix = nil)
    hash.each_with_object({}) do |(key, value), result|
      name = [prefix, key].compact.join('.')
      value.is_a?(Hash) ? result.merge!(flatten(value, name)) : result[name] = value
    end
  end

  {
    document_capture: :complete_doc_auth_steps_before_document_capture_step,
    ssn: :complete_doc_auth_steps_before_ssn_step,
    verify_info: :complete_doc_auth_steps_before_verify_step,
    phone: :complete_all_doc_auth_steps,
  }.each do |step, walk|
    it "leaves the same session at #{step} as clicking through every page" do
      path = public_send(IdvFastForwardHelper::FAST_FORWARD_PATHS[step])
      visit_idp_from_sp_with_ial2(:oidc)
      sign_in_and_2fa_user
      send(walk)
      expect(page).to have_current_path(path)
      walked = saved_state

      Capybara.reset_sessions!
      visit_idp_from_sp_with_ial2(:oidc)
      sign_in_and_2fa_user
      fast_forward_idv_to(step)
      expect(page).to have_current_path(path)

      expect(saved_state).to eq(walked)
    end
  end
end
