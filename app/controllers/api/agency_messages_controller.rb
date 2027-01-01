# frozen_string_literal: true

module Api
  # Lets an agency's system send a person a message that only their phone can open.
  #
  # The system calls with a machine access token (docs/machine-clients.md) that has the `messages`
  # scope. It can reach only people who have signed in to that agency and turned its messages on.
  class AgencyMessagesController < ApplicationController
    include RenderConditionConcern

    SCOPE = 'messages'
    FIELDS = %w[recipient template envelopes reference].freeze
    STATUSES = {
      'unknown_recipient' => :not_found,
      'idempotency_mismatch' => :unprocessable_content,
      'quota' => :too_many_requests,
    }.freeze

    check_or_render_not_found -> { IdentityConfig.store.agency_messages_enabled }

    prepend_before_action :skip_session_load
    prepend_before_action :skip_session_expiration
    skip_before_action :verify_authenticity_token
    before_action :authenticate_sender

    wrap_parameters false
    respond_to :json

    def keys
      user = sender.user_for(params[:recipient])
      return render_error('unknown_recipient') if user.nil?

      devices = sender.devices_for(user).map do |device|
        { id: device.uuid, key: device.public_key }
      end
      analytics.agency_message_keys_viewed(issuer: sender.issuer, phones_count: devices.count)
      render json: { recipient: params[:recipient], devices: }
    end

    def create
      # Refuses anything else, such as a title, so an agency can't send readable words by mistake.
      return render_error('unsupported_field') if (request.request_parameters.keys - FIELDS).any?

      form = AgencyMessageForm.new(
        sender:,
        idempotency_key: request.headers['Idempotency-Key'],
        request_digest: Digest::SHA256.hexdigest(request.raw_post),
        **message_params,
      )
      result = form.submit
      analytics.agency_message_sent(**result)

      if result.success?
        render_message(form.message, status: form.replayed? ? :ok : :accepted)
      else
        render_error(result.first_error_message)
      end
    end

    def show
      message = AgencyMessage.find_by(issuer: sender.issuer, uuid: params[:id])
      return render_not_found if message.nil?

      render_message(message)
    end

    private

    attr_reader :sender

    def authenticate_sender
      scheme, token = request.authorization.to_s.split(' ', 2)
      if scheme.to_s.casecmp?('Bearer')
        client = ClientCredentials::AccessTokenVerifier.verify(token, audience:, scope: SCOPE)
      end
      @sender = AgencyMessageSender.find(client) if client
      return if sender

      # RFC 6750 section 3
      response.set_header('WWW-Authenticate', %(Bearer error="invalid_token", scope="#{SCOPE}"))
      render json: { error: 'invalid_token' }, status: :unauthorized
    end

    # What a machine token has to name as its audience: where the endpoints for agencies are.
    def audience
      URI.join(root_url(locale: nil), '/api/agency').to_s
    end

    def message_params
      permitted = params.permit(:recipient, :template, :reference, envelopes: {})
      {
        recipient: permitted[:recipient],
        template: permitted[:template],
        reference: permitted[:reference],
        envelopes: permitted[:envelopes]&.to_h,
      }
    end

    def render_message(message, status: :ok)
      render status:, json: {
        id: message.uuid,
        state: message.state,
        recipient: message.recipient,
        template: message.template,
        category: message.category,
        reference: message.reference,
        created_at: message.created_at,
        expires_at: message.expires_at,
      }
    end

    def render_error(error)
      render json: { error: }, status: STATUSES.fetch(error, :bad_request)
    end
  end
end
