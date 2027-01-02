require 'rails_helper'

RSpec.describe 'idv/shared/ssn.html.erb' do
  include Devise::Test::ControllerHelpers

  let(:threatmetrix_enabled) { nil }
  let(:lexisnexis_threatmetrix_org_id) { 'test_org_id' }
  let(:session_id) { 'ABCD-1234' }
  let(:js_domain) { 'h.online-metrix.net' }

  let(:tags_js_url) do
    "https://#{js_domain}/fp/tags.js?org_id=#{lexisnexis_threatmetrix_org_id}&session_id=#{session_id}"
  end

  let(:tags_iframe_url) do
    "https://#{js_domain}/fp/tags?org_id=#{lexisnexis_threatmetrix_org_id}&session_id=#{session_id}"
  end

  let(:sp_name) { 'SP' }
  let(:nds_layout) { false }

  before :each do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    allow(view).to receive(:url_for).and_return('https://example.com/')

    allow(IdentityConfig.store).to receive(:proofing_device_profiling)
      .and_return(threatmetrix_enabled ? :enabled : :disabled)
    allow(IdentityConfig.store)
      .to receive(:lexisnexis_threatmetrix_org_id).and_return(lexisnexis_threatmetrix_org_id)

    assign(
      :ssn_presenter,
      Idv::SsnPresenter.new(
        sp_name: sp_name, ssn_form: Idv::SsnFormatForm.new(nil),
        step_indicator_steps: Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS
      ),
    )
    render template: 'idv/shared/ssn', locals: {
      threatmetrix_session_id: session_id,
      threatmetrix_javascript_urls: [tags_js_url],
      threatmetrix_iframe_url: tags_iframe_url,
    }
  end

  context 'with a service provider' do
    it 'contains a no-ssn exit link' do
      expect(rendered).to have_content(t('doc_auth.info.no_ssn'))
      expect(rendered).to have_content(
        t(
          'doc_auth.info.exit.with_sp', app_name: APP_NAME,
                                        sp_name: 'SP'
        ),
      )
    end
  end

  context 'without a service provider' do
    let(:sp_name) { nil }

    it 'contains a no-ssn exit link' do
      expect(rendered).to have_content(t('doc_auth.info.no_ssn'))
      expect(rendered).to have_content(t('doc_auth.info.exit.without_sp'))
    end
  end

  context 'when threatmetrix collection enabled' do
    let(:threatmetrix_enabled) { true }

    context 'and entering ssn for the first time' do
      describe '<script> tag' do
        it 'is rendered' do
          expect_script_tag_rendered
        end
      end

      describe '<noscript> tag' do
        it 'is rendered' do
          expect_noscript_tag_rendered
        end
      end

      context 'session id not specified' do
        let(:session_id) { nil }

        it 'does not render <script> tag' do
          expect_script_tag_not_rendered
        end
        it 'does not render <noscript> tag' do
          expect_noscript_tag_not_rendered
        end
      end
    end
  end

  context 'threatmetrix collection disabled' do
    let(:threatmetrix_enabled) { false }

    it 'does not render <script> tag' do
      expect_script_tag_not_rendered
    end
    it 'does not render <noscript> tag' do
      expect_noscript_tag_not_rendered
    end
  end

  context 'when itin feature is enabled' do
    before do
      assign(
        :ssn_presenter,
        Idv::SsnPresenter.new(
          sp_name: sp_name, ssn_form: Idv::SsnFormatForm.new(nil),
          step_indicator_steps: Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS,
          itin_enabled: true
        ),
      )
      render template: 'idv/shared/ssn', locals: {
        threatmetrix_session_id: session_id,
        threatmetrix_javascript_urls: [tags_js_url],
        threatmetrix_iframe_url: tags_iframe_url,
      }
    end

    it 'renders the form tab for ssn and itin' do
      expect(rendered).to have_css('div#form-tab-component')
      expect(rendered).to have_button('SSN')
      expect(rendered).to have_text(t('doc_auth.headings.ssn'))
      expect(rendered).to have_text(t('doc_auth.info.ssn'))
      expect(rendered).to have_text(t('doc_auth.info.learn_more'))
      expect(rendered).to have_text(t('doc_auth.headings.no_ssn_or_itin'))
      expect(rendered).to have_text(t('doc_auth.info.no_ssn_or_itin'))
      expect(rendered).to have_field(name: 'doc_auth[ssn]')
      expect(rendered).to have_button('ITIN', class: 'usa-button--outline')
      expect(rendered).to have_text(t('doc_auth.headings.itin'))
      expect(rendered).to have_text(t('doc_auth.info.itin'))
      expect(rendered).to have_text(t('doc_auth.info.learn_more'))
      expect(rendered).to have_text(t('doc_auth.headings.no_ssn_or_itin'))
      expect(rendered).to have_text(t('doc_auth.info.no_ssn_or_itin'))
      expect(rendered).to have_css('input[name="doc_auth[itin]"]', visible: false)
    end

    it 'gives an example ITIN that the ITIN form accepts' do
      itin_panel = Nokogiri::HTML(rendered).css('section[role=tabpanel]').find do |panel|
        panel.at_css('input[name="doc_auth[itin]"]')
      end
      example = itin_panel.text[/#{Regexp.escape(t('forms.example'))} ([\d-]+)/, 1]

      expect(example).to be_present
      expect(Idv::ItinFormatForm.new(nil).submit(itin: example).success?).to eq(true)
    end
  end

  context 'when itin feature is enabled and the itin tab is active with errors' do
    before do
      itin_form = Idv::ItinFormatForm.new(nil)
      itin_form.submit(itin: '123-45-6789')
      assign(
        :ssn_presenter,
        Idv::SsnPresenter.new(
          sp_name: sp_name, ssn_form: Idv::SsnFormatForm.new(nil),
          step_indicator_steps: Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS,
          itin_enabled: true, itin_form: itin_form, active_tab: :itin
        ),
      )
      render template: 'idv/shared/ssn', locals: {
        threatmetrix_session_id: session_id,
        threatmetrix_javascript_urls: [tags_js_url],
        threatmetrix_iframe_url: tags_iframe_url,
      }
    end

    it 'activates the itin tab and renders the itin error' do
      expect(rendered).to have_button('ITIN')
      expect(rendered).not_to have_button('ITIN', class: 'usa-button--outline')
      expect(rendered).to have_button('SSN', class: 'usa-button--outline')
      expect(rendered).to have_text(t('idv.errors.pattern_mismatch.itin_start'))
    end
  end

  def expect_script_tag_rendered
    expect(rendered).to have_css("script[nonce][src='#{tags_js_url}']", visible: false)
  end

  def expect_noscript_tag_rendered
    expect(rendered).to have_css(
      "noscript iframe[src='#{tags_iframe_url}'][sandbox='']",
      visible: false,
    )
  end

  def expect_session_id_input_rendered
    expect(rendered)
      .to have_css(
        "input[type=hidden][name='doc_auth[threatmetrix_session_id]'][value='#{session_id}']",
        visible: false,
      )
  end

  def expect_script_tag_not_rendered
    expect(rendered).not_to have_css("script[src*='#{js_domain}']", visible: false)
  end

  def expect_noscript_tag_not_rendered
    expect(rendered).not_to have_css("noscript iframe[src*='#{js_domain}']", visible: false)
  end

  def expect_session_id_input_not_rendered
    expect(rendered)
      .not_to have_css('input[name="doc_auth[threatmetrix_session_id]"]', visible: false)
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }
    let(:updating_ssn) { false }
    let(:step_indicator_steps) { Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS }

    before do
      assign(
        :ssn_presenter,
        Idv::SsnPresenter.new(
          sp_name: sp_name,
          ssn_form: Idv::SsnFormatForm.new(updating_ssn ? '900-12-3456' : nil),
          step_indicator_steps:,
        ),
      )
      render template: 'idv/shared/ssn', locals: {
        threatmetrix_session_id: nil, threatmetrix_javascript_urls: [], threatmetrix_iframe_url: nil
      }
    end

    it 'renders the SSN card with a password-style masked input and continue' do
      expect(rendered).to have_css('.auth--form-page h1', text: t('doc_auth.headings.ssn'))
      expect(rendered).to have_css(
        '.auth__intro-description',
        text: t('nds.ssn.info', app_name: APP_NAME),
      )
      expect(rendered).to have_css('.usa-input--ssn .usa-input__control--ssn[name="doc_auth[ssn]"]')
      expect(rendered).to have_css(
        '.usa-input--ssn input[type=hidden][data-nds-ssn-value]',
        visible: :all,
      )
      expect(rendered).to have_css('button.usa-input__toggle[data-nds-ssn-toggle]')
      expect(rendered).to have_css(
        '.auth__actions button[type=submit]',
        text: t('forms.buttons.continue'),
      )
    end

    it 'renders the no-SSN exit off-ramp under a divider below the actions' do
      expect(rendered).to have_css('.auth__actions hr.divider + p.copy.copy--muted.copy--centered')
      expect(rendered).to have_css(
        '.auth__actions p.copy--muted',
        text: t('doc_auth.headings.no_ssn'),
      )
      expect(rendered).not_to have_text(t('doc_auth.info.no_ssn'))
      expect(rendered).to have_css(
        '.auth__actions p.copy--muted a.link--unbroken',
        text: t('nds.ssn.return_to_sp', sp_name:),
      )
    end

    it 'leaves the test-SSN hint to the sandbox testing card instead of a visible alert' do
      expect(rendered).not_to have_text(t('doc_auth.instructions.test_ssn'))
      expect(rendered).to have_css(
        "[hidden][data-sandbox-testing-note='#{t('doc_auth.instructions.test_ssn')}']",
        visible: :all,
      )
    end

    it 'sets the verification header progress' do
      expect(view.content_for(:nds_header_progress)).to have_css(
        '.progress .progress__step[aria-current="step"]',
      )
    end

    it 'puts the form-page card directly inside the form' do
      expect(rendered).to have_css('form > .auth--form-page')
    end

    context 'in the in-person proofing flow' do
      let(:step_indicator_steps) { Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS_IPP }

      it 'has no header progress and uses the in-person description (Figma 1040:16077)' do
        # The file-level before block already rendered once with the remote steps; the in-person
        # render must not add a second stepper.
        expect(Capybara.string(view.content_for(:nds_header_progress))).to have_css(
          '.progress',
          count: 1,
        )
        expect(rendered).to have_css('.auth__intro-description', text: t('doc_auth.info.ssn'))
        expect(rendered).not_to have_text(t('nds.ssn.info', app_name: APP_NAME))
      end
    end

    context 'when updating the SSN' do
      let(:updating_ssn) { true }

      it 'still renders the no-SSN exit off-ramp' do
        expect(rendered).to have_css(
          '.auth__actions hr.divider + p.copy--muted',
          text: t('doc_auth.headings.no_ssn'),
        )
      end

      it 'keeps the enter heading and Continue, with the prefilled value and a back action' do
        expect(rendered).to have_css('h1', text: t('doc_auth.headings.ssn'))
        expect(rendered).to have_css('.usa-input__control--ssn[value="•••-••-•••6"]')
        expect(rendered).to have_css('input[data-nds-ssn-value][value="900123456"]', visible: :all)
        expect(rendered).to have_css('button[type=submit]', text: t('forms.buttons.continue'))
        expect(rendered).to have_link(t('forms.buttons.back'), href: idv_verify_info_path)
      end
    end
  end
end
