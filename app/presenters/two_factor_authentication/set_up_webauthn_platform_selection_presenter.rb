# frozen_string_literal: true

module TwoFactorAuthentication
  class SetUpWebauthnPlatformSelectionPresenter < SetUpSelectionPresenter
    def type
      :webauthn_platform
    end

    def render_in(view_context, &block)
      view_context.render(
        WebauthnInputComponent.new(
          platform: true,
          passkey_supported_only: true,
        ),
        &block
      )
    end

    def label
      t('two_factor_authentication.two_factor_choice_options.webauthn_platform')
    end

    def info
      if FeatureManagement.passkey_sign_in_enabled?
        return t('two_factor_authentication.two_factor_choice_options.webauthn_platform_only_info')
      end

      t(
        'two_factor_authentication.two_factor_choice_options.webauthn_platform_info',
        app_name: APP_NAME,
      )
    end

    def nds_info
      return super unless FeatureManagement.passkey_sign_in_enabled?
      t('nds.mfa_setup.options.webauthn_platform_only_info')
    end

    def phishing_resistant?
      true
    end

    def single_configuration_only?
      true
    end

    def mfa_configuration_count
      user.webauthn_configurations.available_for_authentication
        .where(platform_authenticator: true).count
    end
  end
end
