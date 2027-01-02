# frozen_string_literal: true

module UserAlerts
  class AlertUserAboutNameUpdate
    def self.call(user)
      user.confirmed_email_addresses.each do |email_address|
        UserMailer.with(user:, email_address:).verified_name_updated.deliver_now_or_later
      end
    end
  end
end
