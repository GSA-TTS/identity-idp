require 'rails_helper'

RSpec.describe NDS::FormPageComponent, type: :component do
  it 'renders section.auth.auth--form-page with the responsive DS heading in a centered stack' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'Sign in'))
    expect(rendered).to have_css('section.auth.auth--form-page')
    # Product Flows: 36px desktop / 24px mobile heading (DS status-page__heading) and a 16px
    # heading-to-description gap.
    expect(rendered).to have_css(
      '.auth__header .stack.stack--gap-16.stack--align-center > ' \
      'h1.status-page__heading.margin-0',
      text: 'Sign in',
    )
    expect(rendered).not_to have_css('.auth__intro')
    expect(rendered).not_to have_css('.auth__intro-description')
    expect(rendered).not_to have_css('.auth__header--with-media')
  end

  it 'renders the subtitle as an intro description in DS muted copy' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T', subtitle: 'Sub'))
    expect(rendered).to have_css(
      '.auth__intro-description > .copy.copy--muted.copy--centered', text: 'Sub'
    )
  end

  it 'keeps the DS .auth__intro heading and gap when opted out' do
    rendered = render_inline(
      NDS::FormPageComponent.new(title: 'T', intro_gap: nil, responsive_heading: false),
    )
    expect(rendered).to have_css('.stack.stack--align-center.auth__intro > h1:not([class])')
    expect(rendered).not_to have_css('[class*="stack--gap-"]')
  end

  it 'accepts another intro gap' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T', intro_gap: 8))
    expect(rendered).to have_css('.auth__header .stack.stack--gap-8 > h1')
  end

  it 'renders the media slot and flags the header' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T')) do |c|
      c.with_media { 'MEDIA' }
    end
    expect(rendered).to have_css('.auth__header.auth__header--with-media', text: 'MEDIA')
  end

  it 'renders the body slot inside auth__form-page-body' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T')) do |c|
      c.with_body { 'BODY' }
    end
    expect(rendered).to have_css('.auth__form-page-body', text: 'BODY')
  end

  it 'renders the actions slot inside auth__actions' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T')) do |c|
      c.with_actions { 'ACTIONS' }
    end
    expect(rendered).to have_css('.auth__actions', text: 'ACTIONS')
    expect(rendered).not_to have_css('hr.divider')
  end

  it 'renders a divider before actions when divider: true' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T', divider: true)) do |c|
      c.with_actions { 'ACTIONS' }
    end
    expect(rendered).to have_css('hr.divider + .auth__actions', text: 'ACTIONS')
  end

  it 'renders the alert above the header by default' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T')) do |c|
      c.with_alert { '<div class="my-alert">ALERT</div>'.html_safe }
    end
    expect(rendered).to have_css('.auth > .my-alert:first-child', text: 'ALERT')
  end

  it 'renders the alert below the header when alert_position: :below' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T', alert_position: :below)) do |c|
      c.with_alert { '<div class="my-alert">ALERT</div>'.html_safe }
    end
    expect(rendered).to have_css('.auth__header + .my-alert', text: 'ALERT')
  end

  it 'passes through class_name and html options' do
    rendered = render_inline(NDS::FormPageComponent.new(title: 'T', class_name: 'extra', id: 'foo'))
    expect(rendered).to have_css('section.auth.auth--form-page.extra#foo')
  end

  it 'emits auth-namespaced classes across every slot' do
    component = NDS::FormPageComponent.new(title: 'T', subtitle: 'S', divider: true)
    rendered = render_inline(component) do |c|
      c.with_media { 'M' }
      c.with_body { 'B' }
      c.with_actions { 'A' }
    end
    expect(rendered).to have_css('section.auth.auth--form-page')
    expect(rendered).to have_css('.auth__header--with-media', text: 'M')
    expect(rendered).to have_css('.auth__intro-description', text: 'S')
    expect(rendered).to have_css('.auth__form-page-body', text: 'B')
    expect(rendered).to have_css('hr.divider + .auth__actions', text: 'A')
  end

  describe 'status: (design system status page)' do
    it 'renders the documented status page structure' do
      rendered = render_inline(
        NDS::FormPageComponent.new(title: 'Locked', subtitle: 'Try later', status: :error),
      ) do |c|
        c.with_body { 'Body copy' }
        c.with_actions { 'ACTIONS' }
      end

      expect(rendered).to have_css(
        'section.status-page > span.status-page__media.nds-status-icon.nds-status-icon--error ' \
        '> svg.usa-icon',
      )
      expect(rendered).to have_css(
        '.status-page__media + h1.status-page__heading + hr.status-page__rule.divider + ' \
        'div.status-page__body.copy.copy--muted + div.status-page__actions.actions',
      )
      expect(rendered).to have_css('.status-page__body > p', text: 'Try later')
      expect(rendered).to have_css('.status-page__body', text: 'Body copy')
      expect(rendered).to have_css('.status-page__actions', text: 'ACTIONS')
      expect(rendered).not_to have_css('.auth--form-page, .auth__header')
    end

    it 'maps success to the check-circle glyph' do
      rendered = render_inline(NDS::FormPageComponent.new(title: 'Done', status: :success))
      expect(rendered).to have_css('.nds-status-icon--success svg.usa-icon')
    end

    it 'validates the status' do
      expect do
        render_inline(NDS::FormPageComponent.new(title: 'T', status: :bogus))
      end.to raise_error(ActiveModel::ValidationError)
    end
  end
end
