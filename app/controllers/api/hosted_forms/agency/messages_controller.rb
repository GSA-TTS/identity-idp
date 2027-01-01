# frozen_string_literal: true

module Api
  module HostedForms
    module Agency
      # What an agency writes to a person about something they sent, and what the person wrote back.
      class MessagesController < ApplicationController
        include HostedFormsAgencyConcern
        include HostedFormsMessagesConcern

        before_action :load_submission

        # The messages from the person that the agency hasn't saved yet, and what became of the ones
        # it sent, with its own copies of those.
        def index
          render json: {
            messages: @submission.messages.from_person.waiting.order(:created_at)
              .map { |message| message_body(message) },
            sent: @submission.messages.from_agency.order(:created_at)
              .map { |message| sent_body(message) },
          }
        end

        def update
          message = send_message(
            HostedFormMessageForm.new(
              submission: @submission,
              uuid: params[:id],
              sender: HostedFormMessage::AGENCY,
              envelopes: envelopes_param,
              recipients: [@submission.device],
              signed_by: params[:signed_by],
              copies: params.permit(copies: {})[:copies].to_h,
            ),
          )
          ::HostedForms::MessageNotifier.new(@submission).call if message
        end

        def destroy
          message = @submission.messages.find_by(uuid: params[:id].to_s)
          return render_error('not_found', :not_found) if message.nil?

          message.saved_by_agency!
          head :no_content
        end

        private

        def sent_body(message)
          {
            id: message.uuid,
            sent_at: message.created_at.iso8601,
            expires_at: message.expires_at.iso8601,
            signed_by: message.signed_by,
            collected_at: message.collected_at&.iso8601,
            expired_at: message.expired_at&.iso8601,
            copies: message.copies,
          }.compact
        end

        def load_submission
          @submission = find_submission(params[:submission_id])
        end
      end
    end
  end
end
