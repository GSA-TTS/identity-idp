# frozen_string_literal: true

module Api
  module Internal
    module App
      # The messages from agencies that wait for a person's phones. Each is sealed, so the app opens
      # it. The app gets the agency's name and the key that checks its signature from
      # MessageAgenciesController.
      class MessagesController < ApplicationController
        include CsrfTokenConcern
        include RenderConditionConcern

        check_or_render_not_found -> { IdentityConfig.store.agency_messages_enabled }

        before_action :render_unauthorized, unless: :signed_in_fully?

        after_action :add_csrf_token_header_to_response

        respond_to :json

        def index
          senders = AgencyMessageSender.for_user(current_user).index_by(&:issuer)
          messages = current_user.agency_messages.waiting.where(issuer: senders.keys)
            .order(created_at: :desc)

          render json: {
            messages: messages.map do |message|
              {
                id: message.uuid,
                agency: message.issuer,
                recipient: message.recipient,
                category: message.category,
                template: message.template,
                title: senders[message.issuer].title(message.template),
                sent_at: message.created_at,
                expires_at: message.expires_at,
                envelopes: message.envelopes,
              }
            end,
          }
        end

        # The app says when it has a message, and again when the person opens it.
        def ack
          message = current_user.agency_messages.waiting.find_by(uuid: params[:id])
          return render_not_found if message.nil?

          case params[:state]
          when 'delivered' then message.deliver!
          when 'opened' then message.open!
          else return render json: { error: 'unknown_state' }, status: :unprocessable_content
          end

          head :no_content
        end

        private

        def signed_in_fully?
          user_fully_authenticated? && !session_total_duration_expired?
        end

        def render_unauthorized
          render json: { error: 'Unauthorized' }, status: :unauthorized
        end
      end
    end
  end
end
