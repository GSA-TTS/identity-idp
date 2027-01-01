# frozen_string_literal: true

# Takes a message from an agency to one person, sealed to each of their phones.
class AgencyMessageForm
  include ActiveModel::Model

  # 4 KB of ciphertext in base64url, and some room
  MAX_CIPHERTEXT_LENGTH = 6000

  attr_reader :message

  validate :validate_idempotency_key
  validate :validate_template
  validate :validate_reference
  validate :validate_recipient
  validate :validate_envelopes, if: -> { errors.empty? }
  validate :validate_quota, if: -> { errors.empty? }

  # @param sender [AgencyMessageSender]
  # @param idempotency_key [String] the agency's name for this send, so a retry can't send it twice
  # @param request_digest [String] tells a retry from a different request with the same key
  # @param recipient [String] the identifier the agency received for the person at sign-in
  # @param envelopes [Hash] a SealedEnvelope for each phone, by its id
  def initialize(
    sender:, idempotency_key:, request_digest:, recipient:, template:, envelopes:, reference: nil
  )
    @sender = sender
    @idempotency_key = idempotency_key
    @request_digest = request_digest
    @recipient = recipient
    @template = template
    @envelopes = envelopes
    @reference = reference
  end

  def submit
    @message = AgencyMessage.find_by(issuer: sender.issuer, idempotency_key:)
    @replayed = message.present?

    if replayed?
      validate_same_request
    elsif valid?
      save_message
    end

    FormResponse.new(success: errors.empty?, errors:, extra: extra_analytics_attributes)
  rescue ActiveRecord::RecordNotUnique
    # The same request arrived twice at once, and the other one was saved first.
    retry
  end

  def replayed?
    @replayed
  end

  private

  attr_reader :sender, :idempotency_key, :request_digest, :recipient, :template, :envelopes,
              :reference

  def validate_same_request
    return if message.request_digest == request_digest

    @message = nil
    add_error(:idempotency_key, 'idempotency_mismatch')
  end

  def validate_idempotency_key
    return if idempotency_key.is_a?(String) && idempotency_key.length.between?(8, 128)

    add_error(:idempotency_key, 'no_idempotency_key')
  end

  def validate_template
    add_error(:template, 'unknown_template') if category.nil?
  end

  def validate_reference
    return if reference.nil?
    return if reference.is_a?(String) && reference.match?(/\A[A-Za-z0-9._-]{1,64}\z/)

    add_error(:reference, 'bad_reference')
  end

  def validate_recipient
    add_error(:recipient, 'unknown_recipient') if user.nil?
  end

  def validate_envelopes
    return if envelopes.is_a?(Hash) &&
              deliverable_envelopes.all? { |device_id, envelope| sealed?(device_id, envelope) }

    add_error(:envelopes, 'bad_envelope')
  end

  def validate_quota
    sent = user.agency_messages.where(issuer: sender.issuer, created_at: 1.day.ago..).count
    add_error(:recipient, 'quota') if sent >= IdentityConfig.store.agency_messages_max_per_day
  end

  def add_error(attribute, code)
    errors.add(attribute, code, type: code.to_sym)
  end

  # Whether the envelope is signed by this agency for this person, this template and this phone
  def sealed?(device_id, envelope)
    envelope.is_a?(Hash) && envelope['ct'].to_s.length <= MAX_CIPHERTEXT_LENGTH &&
      SealedEnvelope.authentic?(
        envelope,
        sender: sender.key,
        context: SealedEnvelope.notice_context(
          agency: sender.issuer, recipient:, category:, template:, device: device_id,
        ),
      )
  end

  # Leaves out a phone that was removed after the agency asked for the keys
  def deliverable_envelopes
    @deliverable_envelopes ||= envelopes.slice(*sender.devices_for(user).pluck(:uuid))
  end

  def category
    sender.category(template)
  end

  def user
    return @user if defined?(@user)
    @user = sender.user_for(recipient)
  end

  def save_message
    @message = user.agency_messages.create!(
      issuer: sender.issuer,
      recipient:,
      template:,
      category:,
      reference:,
      idempotency_key:,
      request_digest:,
      envelopes: deliverable_envelopes,
      expires_at: AgencyMessage::TIME_TO_LIVE.from_now,
    )
    alert_phones if deliverable_envelopes.any?
  end

  # Says only that there is a message. Which agency sent it is for the person to see in the app.
  def alert_phones
    AppPush.notify(
      user:, kind: 'agency_message', id: message.uuid, expires_in: AgencyMessage::TIME_TO_LIVE,
    )
  end

  def extra_analytics_attributes
    {
      issuer: sender.issuer,
      template: (template if category),
      message_id: message&.uuid,
      phones_count: message&.envelopes&.count,
      replayed: replayed?,
    }
  end
end
