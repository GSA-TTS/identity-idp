require 'rails_helper'

RSpec.describe 'session_timeout/_warning.html.erb' do
  let(:modal_presenter) { SessionTimeoutModalPresenter.new(user_fully_authenticated: false) }

  before do
    allow(view).to receive(:sp_session).and_return({})
    allow(view).to receive(:nds_layout?).and_return(nds)
    allow_any_instance_of(ModalComponent).to receive(:nds_bucket?).and_return(nds)
    render partial: 'session_timeout/warning', locals: { modal_presenter: }
  end

  context 'in the nds bucket' do
    let(:nds) { true }

    it 'renders the design-system header-bar modal with heading, copy, and stacked actions' do
      expect(rendered).to have_css('lg-modal.session-timeout-modal dialog.modal', visible: :all)
      expect(rendered).to have_css(
        '.modal__body > .modal__heading > .modal__close',
        visible: :all,
      )
      expect(rendered).not_to have_css('.modal__title', visible: :all)
      expect(rendered).to have_css(
        '.modal__content .copy.copy--centered h2',
        text: t('headings.session_timeout_warning'),
        visible: :all,
      )
      expect(rendered).to have_css(
        '.modal__content .copy.copy--centered.copy--muted lg-countdown',
        visible: :all,
      )
      expect(rendered).to have_css('.copy--muted [role="timer"]', visible: :all)

      buttons = Nokogiri::HTML(rendered).css('.modal__content .modal__actions .usa-button')
      expect(buttons.map { |b| b.text.strip }).to eq(
        [
          t('notices.timeout_warning.partially_signed_in.continue'),
          t('notices.timeout_warning.partially_signed_in.sign_out'),
        ],
      )
      expect(buttons.first['id']).to eq('session-keepalive-btn')
      expect(buttons.map { |b| b['class'].split }).to all(include('usa-button--lg'))
      expect(buttons.last['class'].split).to include('usa-button--secondary')
    end

    it 'labels and describes the dialog with the heading and the timer live region' do
      doc = Nokogiri::HTML(rendered)
      dialog = doc.css('dialog').first
      expect(dialog['aria-labelledby']).to eq(doc.css('.modal__content h2').first['id'])
      expect(dialog['aria-describedby']).to eq(doc.css('[role="timer"]').first['id'])
    end

    it 'does not render the legacy icon, divider, or utility heading' do
      expect(rendered).not_to have_css('.alert-icon, hr, .fs-20p', visible: :all)
    end

    it 'renders the design-system close button' do
      expect(rendered).to have_css(
        'button.usa-button.usa-button--secondary.usa-button--icon-only.modal__close',
        visible: :all,
      )
    end
  end

  context 'in the legacy bucket' do
    let(:nds) { false }

    it 'keeps the legacy markup' do
      expect(rendered).to have_css('.session-timeout-modal .fs-20p', visible: :all)
      expect(rendered).to have_css('#session-keepalive-btn', visible: :all)
      expect(rendered).not_to have_css('.modal__actions', visible: :all)
    end
  end
end
