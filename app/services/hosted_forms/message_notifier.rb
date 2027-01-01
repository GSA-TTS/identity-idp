# frozen_string_literal: true

module HostedForms
  # Tells a person that an agency wrote to them about a form, and only that. It doesn't name the
  # agency or the form, because other people may see the email or the phone's lock screen.
  class MessageNotifier
    def initialize(submission)
      @user = submission.user
    end

    def call
      user&.confirmed_email_addresses&.each do |email_address|
        UserMailer.with(user:, email_address:).hosted_form_message.deliver_now_or_later
      end
    end

    private

    attr_reader :user
  end
end
