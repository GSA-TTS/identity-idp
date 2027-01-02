require 'rails_helper'

RSpec.describe 'sign_up/completions/show.html.erb' do
  include LinkHelper

  let(:user) { create(:user, :proofed) }
  let(:service_provider) { create(:service_provider) }
  let(:selected_email_id) { user.email_addresses.first.id }
  let(:decrypted_pii) { {} }
  let(:requested_attributes) { [:email] }
  let(:idv_requested) { false }
  let(:completion_context) { :new_sp }
  let(:nds_layout) { false }
  let(:request_has_stepped_down) { false }

  let(:view_context) { ActionController::Base.new.view_context }
  let(:decorated_sp_session) do
    ServiceProviderSession.new(
      sp: service_provider,
      view_context: view_context,
      sp_session: {},
      service_provider_request: ServiceProviderRequestProxy.new,
    )
  end

  let(:presenter) do
    CompletionsPresenter.new(
      current_user: user,
      current_sp: service_provider,
      decrypted_pii:,
      requested_attributes:,
      idv_requested:,
      completion_context:,
      selected_email_id:,
      request_has_stepped_down:,
    )
  end

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    allow(view).to receive(:current_sp).and_return(service_provider)
    @user = user
    @presenter = presenter
    allow(view).to receive(:decorated_sp_session).and_return(decorated_sp_session)
  end

  it 'shows the app name, not the agency name' do
    render

    text = view_context.strip_tags(rendered)
    expect(text).to include(service_provider.friendly_name)
    expect(text).to_not include(service_provider.agency.name)
    expect(text).to include(
      view_context.strip_tags(
        t(
          'help_text.requested_attributes.intro_html',
          sp_html: content_tag(:strong, service_provider.friendly_name),
        ),
      ),
    )
  end

  it 'shows cancel link on completion screen' do
    render
    expect(rendered).to have_link(
      t('links.cancel'),
      href: sign_up_completed_cancel_path,
    )
  end

  it 'shows how the information will be shared with the sp' do
    render
    expect(rendered).to include(
      t(
        'sign_up.information_sharing_html',
        app_name: APP_NAME,
        link_html: new_tab_link_to(
          t('notices.privacy.privacy_act_statement'),
          MarketingSite.privacy_act_statement_url,
        ),
      ),
    )
  end

  context 'select email to send to partner' do
    it 'shows email change link' do
      render

      expect(rendered).to include(t('help_text.requested_attributes.change_email_link'))
    end
  end

  context 'the all_emails scope is requested' do
    let(:requested_attributes) { [:email, :all_emails] }

    it 'renders all of the user email addresses' do
      create(:email_address, user: user)
      user.reload

      render

      emails = user.reload.email_addresses.map(&:email)

      expect(rendered).to include(t('help_text.requested_attributes.all_emails'))
      expect(rendered).to include(emails.first)
      expect(rendered).to include(emails.last)
    end
  end

  context 'idv' do
    let(:idv_requested) { true }
    let(:requested_attributes) { [:email, :social_security_number, :verified_at] }
    let(:decrypted_pii) do
      {
        first_name: 'Testy',
        last_name: 'Testerson',
        ssn: '900123456',
        address1: '123 main st',
        address2: 'apt 123',
        city: 'Washington',
        state: 'DC',
        zipcode: '20405',
        dob: '1990-01-01',
        phone: '+12022121000',
      }
    end

    it 'masks the SSN' do
      render
      expect(rendered).to include('9**-**-***6')
    end

    it 'renders the attribute icons in the success color' do
      render
      expect(rendered).to have_css('.usa-icon-list__icon.text-success')
      expect(rendered).not_to have_css('.usa-icon-list__icon.text-base')
    end

    context 'when the request has stepped down' do
      let(:request_has_stepped_down) { true }

      it 'renders the stepped down heading and intro' do
        render

        text = view_context.strip_tags(rendered)
        expect(text).to include(
          t('titles.sign_up.completion_stepped_down', sp: service_provider.friendly_name),
        )
        expect(text).to include(
          view_context.strip_tags(
            t(
              'help_text.requested_attributes.stepped_down_html',
              app_name: APP_NAME,
              sp_html: service_provider.friendly_name,
            ),
          ),
        )
      end

      it 'renders the attribute icons in the base color' do
        render
        expect(rendered).to have_css('.usa-icon-list__icon.text-base')
        expect(rendered).not_to have_css('.usa-icon-list__icon.text-success')
      end
    end

    it 'renders verified_at in the local timezone' do
      render
      formatted_verified_at = l(
        user.active_profile.verified_at.in_time_zone('UTC'),
        format: t('time.formats.event_timestamp'),
      )
      expect(rendered).to include(formatted_verified_at)
    end

    context 'when document_images and document_metadata is in the requested attributes' do
      let(:requested_attributes) { [:document_images, :document_metadata] }

      before do
        allow(service_provider).to receive(:document_images_sharing_allowed?).and_return(true)
      end

      it 'renders the document images and metadata display sections' do
        render

        expect(rendered).to include(t('help_text.requested_attributes.document_images'))
        expect(rendered).to include(t('sign_up.completed.document_images.description'))

        expect(rendered).to include(t('help_text.requested_attributes.document_metadata'))
        expect(rendered).to include(t('sign_up.completed.document_metadata.description'))
      end
    end
  end

  describe 'MFA CTA banner' do
    let(:multiple_factors_enabled) { nil }

    before do
      @multiple_factors_enabled = multiple_factors_enabled
    end

    context 'with multiple factors disabled' do
      let(:multiple_factors_enabled) { false }

      it 'shows a banner if the user selects one MFA option' do
        render
        expect(rendered).to have_content(t('mfa.second_method_warning.text'))
      end
    end

    context 'with multiple factors enabled' do
      let(:multiple_factors_enabled) { true }

      it 'does not show a banner' do
        render
        expect(rendered).not_to have_content(t('mfa.second_method_warning.text'))
      end
    end
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    context 'with multiple factors disabled' do
      before { @multiple_factors_enabled = false }

      it 'shows the second-method warning with an add-method action' do
        render

        expect(rendered).to have_css(
          '.usa-alert--warning.usa-alert--with-action .usa-alert__text',
          text: t('nds.mfa.second_method_warning'),
        )
        expect(rendered).to have_link(t('mfa.add'), href: authentication_methods_setup_path)
        expect(rendered).not_to have_content(t('mfa.second_method_warning.link'))
      end
    end
    let(:idv_requested) { true }
    let(:requested_attributes) { %i[email given_name family_name address social_security_number] }
    let(:decrypted_pii) { Pii::Attributes.new_from_hash(Idp::Constants::MOCK_IDV_APPLICANT_WITH_SSN) }

    before { render }

    it 'renders the identity-verified card with summary rows, actions and NIST seal' do
      expect(rendered).to have_css('.auth--form-page h1', text: t('nds.completions.heading_idv'))
      expect(rendered).to have_css(
        '.auth__intro-description',
        text: service_provider.friendly_name,
      )
      expect(rendered).not_to have_css('.auth__intro-description strong')
      expect(rendered).to have_css(
        '.card--elevated .nds-summary__label',
        text: t('help_text.requested_attributes.full_name'),
      )
      expect(rendered).to have_css(
        '.card--elevated .masked-text .masked-text__concealed',
        text: /•••-••-\d{4}/,
      )
      expect(rendered).to have_css(
        '.card--elevated button[type=submit]',
        text: t('forms.buttons.continue'),
      )
      expect(rendered).to have_link(t('links.cancel'), href: sign_up_completed_cancel_path)
    end

    it 'names the submit button in the intro, in each language' do
      I18n.available_locales.each do |locale|
        I18n.with_locale(locale) do
          page = Capybara.string(render)
          intro = page.find('.auth__intro-description').text
          button = page.find('.card--elevated button[type=submit]').text.strip

          expect(intro).to include(button), "#{locale}: #{intro}"
        end
      end
    end

    it 'renders the NIST badge below the summary card' do
      expect(rendered).to have_css(
        '.card--elevated + .nist-badge .nist-badge__title',
        text: t('nds.nist_badge.title'),
      )
    end

    it 'renders no agency seal when the SP has no logo' do
      expect(rendered).not_to have_css('.agency-seal')
    end

    it 'uses the DS mobile heading size and no default form top margin' do
      expect(rendered).to have_css('.auth--form-page .auth__intro h1')
      expect(rendered).to have_css("form[action='#{sign_up_completed_path}']")
      expect(rendered).to have_no_css('form.margin-top-4')
    end

    context 'when the SP has a logo' do
      let(:service_provider) { create(:service_provider, logo: 'DOS.svg') }

      it 'renders the hero agency seal above the heading' do
        seal_selector = '.auth__header--with-media .agency-seal.agency-seal--hero ' \
                        '> img.agency-seal__image'
        expect(rendered).to have_css("#{seal_selector}[alt=''][src='#{service_provider.logo_url}']")
        expect(rendered).to have_css('.auth__header--with-media .agency-seal', count: 1)
        expect(rendered).not_to have_css('.auth__media')
      end
    end

    it 'sets the header progress to Verification substep 12 / 12' do
      progress = view.content_for(:nds_header_progress)
      expect(progress).to have_css(
        '.progress__step[aria-current="step"] .usa-sr-only',
        text: t('step_indicator.substep', current: 12, total: 12),
      )
    end

    context 'when the request has stepped down' do
      let(:request_has_stepped_down) { true }
      let(:decrypted_pii) { Pii::Attributes.new }
      let(:requested_attributes) { %i[email] }

      it 'says identity was not verified instead of "Identity verified"' do
        heading = t('titles.sign_up.completion_stepped_down', sp: service_provider.friendly_name)
        expect(rendered).to have_css('.auth--form-page h1', text: heading)
        expect(rendered).not_to have_content(t('nds.completions.heading_idv'))
        expect(view.content_for(:title)).to eq(heading)
        expect(view_context.strip_tags(rendered)).to include(
          view_context.strip_tags(
            t(
              'help_text.requested_attributes.stepped_down_html',
              app_name: APP_NAME,
              sp_html: service_provider.friendly_name,
            ),
          ),
        )
      end
    end

    context 'when identity verification was not requested' do
      let(:idv_requested) { false }
      let(:requested_attributes) { %i[email] }

      it 'does not render the header progress' do
        expect(view.content_for?(:nds_header_progress)).to eq(false)
      end

      it 'omits the Edit email action and the Privacy Act line, as in Figma' do
        expect(rendered).to have_css(
          '.card--elevated .nds-summary__label',
          text: t('help_text.requested_attributes.email'),
        )
        expect(rendered).not_to have_link(t('forms.buttons.edit'))
        expect(rendered).not_to have_link(t('notices.privacy.privacy_act_statement'))
      end

      it 'renders the NIST badge below the summary card' do
        expect(rendered).to have_css(
          '.card--elevated ~ .nist-badge .nist-badge__title',
          text: t('nds.nist_badge.title'),
        )
      end

      context 'with multiple factors disabled' do
        before do
          @multiple_factors_enabled = false
          render
        end

        it 'shows the second-method warning between the intro and the summary card' do
          expect(rendered).to have_css('.usa-alert--warning', count: 1)
          expect(rendered).to have_css(
            '.auth__header + .usa-alert--warning + .auth__form-page-body .card--elevated',
          )
          expect(rendered).not_to have_css('.card--elevated .usa-alert--warning')
        end
      end

      context 'with multiple factors disabled during account creation' do
        before do
          @multiple_factors_enabled = false
          @in_account_creation_flow = true
          render
        end

        it 'does not show the second-method warning' do
          expect(rendered).not_to have_css('.usa-alert--warning')
          expect(rendered).not_to have_content(t('nds.mfa.second_method_warning'))
        end
      end
    end

    it 'keeps the Edit email action and omits the Privacy Act line Figma omits' do
      expect(rendered).to have_link(
        t('nds.completions.edit_email_label'),
        href: sign_up_select_email_path,
      )
      expect(rendered).not_to have_link(t('notices.privacy.privacy_act_statement'))
    end
  end

  context 'with an SP logo in the default layout' do
    let(:service_provider) { create(:service_provider, logo: 'DOS.svg') }

    it 'does not render the NDS agency seal' do
      render

      expect(rendered).not_to have_css('.agency-seal')
    end
  end
end
