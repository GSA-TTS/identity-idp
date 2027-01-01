require 'rails_helper'

RSpec.describe 'users/sts_consent/new.html.erb' do
  let(:user) { build_stubbed(:user, :fully_registered) }
  let(:target_sp) { create(:service_provider) }
  let(:target_issuer) { target_sp.issuer }
  let(:target_resource) {  create(:sts_resource, issuer: target_issuer) }
  let(:nds_layout) { false }
  let(:actor_issuer) { 'urn:gov:gsa:openidconnect:sp:actor' }

  before do
    allow(view).to receive(:current_user).and_return(user)
    allow(view).to receive(:nds_layout?).and_return(nds_layout)

    @sts_presenter = StsConsentPresenter.new(resource: target_resource, sp: target_sp)
    @sts_consent_form = StsConsentForm.new(
      user: user, target_issuer: target_issuer,
      actor_issuer: actor_issuer
    )
  end

  it 'has a localized title' do
    expect(view).to receive(:title=)
      .with(t('titles.sts_consent', america_gov_name: AMERICA_GOV_NAME))

    render
  end

  it 'displays the heading and content' do
    render

    expect(rendered).to have_css(
      'h1.page-heading',
      text: t('sts_consent.heading', america_gov_name: AMERICA_GOV_NAME),
    )
    expect(rendered).to have_content(
      t('sts_consent.content', america_gov_name: AMERICA_GOV_NAME),
    )
  end

  it 'links to MyTravelGov in a new tab' do
    render

    expect(rendered).to have_css(
      ".usa-accordion__content a[href='https://mytravel.state.gov/s/'][target='_blank']",
      text: t('sts_consent.learn_more'),
    )
  end

  it 'submits consent with the allow and continue button' do
    render

    expect(rendered).to have_css("form[action='#{sts_consent_path}']")
    expect(rendered).to have_css(
      "input[type=hidden][name='sts_consent_form[consent_given]']" \
      "[value='#{StsConsentForm::CONSENT_GIVEN_VALUE}']",
      visible: :all,
    )
    expect(rendered).to have_button(t('sts_consent.allow_and_continue'))
  end

  it 'links to the sts consent cancel flow' do
    render

    expect(rendered).to have_link(
      t('sts_consent.cancel_and_return', america_gov_name: AMERICA_GOV_NAME),
      href: sts_consent_cancel_path,
    )
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'has a localized title' do
      expect(view).to receive(:title=)
        .with(t('nds.sts_consent.heading', america_gov_name: AMERICA_GOV_NAME))

      render
    end

    it 'asks the layout for the signed-in header with the account email menu' do
      render

      expect(view.content_for(:nds_signed_in_header)).to eq('true')
    end

    it 'displays the heading and content in the NDS consent layout' do
      render

      expect(rendered).to have_css(
        '.consent.consent--single .consent__header h1.consent__heading',
        text: t('nds.sts_consent.heading', america_gov_name: AMERICA_GOV_NAME),
      )
      expect(rendered).to have_css(
        '.consent__header p.consent__description',
        text: t(
          'nds.sts_consent.content',
          america_gov_name: AMERICA_GOV_NAME,
          app_name: APP_NAME,
        ),
      )
    end

    it 'shows the agency service as a collapsed disclosure row' do
      render

      expect(rendered).to have_css('details.card.consent-service:not([open])')
      expect(rendered).to have_css(
        'summary.consent-service__summary .agency-seal > img.agency-seal__image[alt=""]',
        visible: :all,
      )
      expect(rendered).to have_css(
        '.consent-service__title',
        text: target_sp.friendly_name,
        visible: :all,
      )
      expect(rendered).to have_css(
        '.consent-service__description',
        text: target_resource.consent_text['en']['service_permission'],
        visible: :all,
      )
      expect(rendered).to have_css(
        '.consent-service__details h2.consent-service__label',
        count: 3,
        visible: :all,
      )
    end

    it 'links to MyTravelGov in a new tab' do
      render

      expect(rendered).to have_css(
        ".consent-service__details a.link.link--primary[href='https://mytravel.state.gov/s/']" \
        "[target='_blank']",
        text: t('nds.dashboard_account.learn_more'),
        visible: :all,
      )
    end

    context 'with another configured service' do
      let(:target_sp) { create(:service_provider, friendly_name: 'Example Benefits') }
      let(:target_resource) do
        create(
          :sts_resource,
          issuer: target_issuer,
          consent_image_uri: 'sp-logos/generic.svg',
          learn_link: 'https://benefits.example.gov/learn',
          consent_text: %w[en es fr zh].index_with do
            {
              'about' => 'Apply for benefits online',
              'permissions_description' => 'See your benefit applications.',
              'service_permission' => 'Check your benefit status',
              'shared_info_description' => 'Full name and mailing address',
            }
          end,
        )
      end

      it 'shows that service, not the Department of State' do
        render

        details = Nokogiri::HTML(rendered).at_css('details.consent-service')
        text = details.text.squish
        expect(text).to include('Example Benefits', 'Check your benefit status')
        expect(text).to include('Apply for benefits online', 'See your benefit applications.')
        expect(text).to include('Full name and mailing address')
        expect(text).to include(
          t(
            'nds.sts_consent.shared_information_heading',
            america_gov_name: AMERICA_GOV_NAME,
            service_name: 'Example Benefits',
          ),
        )
        expect(text).not_to include('MyTravelGov', 'Department of State', 'passport')
        expect(details.at_css('img.agency-seal__image')['src']).to include('generic')
        expect(details.at_css("a[href='https://benefits.example.gov/learn']")).to be_present
        expect(details.at_css("a[href='https://mytravel.state.gov/s/']")).to be_nil
      end
    end

    it 'submits consent with the allow button' do
      render

      expect(rendered).to have_css(".consent__actions form[action='#{sts_consent_path}']")
      expect(rendered).to have_css(
        "input[type=hidden][name='sts_consent_form[consent_given]']" \
        "[value='#{StsConsentForm::CONSENT_GIVEN_VALUE}']",
        visible: :all,
      )
      expect(rendered).to have_css(
        'button.usa-button.usa-button--lg.usa-button--full-width',
        text: t('nds.sts_consent.allow'),
      )
    end

    it 'links to the sts consent cancel flow' do
      render

      expect(rendered).to have_css(
        ".consent__actions a.usa-button.usa-button--tertiary.usa-button--lg" \
        ".usa-button--full-width[href='#{sts_consent_cancel_path}']",
        text: t('nds.sts_consent.cancel_and_return', america_gov_name: AMERICA_GOV_NAME),
      )
    end
  end
end
