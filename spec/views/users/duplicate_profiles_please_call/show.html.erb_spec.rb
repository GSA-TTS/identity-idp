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

    it 'renders the error code as an inline field readout' do
      expect(rendered).to have_css('.copy.copy--muted p strong', text: 'LG33')
    end

    it 'keeps the help link' do
      expect(rendered).to have_link(href: MarketingSite.help_url)
    end

    it 'renders a DS status page with the error icon, heading and rule' do
      expect(rendered).to have_css('section.status-page .nds-status-icon.nds-status-icon--error')
      expect(rendered).to have_css(
        'section.status-page h1.status-page__heading',
        text: t('users.duplicate_profiles_please_call.heading'),
      )
      expect(rendered).to have_css('section.status-page hr.status-page__rule')
      expect(rendered).to have_css(
        '.status-page__body.copy.copy--muted.stack.stack--gap-24 p',
        count: 2,
      )
    end
  end
end
