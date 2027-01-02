# frozen_string_literal: true

class CompletionsPresenter
  include ActionView::Helpers::TranslationHelper
  include ActionView::Helpers::TagHelper

  attr_reader :current_user, :current_sp, :decrypted_pii, :requested_attributes,
              :completion_context, :selected_email_id, :request_has_stepped_down

  SORTED_IDV_ATTRIBUTE_MAPPING = [
    [[:email], :email],
    [[:all_emails], :all_emails],
    [%i[given_name family_name], :full_name],
    [[:address], :address],
    [[:phone], :phone],
    [[:birthdate], :birthdate],
    [[:social_security_number], :social_security_number],
    [[:document_images], :document_images],
    [[:document_metadata], :document_metadata],
    [[:x509_subject], :x509_subject],
    [[:x509_issuer], :x509_issuer],
    [[:verified_at], :verified_at],
  ].freeze

  SORTED_AUTH_ONLY_ATTRIBUTE_MAPPING = [
    [[:email], :email],
    [[:all_emails], :all_emails],
    [[:x509_subject], :x509_subject],
    [[:x509_issuer], :x509_issuer],
    [[:verified_at], :verified_at],
  ].freeze

  def initialize(
    current_user:,
    current_sp:,
    decrypted_pii:,
    requested_attributes:,
    idv_requested:,
    completion_context:,
    selected_email_id:,
    request_has_stepped_down:
  )
    @current_user = current_user
    @current_sp = current_sp
    @decrypted_pii = decrypted_pii
    @requested_attributes = requested_attributes
    @idv_requested = idv_requested
    @completion_context = completion_context
    @selected_email_id = selected_email_id
    @request_has_stepped_down = request_has_stepped_down
  end

  def idv_requested?
    @idv_requested
  end

  def sp_name
    @sp_name ||= current_sp.friendly_name || current_sp.agency&.name
  end

  def heading
    if idv_requested?
      if request_has_stepped_down
        I18n.t('titles.sign_up.completion_stepped_down', sp: sp_name)
      elsif consent_has_expired?
        I18n.t('titles.sign_up.completion_consent_expired_idv')
      elsif reverified_after_consent?
        I18n.t(
          'titles.sign_up.completion_reverified_consent',
          sp: sp_name,
        )
      else
        I18n.t('titles.sign_up.completion_idv', sp: sp_name)
      end
    elsif first_time_signing_in?
      I18n.t('titles.sign_up.completion_first_sign_in', sp: sp_name)
    elsif consent_has_expired?
      I18n.t('titles.sign_up.completion_consent_expired_auth_only')
    elsif completion_context == :new_attributes
      I18n.t('titles.sign_up.completion_new_attributes', sp: sp_name)
    elsif reverified_after_consent?
      I18n.t('titles.sign_up.completion_first_sign_in', sp: sp_name)
    else
      I18n.t('titles.sign_up.completion_new_sp')
    end
  end

  def intro
    if request_has_stepped_down
      safe_join(
        [
          t(
            'help_text.requested_attributes.stepped_down_html',
            app_name: APP_NAME,
            sp_html: content_tag(:strong, sp_name),
          ),
          t(
            'help_text.requested_attributes.intro_html',
            sp_html: content_tag(:strong, sp_name),
          ),
        ].map { |text| content_tag(:p, text) },
      )
    elsif consent_has_expired?
      safe_join(
        [
          t(
            'help_text.requested_attributes.consent_reminder_html',
            sp_html: content_tag(:strong, sp_name),
          ),
          t('help_text.requested_attributes.intro_html', sp_html: content_tag(:strong, sp_name)),
        ],
        ' ',
      )
    elsif idv_requested? && reverified_after_consent?
      t(
        'help_text.requested_attributes.ial2_reverified_consent_info_html',
        sp_html: content_tag(:strong, sp_name),
      )
    else
      t('help_text.requested_attributes.intro_html', sp_html: content_tag(:strong, sp_name))
    end
  end

  # Product Flows (124:20147) title the IdV hand-off "Identity verified", which is not true
  # when the request stepped down to sign-in after verification failed.
  def nds_heading
    return heading if !idv_requested? || request_has_stepped_down

    I18n.t('nds.completions.heading_idv')
  end

  # Product Flows (124:20147, 499:5833) use one intro for IdV and sign-in sharing; an expired
  # sign-in consent keeps its reminder.
  def nds_intro
    return intro if request_has_stepped_down || (!idv_requested? && consent_has_expired?)

    t('nds.completions.intro_html', sp_html: sp_name)
  end

  def icon_color
    request_has_stepped_down ? :base : :success
  end

  def pii
    displayable_attribute_keys.index_with do |attribute_name|
      displayable_pii[attribute_name]
    end
  end

  def document_images_sharing?
    current_sp.document_images_sharing_allowed? &&
      requested_attributes.map(&:to_s).include?('document_images')
  end

  def document_images_sharing_disclosure
    t('help_text.requested_attributes.document_images_html', sp_html: content_tag(:strong, sp_name))
  end

  private

  # An ITIN is not released as a Social Security number, so it is not listed as shared.
  # A stepped-down ITIN is never stored, which leaves the stepdown SSN blank.
  def itin_withheld?
    return decrypted_pii.to_h[:ssn].blank? if request_has_stepped_down

    current_user.active_profile&.itin? == true
  end

  def first_time_signing_in?
    current_user.identities.where.not(last_consented_at: nil).empty?
  end

  def displayable_pii
    @displayable_pii ||= DisplayablePiiFormatter.new(
      current_user: current_user,
      pii: decrypted_pii,
      selected_email_id: @selected_email_id,
      **displayable_document_info,
    ).format
  end

  def displayable_document_info
    return {} unless document_images_sharing?

    {
      document_images: t('sign_up.completed.document_images.description'),
      document_metadata: t('sign_up.completed.document_metadata.description'),
    }
  end

  def consent_has_expired?
    completion_context == :consent_expired
  end

  def reverified_after_consent?
    completion_context == :reverified_after_consent
  end

  def displayable_attribute_keys
    sorted_attribute_mapping = if idv_requested?
                                 SORTED_IDV_ATTRIBUTE_MAPPING
                               else
                                 SORTED_AUTH_ONLY_ATTRIBUTE_MAPPING
                               end

    sorted_attributes = sorted_attribute_mapping.map do |raw_attribute, display_attribute|
      display_attribute if (requested_attributes & raw_attribute).present?
    end
    # If the SP requests all emails, there is no reason to show them the sign
    # in email address in the consent screen
    sorted_attributes.delete(:email) if sorted_attributes.include?(:all_emails)
    sorted_attributes.delete(:social_security_number) if itin_withheld?
    sorted_attributes.compact
  end
end
