require 'rails_helper'

RSpec.describe 'saml_idp/shared/saml_post_binding.html.erb' do
  subject(:rendered) do
    render(
      template: 'saml_idp/shared/saml_post_binding',
      locals: {
        action_url: 'https://sp.example.com/acs',
        message: 'c2FtbA==',
        type: 'SAMLResponse',
        csp_uris: [],
      },
    )
  end

  let(:document) { Nokogiri::HTML5(rendered) }

  it 'declares the language of the page' do
    expect(document.at_css('html')['lang']).to eq('en')
  end

  context 'in another language' do
    before { I18n.locale = :es }
    after { I18n.locale = I18n.default_locale }

    it 'declares that language, the one the text is in' do
      expect(document.at_css('html')['lang']).to eq('es')
      expect(document.at_css('h1').text.strip).to eq(t('saml_idp.shared.saml_post_binding.heading'))
    end
  end

  it 'renders valid markup' do
    expect(Nokogiri::HTML5(rendered, max_errors: 10).errors).to be_empty
  end
end
