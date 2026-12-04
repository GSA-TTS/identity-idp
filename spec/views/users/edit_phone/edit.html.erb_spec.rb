require 'rails_helper'

RSpec.describe 'users/edit_phone/edit.html.erb' do
  include Devise::Test::ControllerHelpers

  let(:user) { create(:user, :with_phone) }
  let(:phone_configuration) { user.phone_configurations.first }

  before do
    allow(view).to receive(:current_user).and_return(user)
    allow(view).to receive(:nds_layout?).and_return(nds)
    assign(:phone_configuration, phone_configuration)
    assign(:edit_phone_form, EditPhoneForm.new(user, phone_configuration))
  end

  context 'in the legacy layout' do
    let(:nds) { false }

    it 'renders the legacy page' do
      render

      expect(rendered).to have_content(t('headings.edit_info.phone'))
      expect(rendered).not_to have_css('.auth--form-page')
    end
  end

  context 'in the NDS layout' do
    let(:nds) { true }

    it 'renders the Product Flows form page with the masked phone in the intro' do
      render

      expect(view.content_for(:nds_account_header)).to eq('true')
      expect(rendered).to have_css('.auth--form-page h1', text: t('nds.manage_phone.heading'))
      expect(rendered).to have_css(
        '.auth__intro-description p strong',
        text: phone_configuration.masked_phone,
      )
    end

    it 'renders the delivery radios and the default phone tile in the form' do
      render

      expect(rendered).to have_css(
        "form#edit-phone-form .radio-group input.radio__input[value='sms'][checked]",
        visible: :all,
      )
      expect(rendered).to have_css(
        'form#edit-phone-form .radio-group input.radio__input[value="voice"]',
        visible: :all,
      )
      expect(rendered).to have_css(
        'form#edit-phone-form .checkbox-group input.checkbox__input--tile[disabled]',
        visible: :all,
      )
      expect(rendered).to have_css(
        '.checkbox__label-description',
        text: t('nds.manage_phone.one_number_instruction'),
      )
    end

    it 'continues with a primary button tied to the form and offers a tertiary cancel' do
      render

      expect(rendered).to have_css(
        '.auth__actions button.usa-button[type=submit][form="edit-phone-form"]',
        text: t('forms.buttons.continue'),
      )
      expect(rendered).to have_css(
        ".auth__actions a.usa-button--tertiary[href='#{account_path}']",
        text: t('links.cancel'),
      )
    end

    context 'with another MFA method' do
      let(:user) { create(:user, :with_phone, :with_authentication_app) }

      it 'offers a destructive tertiary remove button' do
        render

        expect(rendered).to have_css(
          '.auth__actions button.usa-button--tertiary.account__danger-action',
          text: t('nds.manage_phone.remove'),
        )
      end
    end

    context 'with several phones' do
      let(:user) { create(:user, :with_phone) }
      let!(:other_phone) { create(:phone_configuration, user:, phone: '+1 202-555-3434') }

      context 'editing the default phone' do
        it 'renders the checked default tile without a description' do
          render

          expect(rendered).to have_css(
            'input.checkbox__input--tile[checked]:not([disabled])',
            visible: :all,
          )
          expect(rendered).to_not have_css('.checkbox__label-description')
        end
      end

      context 'editing another phone' do
        let(:phone_configuration) { other_phone }

        it 'explains how to make it the default' do
          render

          expect(rendered).to have_css(
            '.checkbox__label-description',
            text: t('two_factor_authentication.otp_make_default_number.instruction'),
          )
        end
      end
    end
  end
end
