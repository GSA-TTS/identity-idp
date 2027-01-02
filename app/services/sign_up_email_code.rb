# frozen_string_literal: true

# The code sent with the sign-up confirmation email, kept in the session of the browser that asked
# for it, so it only works there. It shows that someone can read mail at the address. It is not an
# authentication factor and must not be used as one.
class SignUpEmailCode
  LENGTH = 6
  SESSION_KEY = :sign_up_email_code

  def self.generate
    OtpCodeGenerator.generate_digits(LENGTH)
  end

  def self.valid_for
    IdentityConfig.store.sign_up_email_code_valid_for_minutes.minutes
  end

  def initialize(session)
    @session = session
  end

  # Nothing is matched if `code` is nil. That is the case when no code was sent, for example because
  # the address already has an account. The page must not show the difference.
  def store(email:, terms_accepted:, code:, email_address_id:)
    session[SESSION_KEY] = {
      'email' => email,
      'terms_accepted' => terms_accepted,
      'code_fingerprint' => code && fingerprint(code),
      'email_address_id' => code && email_address_id,
      'sent_at' => Time.zone.now.to_i,
    }
  end

  def clear
    session.delete(SESSION_KEY)
  end

  def pending?
    data.present?
  end

  def email
    data['email']
  end

  def terms_accepted
    data['terms_accepted']
  end

  def email_address
    EmailAddress.find_by(id: data['email_address_id']) if data['email_address_id']
  end

  def expired?
    Time.zone.at(data['sent_at'].to_i) + self.class.valid_for <= Time.zone.now
  end

  def matches?(code)
    return false if data['code_fingerprint'].blank?
    ActiveSupport::SecurityUtils.secure_compare(data['code_fingerprint'], fingerprint(code))
  end

  private

  attr_reader :session

  def data
    session[SESSION_KEY] || {}
  end

  def fingerprint(code)
    Pii::Fingerprinter.fingerprint("sign_up_email_code:#{code}")
  end
end
