# frozen_string_literal: true

# SAML metadata at an address without a year, for partners whose software reads it again by itself.
class SamlMetadataController < ApplicationController
  prepend_before_action :skip_session_load
  prepend_before_action :skip_session_expiration

  def show
    render xml: SamlEndpoint.current_metadata.signed, content_type: 'text/xml'
  end
end
