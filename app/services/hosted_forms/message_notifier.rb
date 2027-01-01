# frozen_string_literal: true

module HostedForms
  # Tells a person that an agency wrote to them about a form, and only that. It doesn't name the
  # agency or the form, because other people may see the email or the phone's lock screen.
  class MessageNotifier
    # @param [HostedFormMessage] message from the agency
    def initialize(message)
      @message = message
      @user = message.submission.user
    end

    def call
      return if told_lately?

      user&.confirmed_email_addresses&.each do |email_address|
        UserMailer.with(user:, email_address:).hosted_form_message.deliver_now_or_later
      end
    end

    private

    attr_reader :message, :user

    # However much an agency writes, someone who hasn't opened the last message hears about it once
    # a day at most.
    def told_lately?
      message.submission.messages.from_agency.waiting
        .exists?(id: ...message.id, created_at: 1.day.ago..)
    end
  end
end
