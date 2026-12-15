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

    it 'renders the title, description and actions in the design-system modal slots' do
      expect(rendered).to have_css('lg-modal.session-timeout-modal dialog.modal', visible: :all)
      expect(rendered).to have_css(
        '.modal__body > .modal__heading > h2.modal__title',
        text: t('headings.session_timeout_warning'),
        visible: :all,
      )
      expect(rendered).to have_css(
        '.modal__heading > .modal__title + .modal__close',
        visible: :all,
      )
      expect(rendered).to have_css(
        '.modal__content > p.modal__description lg-countdown',
        visible: :all,
      )
      expect(rendered).to have_css('.modal__content > p.usa-sr-only[role="timer"]', visible: :all)
      expect(rendered).not_to have_css('.copy, .stack', visible: :all)

      buttons = Nokogiri::HTML(rendered).css('.modal__content > .modal__actions .usa-button')
      expect(buttons.map { |b| b.text.strip }).to eq(
        [
          t('notices.timeout_warning.partially_signed_in.continue'),
          t('notices.timeout_warning.partially_signed_in.sign_out'),
        ],
      )
      expect(buttons.first['id']).to eq('session-keepalive-btn')
      expect(buttons.last['class'].split).to include('usa-button--secondary')
    end

    it 'labels and describes the dialog with the title and description' do
      doc = Nokogiri::HTML(rendered)
      dialog = doc.css('dialog').first
      expect(dialog['aria-labelledby']).to eq(doc.css('.modal__title').first['id'])
      expect(dialog['aria-describedby']).to eq(doc.css('.modal__description').first['id'])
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
