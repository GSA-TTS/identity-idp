# frozen_string_literal: true

module DigitalId
  # Reads what the relying party holds for each wallet from configuration.
  # Everything is empty by default, and a format is offered only when all it
  # needs is present.
  module Config
    FORMATS = {
      'apple_identity_document' => :apple_identity_document,
      'org_iso_mdoc' => :org_iso_mdoc,
      'openid4vp_dc_api' => :openid4vp_dc_api,
    }.freeze
    PASSPORT_DERIVED = %w[org.iso.23220.photoid.1 com.google.wallet.idcard.1].freeze
    # The ISO 18013-5 document type of a mobile driver's license, which a state issues
    STATE_MDL_DOC_TYPE = 'org.iso.18013.5.1.mDL'

    module_function

    def store
      IdentityConfig.store
    end

    # Whether a verified wallet ID may stand in for the selfie: a state's mobile
    # driver's license, or an ID a wallet platform made whose issuer Login.gov has
    # named in digital_id_platform_id_issuers.
    #
    # @param [Hash] digital_id What was stored about the presentation
    def evidence_issuer_accepted?(digital_id)
      digital_id = digital_id.to_h.with_indifferent_access
      return true if digital_id[:doc_type] == STATE_MDL_DOC_TYPE
      issuer = digital_id[:issuer].to_s
      issuer.present? && Array(store.digital_id_platform_id_issuers).include?(issuer)
    end

    # @return [Hash{String => Array<String>}] PEM issuer certificates by document type
    def trusted_issuers
      store.digital_id_trusted_issuers.to_h
    end

    # @param [String, nil] format A format whose wallets name elements their own
    #   way, from digital_id_requested_documents_by_format. Google Wallet's ISO
    #   photo ID uses family_name where Apple's uses family_name_unicode, and
    #   an OpenID4VP wallet may not match a credential that lacks a claim asked
    #   for, so each format can ask for its own names.
    # @return [Hash] Document type => namespace => element names to ask for,
    #   limited to the document types that have a trusted issuer
    def requested_documents(format = nil)
      documents = store.digital_id_requested_documents_by_format.to_h[format.to_s].presence ||
                  store.digital_id_requested_documents.to_h
      documents.select do |doc_type, _elements|
        trusted_issuers[doc_type].present?
      end
    end

    # @return [Hash] What the match rule calls each element => "namespace/element",
    #   or a list of them, the first one present being used
    def element_names(doc_type)
      store.digital_id_elements.to_h[doc_type.to_s].to_h
    end

    def apple_private_key
      private_key(store.digital_id_apple_private_key)
    end

    def apple_merchant_id
      store.digital_id_apple_merchant_id.to_s
    end

    def apple_team_id
      store.digital_id_apple_team_id.to_s
    end

    def openid4vp_signer
      signer(store.digital_id_openid4vp_certificate, store.digital_id_openid4vp_private_key)
    end

    def iso_mdoc_signer
      signer(store.digital_id_iso_mdoc_certificate, store.digital_id_iso_mdoc_private_key)
    end

    def google_metadata
      store.digital_id_google_rp_metadata.presence
    end

    # @return [Array<String>] The formats a native app can use
    def app_formats
      return [] if requested_documents.empty?
      formats = []
      apple = apple_private_key && apple_merchant_id.present? && apple_team_id.present?
      formats << 'apple_identity_document' if apple
      formats << 'openid4vp_dc_api' if openid4vp_signer
      formats
    end

    # Whether the page that offers a wallet ID has anything to offer: a
    # request the browser can pass to a wallet, or the native app.
    def offered?
      return false if !IdentityConfig.store.digital_id_enabled
      web_formats.any? || (FeatureManagement.digital_id_in_app_enabled? && app_formats.any?)
    end

    # Whether the native app can present an ID from Apple Wallet to this server
    def app_offers_apple_wallet?
      FeatureManagement.digital_id_in_app_enabled? &&
        app_formats.include?('apple_identity_document')
    end

    # Whether the native app can ask an Android phone's wallets, through
    # Credential Manager, for an ID this server can check
    def app_offers_android_wallet?
      FeatureManagement.digital_id_in_app_enabled? &&
        app_formats.include?('openid4vp_dc_api')
    end

    # @return [Array<String>] The formats a web page can ask a browser for
    def web_formats
      return [] if requested_documents.empty?
      formats = []
      formats << 'org_iso_mdoc' if iso_mdoc_signer
      formats << 'openid4vp_dc_api' if openid4vp_signer
      formats
    end

    def signer(certificate, key)
      key = private_key(key)
      return if certificate.blank? || key.nil?
      [OpenSSL::X509::Certificate.new(certificate), key]
    rescue OpenSSL::OpenSSLError
      nil
    end

    def private_key(pem)
      OpenSSL::PKey.read(pem) if pem.present?
    rescue OpenSSL::OpenSSLError
      nil
    end
  end
end
