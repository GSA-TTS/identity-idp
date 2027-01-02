# frozen_string_literal: true

namespace :socure_riskos do
  desc 'Check that RiskOS accepts each configured document capture flow'
  # Run this after changing a flow name. RiskOS answers a request for an unknown flow with HTTP 200
  # and a failed check, so a wrong name would otherwise only show up as failed captures.
  #
  # Starts one capture for each flow, without a real user. Nobody finishes them.
  task check_flows: :environment do
    keys = %i[
      socure_riskos_docv_use_case_key_id_only
      socure_riskos_docv_use_case_key_id_w_selfie
    ]
    client = Proofing::Socure::Riskos::Client.new(service_name: 'socure_riskos_check_flows')

    failed = keys.reject do |key|
      use_case_key = IdentityConfig.store.public_send(key)
      if use_case_key.blank?
        puts "SKIPPED #{key}: not configured, so these captures use the legacy API"
        next true
      end

      config = { document_type: 'license', language: 'en', use_case_key: }
      client.create_evaluation(
        workflow: IdentityConfig.store.socure_riskos_workflow_docv,
        individual: { docv: { config: } },
        user_uuid: SecureRandom.uuid,
      ).capture_request!
      puts "OK #{key}"
      true
    rescue Proofing::TimeoutError, Proofing::Socure::Riskos::Error => err
      puts "FAILED #{key}: #{err.message}"
      false
    end

    abort 'RiskOS did not accept every flow' if failed.any?
  end
end
