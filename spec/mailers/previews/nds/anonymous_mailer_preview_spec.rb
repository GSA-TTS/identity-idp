require 'rails_helper'
require_relative '../anonymous_mailer_preview'
require_relative './anonymous_mailer_preview'

RSpec.describe NDS::AnonymousMailerPreview do
  described_class.emails.each do |email|
    it "renders the NDS version of #{email}" do
      expect(described_class.call(email).html_part.body).to have_css('.email-shell')
    end
  end
end
