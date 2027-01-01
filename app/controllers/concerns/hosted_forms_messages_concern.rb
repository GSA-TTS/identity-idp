# frozen_string_literal: true

# Messages about a submission, which work the same from both ends: read what is waiting, write one
# under an ID of your own, and say when you have one so that the copy here goes away.
module HostedFormsMessagesConcern
  extend ActiveSupport::Concern

  MESSAGE_STATUSES = {
    too_large: :content_too_large,
    keys_changed: :conflict,
    id_taken: :conflict,
    closed: :gone,
  }.freeze

  private

  def message_body(message)
    {
      id: message.uuid,
      sent_at: message.created_at.iso8601,
      expires_at: message.expires_at.iso8601,
      signed_by: message.signed_by,
      envelopes: message.envelopes,
    }
  end

  # @param [HostedFormMessageForm] form
  # @return [HostedFormMessage, nil] the message, when this request is what added it
  def send_message(form)
    result = form.submit
    if form.created? || !result.success?
      analytics.hosted_form_message_sent(
        success: result.success?,
        error: form.error&.to_s,
        sender: form.sender,
        byte_size: result.extra[:byte_size],
        **submission_analytics(form.submission),
      )
    end
    if !result.success?
      render_error(form.error, MESSAGE_STATUSES.fetch(form.error, :unprocessable_content))
      return
    end

    render json: { id: form.message.uuid, sent_at: form.message.created_at.iso8601 },
           status: form.created? ? :created : :ok
    form.message if form.created?
  end
end
