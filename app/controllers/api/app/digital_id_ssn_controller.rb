# frozen_string_literal: true

module Api
  module App
    # Takes the Social Security number of someone whose account was just made from an ID they showed
    # in the app (Idv::AccountFromDigitalIdConcern), and checks it with the name and date of birth
    # on that ID. The number is never returned or logged.
    #
    # The steps, limits and check are the website's, by way of Idv::DigitalEvidenceController. What
    # differs is the answer: the app asks once, so the check runs in the request, and the app is
    # told whether to go on.
    class DigitalIdSsnController < Idv::DigitalEvidenceController
      include Idv::PassportChipApiConcern

      # Why the website's steps stopped => the status and the code that the app knows
      REFUSALS = {
        'unauthenticated' => [:conflict, 'claimed'],
        'document_step_not_reached' => [:conflict, 'claimed'],
        'evidence_missing' => [:conflict, 'claimed'],
        'resolution_failed' => [:unprocessable_content, 'ssn_no_match'],
        'ssn_rate_limited' => [:too_many_requests, 'rate_limited'],
        'vendor_error' => [:bad_gateway, 'vendor_error'],
        'timeout' => [:bad_gateway, 'vendor_error'],
      }.freeze

      # Before anything the website's steps check
      prepend_before_action :confirm_app_version
      prepend_before_action :confirm_offered
      # As for the ID itself, a verified app attestation over the request takes the token's place
      skip_before_action :verify_authenticity_token, only: :create

      def create
        verify if take_ssn
      end

      private

      def confirm_offered
        render_not_found if !verification_offered?
      end

      # Runs before the action, and before the ID is taken as this person's evidence
      def confirm_digital_evidence
        return answer(error: 'attestation', status: :forbidden) if !app_attested?
        super
      end

      # The app has no way to ask again for an answer that is not ready
      def proof_resolution(agent, document_capture_session, **arguments)
        super(agent, document_capture_session, **arguments, in_request: true)
      end

      def answer(status: :ok, **fields)
        super(**for_app(status:, **fields))
      end

      def describe(status:, **fields)
        super(**for_app(status:, **fields))
      end

      def body_for(**fields)
        fields.compact
      end

      def for_app(status:, error: nil, step: nil, path: nil, **)
        # The number matched and the address did not, so the address is what is asked for next
        error, path = nil, idv_address_path if error == 'address_unverified'
        return { status: :ok, result: 'needs_phone', next: page_for(path) } if error.nil? && path

        # With no error and no page to go on to, the check did not finish
        status, error = REFUSALS.fetch(error || 'timeout', [status, error])
        result = 'failed' if status == :unprocessable_content
        { status:, result:, error:, step: (step if path), path: (path if step) }
      end

      # The website's next page needs a second factor. An account with none adds its passkey first,
      # and goes on from there.
      def page_for(path)
        return path if user_fully_authenticated?
        user_session[:stored_location] = path
        webauthn_setup_path(platform: true)
      end
    end
  end
end
