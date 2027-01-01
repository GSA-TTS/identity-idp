# frozen_string_literal: true

# Registers the public key that one agency seals a person's messages to.
class AgencyMessageDeviceForm
  include ActiveModel::Model

  attr_reader :device

  validate :validate_agency
  validate :validate_key

  # @param agency [String] the issuer of a registered sender
  # @param key [Hash] a P-256 public key as a JWK
  def initialize(user:, agency:, key:)
    @user = user
    @agency = agency
    @key = key
  end

  def submit
    success = valid?
    save_device if success

    FormResponse.new(
      success:,
      errors:,
      extra: { issuer: (agency if errors.exclude?(:agency)), device_id: device&.uuid },
    )
  end

  private

  attr_reader :user, :agency, :key

  def validate_agency
    return if AgencyMessageSender.for_user(user).any? { |sender| sender.issuer == agency }

    errors.add(:agency, :unknown, message: 'unknown_agency')
  end

  def validate_key
    if public_key.nil?
      errors.add(:key, :invalid, message: 'invalid_key')
    elsif AgencyMessageDevice.where(key_thumbprint:).excluding(registrations).exists?
      errors.add(:key, :in_use, message: 'key_in_use')
    end
  end

  def public_key
    @public_key ||= SealedEnvelope.public_jwk(key)
  rescue SealedEnvelope::InvalidKeyError
    nil
  end

  def key_thumbprint
    SealedEnvelope.thumbprint(public_key)
  end

  def registrations
    user.agency_message_devices.where(issuer: agency)
  end

  # Past the limit, the phone that registered longest ago is dropped.
  def save_device
    user.with_lock do
      @device = registrations.find_or_create_by!(key_thumbprint:) do |device|
        device.public_key = public_key
      end

      registrations.excluding(device).order(id: :desc)
        .offset(AgencyMessageDevice::MAX_PER_AGENCY - 1).destroy_all
    end
  end
end
