# frozen_string_literal: true

module HostedForms
  # What a form can take from a person's Login.gov account, if they agree. The names and values are
  # the ones the OpenID Connect user-information endpoint uses.
  class SharedAttributes
    EMAIL = 'email'
    SOCIAL_SECURITY_NUMBER = 'social_security_number'
    VERIFIED = [
      'given_name', 'family_name', 'birthdate', 'address', 'phone', SOCIAL_SECURITY_NUMBER
    ].freeze
    ALL = [EMAIL, *VERIFIED].freeze

    # The facts in the form schema that Login.gov can supply, and what each is made of.
    FACTS = {
      'FullName' => %w[given_name family_name],
      'BirthDate' => %w[birthdate],
      'MailingAddress' => %w[address],
      'SocialSecurityNumber' => [SOCIAL_SECURITY_NUMBER],
    }.freeze

    # @param [Pii::Attributes, nil] pii only needed for attributes in VERIFIED
    def initialize(user:, pii: nil)
      @user = user
      @pii = pii
    end

    # @return [Hash{String=>Object}] without any the account has nothing for
    def slice(names)
      (ALL & names).index_with { |name| public_send(name) }.compact
    end

    def email
      user.last_sign_in_email_address.email
    end

    def given_name
      pii.first_name.presence
    end

    def family_name
      pii.last_name.presence
    end

    def birthdate
      DateParser.parse_legacy(pii.dob).to_s if pii.dob.present?
    end

    def address
      return if pii.address1.blank?

      street_address = [pii.address1, pii.address2].compact_blank.join("\n")
      postal_code = pii.zipcode.to_s.strip.first(5).presence
      {
        formatted: "#{street_address}\n#{pii.city}, #{pii.state} #{postal_code}",
        street_address:,
        locality: pii.city.presence,
        region: pii.state.presence,
        postal_code:,
      }
    end

    def phone
      Phonelib.parse(pii.phone).e164 if pii.phone.present?
    end

    def social_security_number
      pii.ssn.presence
    end

    private

    attr_reader :user, :pii
  end
end
