require 'rails_helper'

RSpec.describe 'layouts/nds/application.html.erb' do
  include Devise::Test::ControllerHelpers

  let(:user) { create(:user, :fully_registered, email: 'form-page@example.com') }

  before do
    allow(view).to receive(:current_user).and_return(user)
    allow(view).to receive(:current_sp).and_return(nil)
    allow(view).to receive(:user_fully_authenticated?).and_return(true)
    allow(view).to receive(:decorated_sp_session).and_return(
      ServiceProviderSessionCreator.new(
        sp: nil,
        view_context: nil,
        sp_session: {},
        service_provider_request: ServiceProviderRequestProxy.new,
      ).create_session,
    )
    allow(view.request).to receive(:original_fullpath).and_return('/add/email')
    view.title = 'Add email'
    view.view_flow.set(:layout, '<h1>Page body</h1>'.html_safe)
  end

  it 'renders the default NDS chrome without the signed-in header' do
    render

    expect(rendered).to have_css('header.auth-page__top-chrome .auth-page__logo-banner')
    expect(rendered).not_to have_css('header.account-header')
    expect(rendered).to have_css('main.auth-page__main h1', text: 'Page body')
  end

  it 'renders no empty flash wrapper in the main stack when there is no flash' do
    render

    main = Nokogiri::HTML(rendered).at_css('main.auth-page__main')
    expect(main.element_children.map(&:name)).to eq(['h1'])
  end

  it 'wraps the layout flash when there is one' do
    flash[:success] = 'Saved'
    render

    expect(rendered).to have_css('main.auth-page__main > div > .usa-alert', text: 'Saved')
    expect(rendered).not_to have_css('.auth-page__flash')
  end

  it 'gives page content the 24px Product Flows mobile gutter' do
    render

    expect(rendered).to have_css('.padding-x-1.tablet\\:padding-x-0 > main.auth-page__main')
  end

  it 'leaves the mobile gutter to the DS on auth-entry pages' do
    view.content_for(:nds_auth_entry, 'true')
    render

    expect(rendered).to have_css('main.auth-page__main')
    expect(rendered).not_to have_css('.padding-x-1')
  end

  it 'uses the DS mobile-compact density by default (Product Flows mobile insets)' do
    render

    expect(rendered).to have_css('.auth-page.auth-page--density-mobile-compact')
  end

  context 'when the page asks for another DS page density' do
    before { view.content_for(:nds_page_density, 'spacious') }

    it 'puts that density modifier on the page shell' do
      render

      expect(rendered).to have_css('.auth-page.auth-page--density-spacious')
    end
  end

  context 'when a signed-in auth-flow page asks for the signed-in header' do
    before { view.content_for(:nds_signed_in_header, 'true') }

    it 'renders the account email menu and keeps the auth-flow density' do
      render

      expect(rendered).to have_css(
        'header.account-header .account-header__menu-email',
        text: 'form-page@example.com',
      )
      expect(rendered).not_to have_css('header.auth-page__top-chrome')
      expect(rendered).to have_css('.auth-page.auth-page--density-mobile-compact')
    end

    it 'keeps the default chrome without a signed-in user' do
      allow(view).to receive(:current_user).and_return(nil)
      render

      expect(rendered).to have_css('header.auth-page__top-chrome')
      expect(rendered).not_to have_css('header.account-header')
    end
  end

  context 'when the page asks for the signed-in account header' do
    before { view.content_for(:nds_account_header, 'true') }

    it 'keeps the default page density' do
      render

      expect(rendered).not_to have_css('.auth-page--density-mobile-compact')
    end

    it 'renders the account header in place of the default chrome' do
      render

      expect(rendered).to have_css('.official-banner', count: 1)
      expect(rendered).to have_css(
        'header.account-header .account-header__menu-email',
        text: 'form-page@example.com',
      )
      expect(rendered).to have_css('header.account-header details.account-mobile-menu')
      expect(rendered).not_to have_css('header.auth-page__top-chrome')
    end

    it 'keeps the page in the centered NDS main column, without the side navigation' do
      render

      expect(rendered).to have_css('main.auth-page__main#main-content h1', text: 'Page body')
      expect(rendered).not_to have_css('.account-shell')
    end

    it 'marks the navigation item the page names as current in the mobile menu' do
      view.content_for(:nds_account_nav_current, 'account')

      render

      expect(rendered).to have_css(
        '.account-mobile-menu .account-nav__link--current',
        text: t('nds.account_nav.account'),
        visible: :all,
      )
    end
  end
end

RSpec.describe 'layouts/nds/application.html.erb' do
  include Devise::Test::ControllerHelpers

  let(:current_sp) { nil }
  let(:sp_name) { nil }

  before do
    allow(view).to receive(:nds_layout?).and_return(true)
    allow(view).to receive(:current_sp).and_return(current_sp)
    allow(view).to receive(:decorated_sp_session)
      .and_return(instance_double(ServiceProviderSession, sp_name:))
    allow(view).to receive(:user_fully_authenticated?).and_return(false)
    allow(view.request).to receive(:original_fullpath).and_return('/foobar')
    allow(view).to receive(:url_for).and_return('/')
    view.title = 'Example'
  end

  it 'renders the header without agency co-branding when no SP is in session' do
    render

    expect(rendered).to have_css('header.auth-page__top-chrome .auth-page__logo-banner')
    expect(rendered).not_to have_css('.auth-page__logo-banner-agency')
  end

  context 'with a service provider logo in session' do
    let(:current_sp) { build(:service_provider, logo: 'DOS.svg') }
    let(:sp_name) { 'Department of State' }

    it 'co-brands the header with the 24px agency seal named for the SP' do
      seal_selector = '.auth-page__logo-banner-agency .agency-seal.agency-seal--24 ' \
                      '> img.agency-seal__image'
      render

      expect(rendered).to have_css(
        "#{seal_selector}[alt='Department of State'][src='#{current_sp.logo_url}']",
      )
      expect(view).to have_received(:current_sp).once
    end

    it 'keeps the agency seal next to the progress stepper' do
      view.content_for(:nds_header_progress, 'STEPPER')
      render

      expect(rendered).to have_css('.auth-page__logo-banner-agency .agency-seal')
      expect(rendered).to have_css('.auth-page__top-chrome-progress', text: 'STEPPER')
    end

    it 'leaves the agency out of the header on auth-entry pages' do
      view.content_for(:nds_auth_entry, 'true')
      render

      expect(rendered).to have_css('.auth-page__logo-banner')
      expect(rendered).not_to have_css('.auth-page__logo-banner-agency')
    end
  end

  context 'with a service provider logo but no SP name' do
    let(:current_sp) { build(:service_provider, logo: 'DOS.svg') }
    let(:sp_name) { nil }

    it 'renders no agency seal rather than one with an empty alt' do
      render

      expect(rendered).not_to have_css('.auth-page__logo-banner-agency')
    end
  end

  context 'with a service provider without a logo' do
    let(:current_sp) { build(:service_provider, logo: nil) }
    let(:sp_name) { 'Test Service Provider' }

    it 'renders no agency co-branding' do
      render

      expect(rendered).not_to have_css('.auth-page__logo-banner-agency')
    end
  end
end
