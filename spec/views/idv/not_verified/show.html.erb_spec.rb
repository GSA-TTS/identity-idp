require 'rails_helper'

RSpec.describe 'idv/not_verified/show.html.erb' do
  let(:sp_name) { nil }
  let(:nds_layout) { false }

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    allow(view).to receive(:decorated_sp_session).and_return(
      instance_double(ServiceProviderSession, sp_name: sp_name),
    )

    render
  end

  context 'without an sp' do
    it 'renders the fail link text with application name' do
      expect(rendered).to have_text(
        strip_tags(
          t(
            'idv.failure.verify.fail_link_html',
            sp_name: APP_NAME,
          ),
        ),
      )
    end
  end

  context 'with an sp' do
    let(:sp_name) { 'Department of Departments' }
    it 'renders the fail link text with the SP name' do
      expect(rendered).to have_text(
        strip_tags(
          t('idv.failure.verify.fail_link_html', sp_name: sp_name),
        ),
      )
    end
  end

  describe('exit button') do
    it 'is rendered' do
      expect(rendered).to have_selector(
        'a',
        text: t('idv.failure.verify.exit', app_name: APP_NAME),
      )
    end
    it 'links to the right place' do
      expect(rendered).to have_link(
        t('idv.failure.verify.exit', app_name: APP_NAME),
        href: return_to_sp_failure_to_proof_path,
      )
    end
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'renders the exit as the only action' do
      expect(rendered).to have_link(
        t('links.exit_login', app_name: APP_NAME),
        href: return_to_sp_failure_to_proof_path(step: 'verify_info', location: 'show'),
      )
      expect(rendered).not_to have_css('.auth__actions a.usa-button--tertiary')
    end

    it 'renders the without-SP intro' do
      expect(rendered).to have_css(
        '.auth__intro-description',
        text: t('nds.idv_status.not_verified.without_sp'),
      )
    end

    context 'with an sp' do
      let(:sp_name) { 'Department of Departments' }

      it 'returns to the SP and tells the user to contact them' do
        expect(rendered).to have_css(
          '.auth__intro-description',
          text: strip_tags(t('nds.idv_status.not_verified.with_sp', sp_name:)),
        )
        expect(rendered).to have_link(
          t('idv.failure.exit.return_to_sp', sp_name:),
          href: return_to_sp_failure_to_proof_path(step: 'verify_info', location: 'show'),
        )
      end
    end
  end
end
