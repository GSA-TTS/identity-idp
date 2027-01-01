# frozen_string_literal: true

module Api
  module App
    # Signs someone in to the native app with a passkey, and no email address or password. The form
    # and the checks on the account are the website's (Users::PasskeyLoginController). This answers
    # with where to go next, for an app that has no sign-in page to take a challenge from.
    #
    # A verified app attestation over the request takes the place of a CSRF token. The nonce is what
    # the app attests over, so an answer is good for one request from the app that asked.
    class PasskeySignInController < Users::PasskeyLoginController
      include RenderConditionConcern
      include Idv::PassportChipApiConcern

      REQUEST_SESSION_KEY = :native_app_passkey_sign_in
      NONCE_TTL = AppAttestation::RequestVerifier::CHALLENGE_TTL
      CHALLENGE_BYTES = 32
      ERRORS = { not_found: 'passkey_unknown', user_not_verified: 'passkey_unverified' }.freeze

      prepend_before_action :take_request, except: :show
      # rubocop:disable Rails/LexicallyScopedActionFilter
      skip_before_action :verify_authenticity_token, only: :create
      # rubocop:enable Rails/LexicallyScopedActionFilter
      skip_before_action :confirm_passkey_sign_in_enabled
      skip_before_action :redirect_signed_in_user

      check_or_render_not_found -> { IdentityConfig.store.native_app_passkey_sign_in_enabled }
      before_action :confirm_app_version
      before_action :confirm_nonce, except: :show
      before_action :confirm_attested, except: :show

      respond_to :json

      def show
        nonce = { 'value' => SecureRandom.urlsafe_base64(32), 'issued_at' => Time.zone.now.to_i }
        challenge_bytes = SecureRandom.random_bytes(CHALLENGE_BYTES)
        session[AppAttestationConcern::CHALLENGE_SESSION_KEY] = nonce
        session[REQUEST_SESSION_KEY] = { 'nonce' => nonce, 'challenge' => challenge_bytes.bytes }

        render json: {
          nonce: nonce['value'],
          expires_in: NONCE_TTL.to_i,
          public_key: {
            challenge: Base64.urlsafe_encode64(challenge_bytes, padding: false),
            rp_id: request.host,
            allow_credentials: [],
            user_verification: 'required',
            prf_salt:,
          }.compact,
        }
      end

      private

      # With this, the passkey's answer also opens what was verified about the person
      # (UnlockKeys::Vault). The app sends the result as prf_output.
      def prf_salt
        salt = UnlockKeys::Vault.prf_salt
        Base64.urlsafe_encode64(Base64.strict_decode64(salt), padding: false) if salt
      end

      # A challenge is good for one request, whatever comes of it.
      def take_request
        @asked = session.delete(REQUEST_SESSION_KEY)
      end

      def challenge
        @asked&.dig('challenge')
      end

      # Before the attestation, which fails for the same reason when a person took too long.
      def confirm_nonce
        value, issued_at = @asked&.dig('nonce')&.values_at('value', 'issued_at')
        return if value.present? &&
                  Time.zone.now.to_i - issued_at <= NONCE_TTL &&
                  ActiveSupport::SecurityUtils.secure_compare(value, params[:nonce].to_s)
        refuse('nonce', :unprocessable_content)
      end

      def confirm_attested
        return if app_attested?
        render json: { error: 'attestation' }, status: :forbidden
      end

      # Anyone already signed in is signed out first, so nothing in their user_session carries over.
      def process_valid_submission(result)
        sign_out(:user)
        next_url = sign_in_with_passkey(result)
        return refuse('banned', :unauthorized, next: path_to(next_url)) if current_user.nil?

        render json: { signed_in: true, next: path_to(next_url) }
      end

      def process_invalid_submission(result)
        track_submission(result)
        refuse(ERRORS.fetch(form.errors.first&.type, 'passkey_invalid'), :unauthorized)
      end

      def process_locked_out_user(result)
        track_submission(result, user_locked_out: true)
        refuse('rate_limited', :too_many_requests)
      end

      def track_submission(result, **)
        super(result, native_app: true, **)
      end

      def refuse(error, status, **extra)
        render json: { signed_in: false, error:, **extra }, status:
      end

      def path_to(url)
        uri = URI.parse(url)
        [uri.path, uri.query].compact.join('?')
      end
    end
  end
end
