require 'rails_helper'

RSpec.describe NDS::AuthEntryComponent, type: :component do
  before do
    allow_any_instance_of(FlashComponent).to receive(:nds_layout?).and_return(true)
  end

  it 'renders the auth-entry scaffold with marketing aside and card content, without blurs' do
    rendered = render_inline(NDS::AuthEntryComponent.new) { 'CARD BODY' }

    expect(rendered).to have_css('.auth-entry')
    expect(rendered).not_to have_css('.auth-entry__blurs')
    expect(rendered).to have_css(
      '.auth-entry__marketing .auth-entry__whats-new .auth-entry__whats-new-intro',
    )
    expect(rendered).to have_css(
      '.auth-entry__marketing div.auth-entry__whats-new > ' \
      'a.usa-button.usa-button--tertiary.usa-button--sm.usa-button--flexible-width',
      text: t('auth_entry.whats_new_link'),
    )
    expect(rendered).to have_css('.auth-entry__whats-new .usa-button svg.usa-icon')
    expect(rendered).to have_css('.auth-entry__logo .auth-entry__logo-image')
    expect(rendered).to have_css(
      '.auth-entry__copy .auth-entry__headline',
      text: t('auth_entry.headline'),
    )
    expect(rendered).to have_css('.auth-entry__copy .auth-entry__body', text: t('auth_entry.body'))
    expect(rendered).to have_css('.auth-entry__card', text: 'CARD BODY')
  end

  it 'renders no alert column by default' do
    rendered = render_inline(NDS::AuthEntryComponent.new) { 'x' }

    expect(rendered).to have_css('.auth-entry > .auth-entry__card')
    expect(rendered).not_to have_css('.auth-entry__card-column')
  end

  it 'puts the alert slot above the card, in the card column' do
    rendered = render_inline(NDS::AuthEntryComponent.new) do |entry|
      entry.with_alert { 'ALERT' }
      'CARD BODY'
    end

    expect(rendered).to have_css('.auth-entry > .auth-entry__card-column', text: 'ALERT')
    expect(rendered).to have_css(
      '.auth-entry__card-column > .auth-entry__card:last-child',
      text: 'CARD BODY',
    )
  end

  it 'renders page flashes above the card instead of inside it' do
    vc_test_controller.flash[:error] = 'FLASH MESSAGE'
    view_context = vc_test_controller.view_context
    rendered = Capybara.string(
      view_context.render(NDS::AuthEntryComponent.new) do
        view_context.render(NDS::FormPageComponent.new(title: 'Title'))
      end,
    )

    expect(rendered).to have_css(
      '.auth-entry > .auth-entry__card-column > .usa-alert.usa-alert--error',
      text: 'FLASH MESSAGE',
    )
    expect(rendered).not_to have_css('.auth-entry__card .usa-alert')
  end

  it 'renders success flash titles through the shared flash alert' do
    allow_any_instance_of(AlertComponent).to receive(:nds_bucket?).and_return(true)
    vc_test_controller.flash[:success] = 'FLASH BODY'
    vc_test_controller.flash[:success_title] = 'FLASH TITLE'
    view_context = vc_test_controller.view_context
    rendered = Capybara.string(
      view_context.render(NDS::AuthEntryComponent.new) do
        view_context.render(NDS::FormPageComponent.new(title: 'Title'))
      end,
    )

    expect(rendered).to have_css(
      '.auth-entry__card-column > .usa-alert--success .usa-alert__heading',
      text: 'FLASH TITLE',
    )
    expect(rendered).to have_css('.usa-alert--success', text: 'FLASH BODY')
  end

  it 'renders the DS centered single-action card on request' do
    rendered = render_inline(NDS::AuthEntryComponent.new(centered_card: true)) { 'x' }

    expect(rendered).to have_css('.auth-entry > .auth-entry__card.auth-entry__card--centered')
  end

  it 'renders the top-aligned marketing column' do
    rendered = render_inline(NDS::AuthEntryComponent.new) { 'x' }

    expect(rendered).to have_css('.auth-entry[class="auth-entry"]')
    expect(rendered).to have_css(
      '.auth-entry__marketing > .auth-entry__whats-new + .auth-entry__logo + .auth-entry__copy',
    )
  end

  it 'flags the page as auth entry so the layout leaves the agency out of the header' do
    view_context = vc_test_controller.view_context
    view_context.render(NDS::AuthEntryComponent.new.with_content('x'))
    expect(view_context.content_for?(:nds_auth_entry)).to eq(true)
  end

  it 'emits no prefixed ads- classes' do
    rendered = render_inline(NDS::AuthEntryComponent.new) { 'x' }
    expect(rendered.to_html).not_to include('ads-')
  end
end
