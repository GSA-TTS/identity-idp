# frozen_string_literal: true

require 'identity_validations'

class StsResource < ApplicationRecord
  MIN_IAL_VALUES = [
    Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
    Saml::Idp::Constants::IAL_VERIFIED_ACR,
    Saml::Idp::Constants::IAL_VERIFIED_FACIAL_MATCH_REQUIRED_ACR,
  ].freeze

  REQUIRED_CONSENT_TEXT_LOCALES = %w[en es fr zh].freeze
  REQUIRED_CONSENT_TEXT_FIELDS = %w[
    about
    permissions_description
    service_permission
    shared_info_description
  ].freeze

  belongs_to :service_provider,
             foreign_key: :issuer,
             primary_key: :issuer,
             inverse_of: :sts_resources

  validates :service_provider, presence: true

  validates :consent_image_uri, presence: true
  validates :consent_text, presence: true
  validates :initiate_login_uri, presence: true
  validates :learn_link, presence: true
  validates :uri, presence: true, uniqueness: true
  validates :min_ial, inclusion: { in: MIN_IAL_VALUES }, allow_nil: true

  validates_with IdentityValidations::UriValidator, attribute: :learn_link
  validates_with IdentityValidations::UriValidator, attribute: :initiate_login_uri

  validate :consent_text_has_translations
  validate :min_ial_is_allowed_by_sp

  def min_ial_is_allowed_by_sp
    return unless errors.blank?
    return if min_ial.blank?
    return if service_provider.identity_proofing_allowed?

    if min_ial != Saml::Idp::Constants::IAL_AUTH_ONLY_ACR
      errors.add(:min_ial, :invalid)
    end
  end

  def consent_text_has_translations
    return if consent_text.blank?

    missing_by_locale = REQUIRED_CONSENT_TEXT_LOCALES.index_with do |locale|
      fields = consent_text[locale] || {}
      REQUIRED_CONSENT_TEXT_FIELDS.reject { |field| fields[field].present? }
    end.select { |_locale, fields| fields.present? }

    return if missing_by_locale.blank?

    missing_by_locale.each do |locale, fields|
      errors.add(
        :consent_text, "#{locale} is missing: #{fields.join(', ')}",
        type: :missing_translation
      )
    end
  end

  def consent_text_for_locale(locale: I18n.locale)
    consent_text[locale.to_s]
  end
end
