require 'rails_helper'

RSpec.describe NDS::CodeActionsComponent, type: :component do
  it 'renders copy, download and print actions in the code actions row' do
    rendered = render_inline(
      described_class.new(
        copy_text: 'AAAA BBBB',
        copied_message: 'Codes copied',
        download_text: "AAAA\nBBBB",
        download_file_name: 'codes.txt',
        download_event_name: 'Download codes',
      ),
    )

    list = '.code-actions > .code-actions__list'
    clipboard = "#{list} > lg-clipboard-button[data-nds-copy][clipboard-text='AAAA BBBB']"
    expect(rendered).to have_css(
      "#{clipboard} .usa-button .clipboard-label > span",
      text: t('components.clipboard_button.label'),
    )
    expect(rendered).to have_css(
      "#{clipboard} .clipboard-label > [data-copy-confirmation][hidden]",
      text: t('nds.clipboard_button.copied'),
      visible: :all,
    )
    expect(rendered).to have_css("#{clipboard} > template[data-copy-toast]", visible: :all)
    expect(rendered.to_html).to include('Codes copied')
    expect(rendered).to have_css(
      "#{list} > lg-click-observer[event-name='Download codes'] " \
      "a.usa-button[download='codes.txt'][href$='AAAA%0ABBBB']",
    )
    expect(rendered).to have_css("#{list} > lg-print-button .usa-button")
    expect(rendered).to have_css("#{list} .usa-button .usa-icon", count: 3, visible: :all)
  end

  it 'downloads the copy text when no download text is given' do
    rendered = render_inline(
      described_class.new(
        copy_text: 'KEY',
        copied_message: 'Key copied',
        download_file_name: 'key.txt',
        download_event_name: 'Download key',
      ),
    )

    expect(rendered).to have_css("a[download='key.txt'][href$='KEY']")
  end
end
