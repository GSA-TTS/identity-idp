require 'rails_helper'

RSpec.describe 'shared/_footer_lite.html.erb' do
  it 'contains link to help page' do
    render

    expect(rendered).to have_link(t('links.help'), href: help_center_redirect_url)
    expect(rendered).to have_selector("a[href='#{help_center_redirect_url}'][target='_blank']")
  end

  it 'contains link to contact page' do
    render

    expect(rendered).to have_link(t('links.contact'), href: contact_redirect_url)
    expect(rendered).to have_selector("a[href='#{contact_redirect_url}'][target='_blank']")
  end

  it 'contains link to privacy page' do
    render

    expect(rendered).to have_link(
      t('links.privacy_policy'),
      href: MarketingSite.security_and_privacy_practices_url,
    )
    expect(rendered).to have_selector(
      "a[href='#{MarketingSite.security_and_privacy_practices_url}'][target='_blank']",
    )
  end

  it 'contains GSA seal and text linking to gsa.gov' do
    render

    expect(rendered).to have_link(t('shared.footer_lite.gsa'), href: 'https://www.gsa.gov')
    expect(rendered).to have_css('a[href="https://www.gsa.gov"] img[src*="agency-seals/gsa"]')
  end

  it 'contains trademark notice' do
    render

    expect(rendered).to have_content(t('shared.footer_lite.trademark', app_name: APP_NAME))
  end
end
