# frozen_string_literal: true

module Idv
  # A wallet or passport check started in the native app by someone with no account
  # (Api::App::DigitalIdSessionsController). The capture session names no account, so the app's own
  # session holds it: only the client that started the check can go on with it. Tries count against
  # the phone, which its app attestation key identifies.
  module CaptureWithoutAccountConcern
    extend ActiveSupport::Concern

    HELD_CAPTURE_SESSION_KEY = :native_app_digital_id_session

    private

    def hold_capture_session(capture_session, app_key_id:, consent_given_at:)
      session[HELD_CAPTURE_SESSION_KEY] = {
        'uuid' => capture_session.uuid,
        'app_key_id' => app_key_id,
        'consent_given_at' => consent_given_at.iso8601,
      }
    end

    # A capture session started on the website belongs to an account, and its own checks apply.
    def capture_session_held?
      return true if document_capture_session.user
      capture_session_started_here?
    end

    # Whether this client started the check in the app, instead of being handed it by the website.
    def capture_session_started_here?
      held = session.dig(HELD_CAPTURE_SESSION_KEY, 'uuid')
      held.present? && held == document_capture_session&.uuid
    end

    def capture_rate_limiter
      @capture_rate_limiter ||=
        if document_capture_session.user
          RateLimiter.new(user: document_capture_session.user, rate_limit_type: :idv_doc_auth)
        else
          phone_rate_limiter(session.dig(HELD_CAPTURE_SESSION_KEY, 'app_key_id'))
        end
    end

    def phone_rate_limiter(app_key_id)
      RateLimiter.new(target: "app-attestation-#{app_key_id}", rate_limit_type: :idv_doc_auth)
    end
  end
end
