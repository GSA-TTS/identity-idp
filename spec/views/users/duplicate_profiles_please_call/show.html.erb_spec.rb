require 'rails_helper'

RSpec.describe 'users/duplicate_profiles_please_call/show.html.erb' do
  let(:nds_layout) { false }
  let(:contact_number) { IdentityConfig.store.idv_contact_phone_number }

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    render
  end

  it 'renders the heading and error details' do
    expect(rendered).to have_css('h1', text: t('users.duplicate_profiles_please_call.heading'))
    expect(rendered).to have_css('strong', text: 'LG33')
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'links the contact number as a non-wrapping tel: link' do
      expect(rendered).to have_css(
        "a.text-no-wrap[href='tel:#{contact_number.gsub(/\D/, '')}']",
        text: contact_number,
      )
    end

    it 'renders the error code in bold in the intro' do
      expect(rendered).to have_css('.auth__intro-description strong', text: 'LG33')
    end

    it 'renders the form page with the error icon, heading and centered muted body' do
      expect(rendered).to have_css(
        'section.auth--form-page .nds-status-icon.nds-status-icon--error',
      )
      expect(rendered).to have_css(
        '.auth--form-page h1',
        text: t('nds.idv_status.please_call_heading'),
      )
      expect(rendered).not_to have_css('hr.divider')
      expect(rendered).to have_css(
        '.auth__intro-description',
        text: 'We found more than one Login.gov account with your information.',
      )
      expect(rendered).not_to have_css('.auth__form-page-body')
    end
  end
end
