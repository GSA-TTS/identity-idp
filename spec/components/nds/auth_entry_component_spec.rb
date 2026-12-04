require 'rails_helper'

RSpec.describe NDS::AuthEntryComponent, type: :component do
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
    expect(rendered).not_to have_css('.width-mobile-lg')
  end

  it 'puts the alert slot above the card, in the card column' do
    rendered = render_inline(NDS::AuthEntryComponent.new) do |entry|
      entry.with_alert { 'ALERT' }
      'CARD BODY'
    end

    expect(rendered).to have_css(
      '.auth-entry > div.maxw-full > div.display-flex.margin-bottom-2 > div.flex-1.width-0',
      text: 'ALERT',
    )
    expect(rendered).to have_css(
      '.auth-entry > div.maxw-full > .auth-entry__card > div.width-mobile-lg.maxw-full',
      text: 'CARD BODY',
    )
  end

  it 'top-aligns the marketing column by default' do
    rendered = render_inline(NDS::AuthEntryComponent.new) { 'x' }

    expect(rendered).to have_css('.auth-entry__marketing')
    expect(rendered).not_to have_css('.auth-entry__marketing.flex-align-self-center')
  end

  it 'vertically centers the marketing column when marketing_centered is set' do
    rendered = render_inline(NDS::AuthEntryComponent.new(marketing_centered: true)) { 'x' }

    expect(rendered).to have_css('.auth-entry__marketing.flex-align-self-center')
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
