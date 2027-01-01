# frozen_string_literal: true

# A person's sealed answers, for a submission they started.
class HostedFormAnswersForm
  include ActiveModel::Model

  attr_reader :submission

  validate :validate_device
  validate :validate_envelopes, unless: :failed?

  # @param [HostedFormSubmission] submission
  # @param [Hash] device the public JWK of the key on the person's device that signed the answers
  # @param [Hash] envelopes by the ID of the agency key that each one is sealed to
  def initialize(submission:, device:, envelopes:)
    @submission = submission
    @device = device
    @envelopes = envelopes
  end

  # @return [FormResponse]
  def submit
    success = valid?
    save if success

    FormResponse.new(
      success:, errors:, extra: { byte_size: (check.byte_size if success) },
    )
  end

  # The first thing that was wrong, for the response.
  # @return [Symbol, nil]
  def error
    errors.first&.options&.fetch(:type)
  end

  private

  attr_reader :device, :envelopes

  def save
    now = Time.zone.now
    submission.assign_attributes(
      status: HostedFormSubmission::SUBMITTED,
      device_jwk: SealedEnvelope.public_jwk(device),
      envelopes:,
      byte_size: check.byte_size,
      submitted_at: now,
      expires_at: now + submission.hosted_form_version.retention_days.days,
    )
    submission.statement = HostedForms::Statement.new(submission).sign
    submission.save!
  end

  def validate_device
    @thumbprint = SealedEnvelope.thumbprint(device)
  rescue SealedEnvelope::InvalidKeyError
    reject(:device, :invalid_device)
  end

  def validate_envelopes
    return reject(:envelopes, :too_large) if check.too_large?

    reject(:envelopes, check.error) if check.error
  end

  def check
    @check ||= HostedForms::EnvelopeCheck.new(
      envelopes,
      recipients: submission.key_ids,
      sender: device,
      context: HostedForms::Contexts.answers(submission, device: @thumbprint),
      max_bytes: IdentityConfig.store.hosted_forms_max_envelope_bytes,
    )
  end

  def reject(attribute, type)
    errors.add(attribute, type.to_s, type:)
  end

  def failed?
    errors.any?
  end
end
