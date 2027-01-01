# frozen_string_literal: true

class StsConsentPresenter
  include ActionView::Helpers::TranslationHelper
  attr_reader :image_uri, :learn_link, :name

  def initialize(resource:, sp:)
    @image_uri = resource.consent_image_uri
    @learn_link = resource.learn_link
    @name = sp.friendly_name
    @consent_text = resource.consent_text_for_locale(locale: I18n.locale).with_indifferent_access
  end

  def about
    @consent_text[:about]
  end

  def permissions_description
    @consent_text[:permissions_description]
  end

  def service_permission
    @consent_text[:service_permission]
  end

  def shared_info_description
    @consent_text[:shared_info_description]
  end
end
