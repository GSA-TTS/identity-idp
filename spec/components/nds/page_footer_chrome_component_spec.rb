require 'rails_helper'

RSpec.describe NDS::PageFooterChromeComponent, type: :component do
  before do
    allow_any_instance_of(BaseComponent).to receive(:nds_bucket?).and_return(true)
    # A few redirect-url helpers are the only external deps; stub them so the
    # component renders in isolation. The real ViewComponent test request
    # supplies request.fullpath/base_url.
    allow_any_instance_of(NDS::PageFooterChromeComponent).to receive_message_chain(
      :helpers, :contact_redirect_url
    ).and_return('/contact')
    allow_any_instance_of(NDS::PageFooterChromeComponent).to receive_message_chain(
      :helpers, :help_center_redirect_url
    ).and_return('/help')

    # This prevents the component from raising an error due to missing CSRF protection in the
    # test environment.
    allow_any_instance_of(NDS::PageFooterChromeComponent).to receive_message_chain(
      :helpers, :protect_against_forgery?
    ).and_return(false)
  end

  subject(:rendered) { render_inline(NDS::PageFooterChromeComponent.new) }

  it 'renders the unprefixed page-footer custom element + footer' do
    expect(rendered).to have_css('lg-nds-page-footer > footer.page-footer')
  end

  it 'renders the agency identifier with unprefixed classes' do
    expect(rendered).to have_css('.page-footer__agency .page-footer__agency-name')
    expect(rendered).to have_css(
      '.page-footer__agency-name', text: t('nds.footer.powered_by_gsa')
    )
  end

  it 'renders a localized experience notice with a same-page legacy link' do
    expect(rendered).to have_css(
      '[role=region].page-footer__experience-notice p.copy.copy--muted',
      text: t('nds.footer.experience_notice_link'),
    )
    expect(rendered).to have_link(
      t('nds.footer.experience_notice_link'),
      href: 'https://www.login.gov/new-user-interface/',
      class: 'link link--nowrap',
    )
    expect(rendered).to have_button(
      t('nds.footer.switch_to_legacy'),
    )
    expect(rendered).to have_css(
      "form[action='/nds/opt_out'][method='post']",
    )
  end

  context 'in another language' do
    before { I18n.locale = :es }

    it 'links the experience notice to the page in that language' do
      expect(rendered).to have_link(
        t('nds.footer.experience_notice_link'),
        href: 'https://www.login.gov/es/new-user-interface/',
      )
    end
  end

  it 'renders language + overflow menus as native details popover-menus' do
    expect(rendered).to have_css('details.page-footer__menu', count: 2)
    expect(rendered).to have_css(
      'details.page-footer__menu > summary.usa-button.usa-button--quaternary',
      count: 2,
    )
    # DS icon-button markup: a wrapped label before a trailing icon, no
    # idp-only icon-position modifier.
    expect(rendered).to have_css(
      'summary.usa-button > span:first-child + svg.usa-icon:last-child',
      count: 2,
    )
    expect(rendered).not_to have_css('.usa-button--icon-right')
    expect(rendered).to have_css(
      '.popover-menu .popover-menu__item[lang="en"]', text: 'English', visible: :all
    )
    expect(rendered).to have_css('.popover-menu .popover-menu__item[lang="es"]', visible: :all)
  end

  it 'renders the privacy and help links as quaternary footer buttons' do
    expect(rendered).to have_css(
      'a.usa-button.usa-button--quaternary', text: t('links.privacy_policy')
    )
    expect(rendered).to have_css(
      'a.page-footer__help.usa-button.usa-button--quaternary', text: t('links.help')
    )
  end

  it 'renders every footer action at the small button size so the row fits a 320px viewport' do
    expect(rendered).to have_css('.page-footer__actions .usa-button.usa-button--sm', count: 4)
    expect(rendered).not_to have_css('.page-footer__actions .usa-button:not(.usa-button--sm)')
  end

  it 'does not render legacy native select controls' do
    expect(rendered).not_to have_css('select.page-footer__select')
  end

  it 'marks the current language with aria-current and a trailing checkmark' do
    current = rendered.css('.popover-menu__item[aria-current="true"]')
    expect(current.size).to eq(1)
    expect(current.first['lang']).to eq(I18n.locale.to_s)
    expect(current.first).to have_css('.display-flex.flex-justify svg.usa-icon[aria-hidden="true"]')
    expect(rendered.css('.popover-menu__item:not([aria-current]) svg')).to be_empty
  end

  it 'keeps the whole path in the language links when the locale is a query parameter' do
    rendered = with_request_url('/sign_up/enter_email?locale=es') do
      render_inline(NDS::PageFooterChromeComponent.new)
    end

    expect(rendered).to have_css(
      ".popover-menu__item[lang='fr'][href^='/fr/sign_up/enter_email']",
      visible: :all,
    )
  end

  it 'repeats Help inside More as the design-system overflow item' do
    expect(rendered).to have_css(
      '.page-footer__popover a.popover-menu__item.page-footer__overflow-help',
      text: t('links.help'),
      visible: :all,
    )
    expect(rendered).to have_css(
      '.page-footer__actions > a.page-footer__help',
      text: t('links.help'),
    )
  end

  it 'lists only Contact and Accessibility Statement in More, as in Product Flows' do
    items = '.page-footer__popover .popover-menu__item:not(.page-footer__overflow-help)'
    labels = rendered.css(items)
      .map do |item|
      item.text.strip
    end
    expect(labels).to eq([t('links.contact'), t('nds.footer.accessibility_statement')])
    expect(rendered).not_to have_text(t('notices.privacy.privacy_act_statement'))
  end
end
