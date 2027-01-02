# frozen_string_literal: true

# One person's permission for another, their representative, to act for them at one service.
#
# The representative asks, and gets a code to hand to the person. The person enters it, sees who is
# asking and for what, and approves. Whoever enters the code can only give access to their own
# records, so it does no harm in the wrong hands. Nobody is looked up by name or email.
class RepresentativeGrant < ApplicationRecord
  # Without 0, 1, I, L and O, which are easy to mix up
  CODE_ALPHABET = ([*'A'..'Z', *'2'..'9'] - %w[I L O]).freeze
  CODE_LENGTH = 8
  CODE_VALID_FOR = 7.days.freeze
  # How many requests one representative can have waiting for an answer
  MAX_WAITING = 25

  include NonNullUuid

  belongs_to :representative, class_name: 'User', inverse_of: :grants_as_representative
  belongs_to :person, class_name: 'User', inverse_of: :grants_as_person

  # Only the object that made the request has the code. The database has a fingerprint of it.
  attr_accessor :code

  # A grant at a service that is no longer registered can't be used, so it isn't shown either.
  scope :current, -> {
    where(
      issuer: RepresentativeService.registrations.keys,
      ended_at: nil,
      expires_at: Time.zone.now..,
    )
  }
  scope :waiting, -> { current.where(approved_at: nil) }
  scope :active, -> { current.where.not(approved_at: nil) }

  # @return [RepresentativeGrant]
  def self.request!(representative:, representative_name:, issuer:, scopes:)
    code = ProfanityDetector.without_profanity do
      SecureRandom.alphanumeric(CODE_LENGTH, chars: CODE_ALPHABET)
    end

    create!(
      representative:,
      representative_name:,
      issuer:,
      scopes:,
      code:,
      code_fingerprint: fingerprint(code),
      expires_at: CODE_VALID_FOR.from_now,
    )
  end

  # @param code [String] as the person typed it, in any case and with any spaces or dashes
  # @return [RepresentativeGrant, nil]
  def self.waiting_for(code)
    waiting.find_by(code_fingerprint: fingerprint(code))
  end

  def self.fingerprint(code)
    Pii::Fingerprinter.fingerprint(code.to_s.upcase.gsub(/[^A-Z0-9]/, ''))
  end
  private_class_method :fingerprint

  # Takes the place of what the same two people had at the same service.
  # @return [Boolean] false if the request was answered, ended or ran out in the meantime
  def approve!(person:, person_name:, scopes:, expires_at:)
    with_lock do
      next false if !waiting?

      self.class.active.where(person:, representative:, issuer:).find_each(&:end!)
      update!(
        person:,
        person_name:,
        scopes:,
        expires_at:,
        approved_at: Time.zone.now,
        code_fingerprint: nil,
      )
    end
  end

  # Either of the two can end it at any time.
  def end!
    update!(ended_at: Time.zone.now, code_fingerprint: nil)
  end

  # @return [RepresentativeService, nil]
  def service
    RepresentativeService.find(issuer)
  end

  # @return [ServiceProviderIdentity, nil] what the service knows the person by. It is nil if they
  #   can't sign in there themselves, so that nobody can do it for them either. It is also nil while
  #   either of the two has no verified identity, such as after a password reset.
  def person_identity
    return if !person.identity_verified? || !representative.identity_verified?
    return if person.suspended? || BannedUserResolver.new(person).banned_for_sp?(issuer:)

    person.identities.not_deleted.find_by(service_provider: issuer)
  end

  def waiting?
    current? && approved_at.nil?
  end

  def active?
    current? && approved_at.present?
  end

  def representative_name
    decrypt(encrypted_representative_name)
  end

  def representative_name=(name)
    self.encrypted_representative_name = encryptor.encrypt(name)
  end

  def person_name
    decrypt(encrypted_person_name)
  end

  def person_name=(name)
    self.encrypted_person_name = encryptor.encrypt(name)
  end

  private

  def current?
    RepresentativeService.registrations.key?(issuer) && ended_at.nil? && expires_at.future?
  end

  def decrypt(encrypted_name)
    encryptor.decrypt(encrypted_name) if encrypted_name
  end

  # Not EncryptableAttribute, which puts what it encrypts in lower case.
  def encryptor
    Encryption::Encryptors::AttributeEncryptor.new
  end
end
