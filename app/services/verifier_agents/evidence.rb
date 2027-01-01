# frozen_string_literal: true

module VerifierAgents
  # Checks the document the agent's phone read from the person in front of
  # them, and returns what the proofing agent pipeline needs from it.
  #
  # - A passport chip: passive authentication against the trusted country
  #   signing certificates, and the same copy checks as a chip read in the app
  #   (PassportChip::Verifier, PassportChip::CopyChecks), with the portrait
  #   required because the agent compares it with the person.
  # - A mobile driver's license presented to the agent's phone in person
  #   (ISO 18013-5 proximity): issuer and device signatures
  #   (DigitalId::MdocVerifier), behind its own flag until the binding of the
  #   session transcript to the server's nonce is settled.
  # - A document typed in by hand, outside production only, to try the flow.
  #
  # Nothing here is logged. The result's pii is kept in encrypted Redis only.
  class Evidence
    PORTRAIT_DATA_GROUP = 2
    MRZ_DATA_GROUP = 1

    Result = Struct.new(:success, :error, :kind, :document, :pii, keyword_init: true) do
      alias_method :success?, :success
    end

    # @param [ActionController::Parameters] params The evidence request body
    # @param [String] nonce The nonce the server issued for this verification
    def initialize(params:, nonce:, now: Time.zone.now)
      @params = params
      @nonce = nonce
      @now = now
    end

    def call
      if params[:passport_chip].present?
        passport_chip
      elsif params[:mdl_proximity].present?
        mdl_proximity
      elsif params[:mock_document].present?
        mock_document
      else
        failure(:malformed)
      end
    end

    private

    attr_reader :params, :nonce, :now

    def failure(error, kind: nil)
      Result.new(success: false, error:, kind:)
    end

    def passport_chip
      chip = params[:passport_chip]
      groups = data_groups(chip[:data_groups])
      return failure(:portrait_missing, kind: :passport_chip) if groups[PORTRAIT_DATA_GROUP].blank?

      result = PassportChip::Verifier.new(
        sod: Base64.decode64(chip[:sod].to_s),
        data_groups: groups, now:
      ).call
      return failure(result.error, kind: :passport_chip) if !result.success?

      copy_checks = PassportChip::CopyChecks.new(
        offered: result.copy_checks,
        reported: chip.dig(:device, :clone_checks),
        accept_none: IdentityConfig.store.passport_chip_without_copy_check_accepted,
      )
      error = copy_checks.failure do
        PassportChip::ActiveAuthentication.new(
          data_groups: groups,
          nonce: nonce.to_s,
          signature: Base64.decode64(chip.dig(:active_authentication, :signature).to_s),
        ).valid?
      end
      return failure(error, kind: :passport_chip) if error

      mrz = result.mrz
      Result.new(
        success: true,
        kind: :passport_chip,
        document: {
          type: Idp::Constants::DocumentTypes::PASSPORT,
          issuer: mrz.issuing_country_code,
          expires_on: mrz.expiration_date,
        },
        pii: {
          id_type: Idp::Constants::DocumentTypes::PASSPORT,
          first_name: mrz.first_name,
          last_name: mrz.last_name,
          dob: mrz.birth_date.iso8601,
          passport: {
            mrz: mrz.text,
            issuing_country_code: mrz.issuing_country_code,
            expiration_date: mrz.expiration_date.iso8601,
          },
        },
      )
    rescue ArgumentError, PassportChip::Error
      failure(:malformed, kind: :passport_chip)
    end

    def data_groups(raw)
      hash = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
      hash.to_h do |number, contents|
        [number.to_s.match?(/\A\d{1,2}\z/) ? number.to_i : 0, Base64.decode64(contents.to_s)]
      end
    end

    def mdl_proximity
      if !IdentityConfig.store.verifier_agents_mdl_proximity_enabled
        return failure(
          :evidence_unavailable,
          kind: :mdl_proximity,
        )
      end

      mdl = params[:mdl_proximity]
      transcript = CBOR.decode(Base64.decode64(mdl[:session_transcript].to_s))
      result = DigitalId::MdocVerifier.new(
        device_response: Base64.decode64(mdl[:device_response].to_s),
        session_transcripts: [transcript],
        trusted_issuers: DigitalId::Config.trusted_issuers,
        now:,
      ).call
      return failure(:"mdl_#{result.error}", kind: :mdl_proximity) if !result.success?

      data = DigitalId::ProofingData.new(result, today: now.to_date)
      return failure(:"mdl_#{data.error}", kind: :mdl_proximity) if data.error
      return failure(:unsupported_document, kind: :mdl_proximity) if data.passport_derived?

      state_id = data.pii
      Result.new(
        success: true,
        kind: :mdl_proximity,
        document: {
          type: Idp::Constants::DocumentTypes::DRIVERS_LICENSE,
          issuer: state_id.state_id_jurisdiction,
          expires_on: parse_date(state_id.state_id_expiration),
        },
        pii: {
          id_type: Idp::Constants::DocumentTypes::DRIVERS_LICENSE,
          first_name: state_id.first_name,
          last_name: state_id.last_name,
          dob: state_id.dob,
          state_id: {
            document_number: state_id.state_id_number,
            jurisdiction: state_id.state_id_jurisdiction,
            expiration_date: state_id.state_id_expiration,
            issue_date: state_id.state_id_issued,
            address1: state_id.address1,
            address2: state_id.address2,
            city: state_id.city,
            state: state_id.state,
            zip_code: state_id.zipcode,
          }.compact,
        },
      )
    rescue CBOR::MalformedFormatError, EOFError, TypeError, NoMethodError, ArgumentError
      failure(:malformed, kind: :mdl_proximity)
    end

    def mock_document
      if !FeatureManagement.verifier_agents_mock_evidence_enabled?
        return failure(
          :evidence_unavailable,
          kind: :mock_document,
        )
      end

      doc = params[:mock_document]
      doc = (doc.respond_to?(:to_unsafe_h) ? doc.to_unsafe_h : doc.to_h).with_indifferent_access
      passport = doc[:type].to_s == Idp::Constants::DocumentTypes::PASSPORT
      expires_on = parse_date(doc[:expiration_date])
      if doc[:first_name].blank? || doc[:last_name].blank? || parse_date(doc[:dob]).nil?
        return failure(
          :malformed,
          kind: :mock_document,
        )
      end
      if expires_on.nil? || expires_on < now.to_date
        return failure(
          :expired_document,
          kind: :mock_document,
        )
      end

      pii = {
        id_type: passport ? Idp::Constants::DocumentTypes::PASSPORT : Idp::Constants::DocumentTypes::DRIVERS_LICENSE,
        first_name: doc[:first_name].to_s,
        last_name: doc[:last_name].to_s,
        dob: doc[:dob].to_s,
      }
      if passport
        pii[:passport] = {
          mrz: doc[:mrz].to_s,
          issuing_country_code: doc[:issuing_country_code].presence || 'USA',
          expiration_date: expires_on.iso8601,
        }
      else
        pii[:state_id] = doc.slice(:document_number, :address1, :address2, :city, :state, :zip_code)
          .merge(jurisdiction: doc[:state], expiration_date: expires_on.iso8601).compact
      end
      Result.new(
        success: true,
        kind: :mock_document,
        document: {
          type: pii[:id_type],
          issuer: passport ? pii.dig(:passport, :issuing_country_code) : doc[:state],
          expires_on:,
        },
        pii:,
      )
    end

    def parse_date(value)
      Date.iso8601(value.to_s[0, 10])
    rescue Date::Error
      nil
    end
  end
end
