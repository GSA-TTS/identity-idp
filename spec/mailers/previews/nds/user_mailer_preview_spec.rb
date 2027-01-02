require 'rails_helper'
require_relative '../user_mailer_preview'
require_relative './user_mailer_preview'

RSpec.describe NDS::UserMailerPreview do
  described_class.emails.each do |email|
    it "renders #{email} in every language" do
      I18n.available_locales.each do |locale|
        message = described_class.call(email, locale: locale.to_s).message
        action = message.instance_variable_get(:@_metadata)[:action]
        has_nds_version = Rails.root.glob("app/views/nds/user_mailer/#{action}.*").any?
        body = message.html_part.body.decoded

        expect(body).not_to match(/translation missing|%{/i)
        expect(body).to have_css('.email-shell', count: has_nds_version ? 1 : 0)
        expect(body).to have_css('h1', count: 1) if has_nds_version
      end
    end
  end
end
