require 'rails_helper'

RSpec.describe 'idv/incode/document_capture/show.html.erb' do
  include Devise::Test::ControllerHelpers

  let(:id_type) { Idp::Constants::DocumentTypes::STATE_ID_CARD }
  let(:incode_api_url) { 'https://demo-api.incodesmile.com/0' }
  let(:incode_sdk_url) { 'https://sdk.incode.com/sdk/onBoarding-1.85.0.js' }
  let(:incode_session_token) { 'incode-jwt-session-token' }
  let(:update_url) { 'https://example.com/verify/incode/document_capture_update' }

  subject(:render_template) do
    render template: 'idv/incode/document_capture/show', locals: {
      id_type:,
      incode_api_url:,
      incode_sdk_url:,
      incode_session_token:,
      update_url:,
    }
  end

  it 'renders the Incode document capture container with session token and no API key' do
    render_template

    expect(rendered).to have_css(
      "#incode-document-capture[data-id-type='#{id_type}']",
    )

    expect(rendered).to have_css(
      "#incode-document-capture[data-api-url='#{incode_api_url}']",
    )
    expect(rendered).to have_css(
      "#incode-document-capture[data-session-token='#{incode_session_token}']",
    )
    expect(rendered).to have_css(
      "#incode-document-capture[data-update-url='#{update_url}']",
    )
    expect(rendered).not_to have_css('[data-api-key]')
    expect(rendered).to have_css('#incode-camera-container.full-screen.bg-white')
  end
end
