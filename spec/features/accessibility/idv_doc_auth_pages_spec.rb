require 'rails_helper'
require 'axe-rspec'

RSpec.feature 'Accessibility on IDV pages', :js do
  describe 'IDV pages' do
    include IdvStepHelper

    scenario 'doc auth steps accessibility' do
      sign_in_and_2fa_user

      visit idv_cancel_path
      expect(page).to have_current_path idv_cancel_path
      expect_page_to_have_no_accessibility_violations(page)

      visit idv_path
      expect_page_to_have_no_accessibility_violations(page)
      complete_all_doc_auth_steps_before_password_step(expect_accessible: true)
      fill_in t('idv.form.password'), with: Features::SessionHelper::VALID_PASSWORD
      click_continue

      expect(page).to have_current_path idv_personal_key_path
      expect_page_to_have_no_accessibility_violations(page)
    end
  end
end
