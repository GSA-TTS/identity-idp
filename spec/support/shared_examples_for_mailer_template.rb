RSpec.shared_examples 'a barcode email' do
  it 'names the partner in the agency statement' do
    expect(rendered).to have_css(
      '.email-footer__copy',
      text: t('mailer.official_communication', agency: sp_name),
    )
  end

  let(:logo) { nil }
  let(:logo_url) { nil }

  context 'when the partner agency logo is a png' do
    let(:logo) { 'gsa.png' }
    let(:logo_url) { '/assets/sp-logos/gsa.png' }

    it 'displays the partner agency logo' do
      expect(rendered).to have_css(".email-partner img[src='#{logo_url}'][alt='#{sp_name}']")
    end
  end

  context 'when the partner agency logo is a svg' do
    let(:logo) { 'generic.svg' }
    let(:logo_url) { nil }

    it 'displays the partner agency name' do
      expect(rendered).to have_css('.email-partner', text: sp_name)
    end
  end

  context 'when there is no partner agency logo' do
    it 'displays the partner agency name' do
      expect(rendered).to have_css('.email-partner', text: sp_name)
    end
  end
end
