# frozen_string_literal: true

# A sealed message about a submission, from the agency to the person or back.
class HostedFormMessageForm
  include ActiveModel::Model

  attr_reader :submission, :uuid, :sender

  validate :validate_uuid
  validate :validate_open, unless: :failed?
  validate :validate_signer, unless: :failed?
  validate :validate_envelopes, unless: :failed?
  validate :validate_copies, unless: :failed?
  validate :validate_unchanged, unless: :failed?

  # @param [String] uuid made by the sender, so sending it again can't make a second message
  # @param [String] sender HostedFormMessage::AGENCY or PERSON
  # @param [Array<String>] recipients what the message has to be sealed to
  # @param [String] signed_by the agency key that signed it, when the agency did
  # @param [Hash] copies the same message sealed to the agency's own keys, when the agency wants to
  #   be able to read it back
  def initialize(submission:, uuid:, sender:, envelopes:, recipients:, signed_by: nil, copies: nil)
    @submission = submission
    @uuid = uuid
    @sender = sender
    @envelopes = envelopes
    @recipients = recipients
    @signed_by = signed_by
    @copies = copies.presence
  end

  # @return [FormResponse]
  def submit
    success = valid?
    save if success

    FormResponse.new(success:, errors:, extra: { byte_size: (check.byte_size if success) })
  end

  # @return [Symbol, nil]
  def error
    errors.first&.options&.fetch(:type)
  end

  # Whether this request is the one that added it.
  def created?
    @created == true
  end

  def message
    return @message if defined?(@message)

    @message = submission.messages.find_by(uuid:)
  end

  private

  attr_reader :envelopes, :recipients, :copies

  def save
    return if message

    @message = submission.messages.create!(
      uuid:,
      sender:,
      signed_by: signed_by,
      envelopes:,
      copies:,
      byte_size: check.byte_size,
      expires_at: submission.hosted_form_version.retention_days.days.from_now,
    )
    @created = true
  end

  def signed_by
    from_agency? ? @signed_by : submission.device
  end

  # An agency signs with a key it had when the person started, because that is the only one the
  # person's device knows to be the agency's.
  def signer
    return submission.device_jwk if !from_agency?

    submission.agency_keys.find { |key| key['kid'] == signed_by }&.fetch('sign')
  end

  def context
    if from_agency?
      HostedForms::Contexts.message_to_person(submission, uuid)
    else
      HostedForms::Contexts.message_to_agency(submission, uuid)
    end
  end

  def from_agency?
    sender == HostedFormMessage::AGENCY
  end

  def validate_uuid
    reject(:uuid, :invalid_id) unless uuid.to_s.match?(Idp::Constants::UUID_REGEX)
  end

  def validate_open
    reject(:submission, :closed) unless submission.open?
  end

  def validate_signer
    reject(:signed_by, :unknown_key) if signer.nil?
  end

  def validate_envelopes
    validate_sealed(:envelopes, check)
  end

  def validate_copies
    return if copies.nil?

    validate_sealed(
      :copies,
      envelope_check(
        copies, recipients: HostedFormKey.published_for(submission.issuer).pluck('kid')
      ),
    )
  end

  def validate_sealed(attribute, check)
    return reject(attribute, :too_large) if check.too_large?

    reject(attribute, check.error) if check.error
  end

  # The same ID again is a retry. It has to be the same message, unless the other end already has it
  # and there is nothing left to compare.
  def validate_unchanged
    return if message.nil?
    return if message.sender == sender && (message.envelopes.nil? || message.envelopes == envelopes)

    reject(:uuid, :id_taken)
  end

  def check
    @check ||= envelope_check(envelopes, recipients:)
  end

  # A message is a few lines, so it gets far less room than answers do.
  def envelope_check(sealed, recipients:)
    HostedForms::EnvelopeCheck.new(
      sealed,
      recipients:,
      sender: signer,
      context:,
      max_bytes: IdentityConfig.store.hosted_forms_max_message_bytes,
    )
  end

  def reject(attribute, type)
    errors.add(attribute, type.to_s, type:)
  end

  def failed?
    errors.any?
  end
end
