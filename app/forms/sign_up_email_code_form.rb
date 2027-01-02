# frozen_string_literal: true

class SignUpEmailCodeForm
  include ActiveModel::Model
  include ActionView::Helpers::TranslationHelper

  CODE_REGEX = /\A\d{#{SignUpEmailCode::LENGTH}}\z/

  attr_reader :code

  validate :validate_code

  # @param [SignUpEmailCode] email_code
  def initialize(email_code:)
    @email_code = email_code
  end

  def submit(code:)
    @code = code.to_s.strip
    success = valid?
    rate_limiter.reset! if success

    FormResponse.new(
      success:,
      errors:,
      extra: { user_id: email_code.email_address&.user&.uuid },
    )
  end

  def rate_limited?
    errors.any? { |error| error.options[:type] == :rate_limited }
  end

  private

  attr_reader :email_code

  def validate_code
    if !code.match?(CODE_REGEX)
      errors.add(:code, t('errors.messages.otp_format'), type: :pattern_mismatch)
    elsif email_code.expired?
      errors.add(:code, t('errors.sign_up_email_code.expired'), type: :expired)
    elsif !guess_allowed?
      errors.add(:code, t('errors.sign_up_email_code.rate_limited'), type: :rate_limited)
    elsif !email_code.matches?(code)
      errors.add(:code, t('two_factor_authentication.invalid_otp'), type: :incorrect)
    end
  end

  # Counts the guess before checking it, so that requests sent at the same time can't exceed the
  # limit.
  def guess_allowed?
    return false if rate_limiter.limited?
    rate_limiter.increment!
    rate_limiter.attempts <= RateLimiter.max_attempts(:sign_up_email_code)
  end

  # The limit is for the email address, not the session or the code. Asking for a new code doesn't
  # give someone more guesses.
  def rate_limiter
    @rate_limiter ||= RateLimiter.new(
      rate_limit_type: :sign_up_email_code,
      target: OpenSSL::Digest::SHA256.hexdigest(
        EmailNormalizer.new(email_code.email.downcase).normalized_email,
      ),
    )
  end
end
