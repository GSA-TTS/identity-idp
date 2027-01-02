require 'rails_helper'
require 'axe-rspec'

RSpec.feature 'A person manages who can act for them' do
  # An SVG logo fails the accessibility check in the new design until #14309.
  let(:service) { register_representative_service(friendly_name: 'Benefits', logo: 'gsa.png') }
  let(:person) { create(:user, :proofed, with: { phone: '+1 202-555-1212' }) }
  let!(:grant) do
    create(
      :representative_grant,
      issuer: service.issuer,
      code: 'ABCD2345',
      representative_name: 'Dana Cruz',
      scopes: %w[records:read records:file],
    )
  end

  before do
    allow(IdentityConfig.store).to receive(:ui_test_bucket_params_enabled).and_return(true)
    create(:service_provider_identity, user: person, service_provider_record: service)
  end

  # Counted in UTC, as the server does. Specs run in a random time zone, where the clocks can change
  # before then, which near midnight would give another day.
  def until_date(days)
    t('representatives.until', date: I18n.l(Time.zone.now.utc + days.days, format: :event_date))
  end

  %w[nds legacy].each do |layout|
    scenario "approving part of what was asked, and ending it (#{layout})", :js do
      sign_in_live_with_2fa(person)
      visit account_connected_services_path(ui_test_bucket: layout)
      click_on t('representatives.code.button')

      expect_page_to_have_no_accessibility_violations(page)
      fill_in t('representatives.code.label'), with: 'abcd 2345'
      click_on t('forms.buttons.continue')

      expect(page).to have_content(t('representatives.approve.heading', name: 'Dana Cruz'))
      expect_page_to_have_no_accessibility_violations(page)
      uncheck 'File for you'
      choose until_date(90)
      click_on t('representatives.approve.button')

      expect(page).to have_content(t('representatives.added'))
      expect(page).to have_content('Dana Cruz')
      expect(page).to have_content(until_date(90))
      expect(page).to have_content('See your records')
      expect(page).not_to have_content('File for you')
      expect_page_to_have_no_accessibility_violations(page)

      click_on t('representatives.remove.heading', name: 'Dana Cruz')
      click_on t('representatives.remove.button')

      expect(page).to have_content(t('representatives.removed'))
      expect(page).not_to have_content('Dana Cruz')
      expect(grant.reload.active?).to eq(false)
    end
  end

  scenario 'seeing when someone last signed in for them' do
    create(
      :representative_grant,
      :approved,
      person:,
      issuer: service.issuer,
      last_used_at: 3.days.ago,
    )
    sign_in_and_2fa_user(person)
    visit account_connected_services_path

    expect(page).to have_content(
      t('representatives.last_used', date: I18n.l(3.days.ago, format: :event_date)),
    )
  end

  scenario 'entering the password first after signing in without it' do
    sign_in_and_2fa_user(person)
    visit new_account_representative_path

    expect(page).to have_current_path(capture_password_path)
    fill_in t('account.index.password'), with: person.password
    click_submit_default

    expect(page).to have_current_path(new_account_representative_path)
  end
end
