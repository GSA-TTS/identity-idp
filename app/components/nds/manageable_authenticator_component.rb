# frozen_string_literal: true

module NDS
  # NDS variant of ManageableAuthenticatorComponent, for the dashboard Security tab (NDS
  # layout only). It drives the same <lg-manageable-authenticator> element and APIs, laid
  # out as an .auth-methods__row (nds/pages/_authentication-methods.scss; the element itself, a
  # direct child of .auth-methods__rows):
  # the method's nickname and details with a Manage button. Manage swaps the row for the
  # nickname field with Delete and Save, as in the Figma Security tab (no Cancel; Escape
  # closes the editor).
  #
  # The element opts into `inline-rename`: Manage opens the rename form directly, a saved
  # rename returns to the row, and the element toggles each part's `hidden` attribute.
  #
  # A standalone component (no legacy ManageableAuthenticatorComponent inheritance): it
  # loads only the element's script, never the legacy sidecar stylesheet that styles and
  # toggles the legacy markup.
  class ManageableAuthenticatorComponent < BaseComponent
    attr_reader :configuration,
                :user_session,
                :manage_api_url,
                :manage_url,
                :custom_strings,
                :nickname_label,
                :tag_options

    validate :validate_configuration_methods

    delegate :reauthenticate_at, to: :auth_methods_session

    # The <lg-manageable-authenticator> element, shared with the legacy component
    # (webpack keys entries by basename, so a same-named NDS sidecar would collide).
    def self.scripts
      ::ManageableAuthenticatorComponent.scripts
    end

    # @param [String] nickname_label Label for the nickname field.
    # @param [String, nil] details Text after the nickname. Defaults to the created date.
    def initialize(
      configuration:,
      user_session:,
      manage_api_url:,
      manage_url:,
      nickname_label:,
      details: nil,
      custom_strings: {},
      **tag_options
    )
      @configuration = configuration
      @user_session = user_session
      @manage_api_url = manage_api_url
      @manage_url = manage_url
      @nickname_label = nickname_label
      @details = details
      @custom_strings = custom_strings
      @tag_options = tag_options.except(:class)
      @element_class = tag_options[:class]
    end

    def unique_id
      @unique_id ||= [configuration.class.name.downcase, configuration.id].join('-')
    end

    def strings
      default_strings.merge(custom_strings)
    end

    # Reauthentication returns to the Security tab, which reopens this authenticator's editor.
    def reauthentication_url
      account_reauthentication_path(
        manage_authenticator: unique_id,
        return_to: 'two_factor_authentication',
      )
    end

    def details
      @details || t(
        'components.manageable_authenticator.created_on',
        date: l(configuration.created_at, format: :event_date),
      )
    end

    # Field names and ids are scoped to the configuration, so that several authenticators
    # on one page keep their ids unique.
    def field_scope
      "manageable_authenticator_#{unique_id.underscore}"
    end

    # The element is the list's DS row, so that it is a direct child of .auth-methods__rows and
    # gets the row padding and the rule between rows. It stacks its plain-wrapper parts (alert,
    # summary, edit), whose own .auth-methods__row lays out the text and actions.
    def element_classes
      ['auth-methods__row', 'flex-column', *@element_class]
    end

    def manage_label_id
      "manageable-authenticator-manage-accessible-label-#{unique_id}"
    end

    private

    def validate_configuration_methods
      [:name, :id, :created_at].each do |method|
        next if configuration.respond_to?(method)
        errors.add(
          :configuration,
          :missing_method,
          message: "`configuration` must respond to `#{method}`",
        )
      end
    end

    def auth_methods_session
      @auth_methods_session ||= AuthMethodsSession.new(user_session:)
    end

    def default_strings
      {
        renamed: t('components.manageable_authenticator.renamed'),
        delete_confirm: t('components.manageable_authenticator.delete_confirm'),
        deleted: t('components.manageable_authenticator.deleted'),
        request_failed: t('errors.general'),
        manage_accessible_label: t('components.manageable_authenticator.manage_accessible_label'),
      }
    end
  end
end
