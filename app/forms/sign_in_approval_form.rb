# frozen_string_literal: true

# Approves a sign-in that waits on a computer. It takes the number the computer shows, typed on the
# phone, and a passkey on the phone that signs the request's challenge.
class SignInApprovalForm
  include ActiveModel::Model

  validate :validate_pending
  validate :validate_not_locked_out
  validate :validate_passkey

  def initialize(
    user:,
    approval_request:,
    number:,
    protocol:,
    credential_id:,
    authenticator_data:,
    client_data_json:,
    signature:
  )
    @user = user
    @approval_request = approval_request
    @number = number
    @passkey = WebauthnVerificationForm.new(
      user:,
      platform_authenticator: true,
      url_options: {},
      protocol:,
      challenge: Base64.urlsafe_decode64(approval_request.webauthn_challenge).bytes,
      credential_id:,
      authenticator_data:,
      client_data_json:,
      signature:,
    )
  end

  def submit
    success = valid? && approve

    FormResponse.new(success:, errors:, extra: extra_analytics_attributes)
  end

  private

  attr_reader :user, :approval_request, :number, :passkey

  # The number is checked last, so that someone who can't unlock the phone can't try numbers.
  def approve
    case approval_request.approve!(number: number.to_s)
    when :approved
      true
    when :wrong_number
      # Wrong numbers also count against the account, as wrong codes do. Otherwise a new request
      # would give another set of tries.
      user.increment_second_factor_attempts_count!
      errors.add(:number, :wrong_number, message: 'wrong_number')
      false
    else
      add_not_pending_error
      false
    end
  end

  def validate_pending
    add_not_pending_error if !approval_request.pending?
  end

  def validate_not_locked_out
    errors.add(:user, :locked_out, message: 'locked_out') if user.locked_out?
  end

  def validate_passkey
    return if passkey_result.success? && platform_passkey? && user_verified?
    errors.add(:passkey, :invalid, message: 'passkey_invalid')
  end

  def add_not_pending_error
    errors.add(:approval_request, :not_pending, message: 'not_pending')
  end

  def passkey_result
    @passkey_result ||= passkey.submit
  end

  def platform_passkey?
    passkey.webauthn_configuration.platform_authenticator?
  end

  # Whether the phone checked a face, a fingerprint or its passcode
  def user_verified?
    passkey_result.extra.dig(:authenticator_data_flags, :uv)
  end

  def extra_analytics_attributes
    {
      issuer: approval_request.issuer,
      wrong_number_count: approval_request.wrong_number_count,
      **passkey_result.extra,
    }
  end
end
