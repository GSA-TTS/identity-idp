RSpec.shared_examples 'a barcode email' do
  it 'names GSA, not the partner, in the agency statement' do
    expect(rendered).to have_css(
      '.email-footer__copy',
      text: t('mailer.official_communication', agency: t('mailer.gsa_name')),
    )
  end

  it 'leaves the partner agency out of the header' do
    expect(rendered).not_to have_css('.email-partner')
    expect(rendered).not_to have_css('.email-header', text: sp_name)
  end
end
