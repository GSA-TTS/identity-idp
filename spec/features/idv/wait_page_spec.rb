require 'rails_helper'

# Wait pages check in the background with JavaScript instead of reloading every 15 seconds (WCAG
# 2.2.1, failure technique F41). Without JavaScript they still reload with a meta refresh, which
# is now inside <noscript>.
RSpec.feature 'IdV wait page', :js do
  include IdvStepHelper
  include DocAuthHelper
  include ActiveJob::TestHelper

  before do
    allow(IdentityConfig.store).to receive(:ruby_workers_idv_enabled).and_return(true)
    sign_in_and_2fa_user
    complete_doc_auth_steps_before_verify_step
    ActiveJob::Base.queue_adapter = :test
    click_on t('forms.buttons.submit.default')
    expect(page).to have_css('.spinner-button--spinner-active')
    Timeout.timeout(10) { sleep 0.1 until enqueued_jobs.any? }
    # Land on the wait page itself, as a user does when they come back while the check runs.
    visit idv_verify_info_path
    expect(page).to have_content(t('doc_auth.info.interstitial_eta'))
  end

  it 'polls without reloading and continues when the result is ready' do
    expect(page).to have_current_path(idv_verify_info_path)
    expect(page).not_to have_css('head > meta[http-equiv="refresh"]', visible: :all)
    page.execute_script('window.waitPageNotReloaded = true')
    page.execute_script("document.querySelector('h1').setAttribute('tabindex', '-1')")
    page.execute_script("document.querySelector('h1').focus()")

    # One poll passes while the check is still running. The page stays the same document and
    # focus stays where the user left it.
    sleep 16
    expect(page.evaluate_script('window.waitPageNotReloaded')).to eq(true)
    expect(page.evaluate_script('document.activeElement.tagName')).to eq('H1')
    expect(page).to have_content(t('doc_auth.info.interstitial_eta'))

    perform_enqueued_jobs

    expect(page).to have_current_path(idv_phone_path, wait: 16)
  end

  it 'keeps a meta refresh for browsers without JavaScript' do
    expect(page.html).to match(
      %r{<noscript><meta content="15" http-equiv="refresh"\s*/?></noscript>},
    )

    # This browser does run JavaScript, so leave the page first. Otherwise its own poll could reload
    # the page while the visit below is handling the result.
    visit account_path
    perform_enqueued_jobs
    # Without JavaScript, the browser reloads the page, which handles the result.
    visit idv_verify_info_path

    expect(page).to have_current_path(idv_phone_path)
  end
end
