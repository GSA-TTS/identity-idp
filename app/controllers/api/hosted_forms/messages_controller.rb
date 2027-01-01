# frozen_string_literal: true

module Api
  module HostedForms
    # What the agency wrote to a person about something they sent, and what they write back. Only
    # the device that sent the answers can open or sign these, so another phone signed in to the
    # same account sees that there is a message and no more.
    class MessagesController < ApplicationController
      include HostedFormsPersonConcern
      include HostedFormsMessagesConcern

      before_action :load_submission

      def index
        render json: {
          device: @submission.device,
          keys: agency_keys,
          messages: @submission.messages.from_agency.waiting.order(:created_at)
            .map { |message| message_body(message) },
        }
      end

      def update
        if rate_limiter.limited?
          return render_error('rate_limited', :too_many_requests)
        end

        rate_limiter.increment!
        send_message(
          HostedFormMessageForm.new(
            submission: @submission,
            uuid: params[:id],
            sender: HostedFormMessage::PERSON,
            envelopes: envelopes_param,
            recipients: agency_keys.pluck('kid'),
          ),
        )
      end

      def destroy
        message = @submission.messages.from_agency.find_by(uuid: params[:id].to_s)
        return render_error('not_found', :not_found) if message.nil?

        message.collect!
        head :no_content
      end

      private

      def load_submission
        @submission = find_submission(params[:submission_id])
      end

      # What the person writes now is sealed to the keys the agency has now.
      def agency_keys
        @agency_keys ||= HostedFormKey.published_for(@submission.issuer)
      end

      def rate_limiter
        @rate_limiter ||= RateLimiter.new(
          user: current_user, rate_limit_type: :hosted_form_message,
        )
      end
    end
  end
end
