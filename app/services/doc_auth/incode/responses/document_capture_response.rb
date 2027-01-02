# frozen_string_literal: true

module DocAuth
  module Incode
    module Responses
      # Wraps the Incode OMNI ocr-data + score payloads into a DocAuth::Response,
      # mapping the OCR fields into a Pii::StateId. Mirrors
      # DocAuth::Socure::Responses::DocvResultResponse.
      class DocumentCaptureResponse < DocAuth::Response
        attr_reader :ocr_data, :score

        # @param ocr_data [Hash] parsed body of GET /omni/get/ocr-data
        # @param score [Hash] parsed body of GET /omni/get/score
        def initialize(ocr_data:, score:)
          @ocr_data = (ocr_data || {}).with_indifferent_access
          @score = (score || {}).with_indifferent_access
          @pii_from_doc = read_pii

          super(
            success: doc_auth_success?,
            errors: error_messages,
            pii_from_doc: @pii_from_doc,
            extra: extra_attributes,
          )
        rescue StandardError => e
          NewRelic::Agent.notice_error(e)
          super(
            success: false,
            errors: { network: true },
            exception: e,
            extra: { backtrace: e.backtrace },
          )
        end

        # Incode returns an overall id validation status of OK / WARN / FAIL / ...
        # Only OK counts as a passing document.
        def doc_auth_success?
          id_validation_status == 'OK'
        end

        def extra_attributes
          {
            vendor: 'Incode',
            document_type_received:,
            id_validation_status:,
            id_validation_value: score.dig(:idValidation, :overall, :value),
          }
        end

        private

        def error_messages
          return {} if doc_auth_success?

          { id_validation: { status: id_validation_status } }
        end

        def id_validation_status
          score.dig(:idValidation, :overall, :status) || score.dig(:overall, :status)
        end

        def read_pii
          Pii::StateId.new(
            first_name: ocr_data.dig(:name, :firstName),
            middle_name: ocr_data.dig(:name, :middleName),
            last_name: ocr_data.dig(:name, :paternalLastName) ||
              ocr_data.dig(:name, :familyName),
            name_suffix: nil,
            address1: ocr_data.dig(:addressFields, :street),
            address2: nil,
            city: ocr_data.dig(:addressFields, :city),
            state: ocr_data.dig(:addressFields, :state),
            zipcode: ocr_data.dig(:addressFields, :postalCode),
            dob: parse_epoch_ms(ocr_data[:birthDate]),
            sex: parse_sex(ocr_data[:gender]),
            height: nil,
            weight: nil,
            eye_color: nil,
            state_id_number: ocr_data[:documentNumber],
            state_id_issued: parse_date(ocr_data[:issuedAt]),
            state_id_expiration: parse_date(ocr_data[:expireAt]),
            document_type_received:,
            state_id_jurisdiction: ocr_data[:issuingState],
            issuing_country_code: nil,
          )
        end

        def document_type_received
          case ocr_data[:typeOfId].to_s
          when 'DriversLicense'
            Idp::Constants::DocumentTypes::DRIVERS_LICENSE
          else
            Idp::Constants::DocumentTypes::STATE_ID_CARD
          end
        end

        def parse_sex(gender)
          case gender.to_s.upcase
          when 'M' then 'male'
          when 'F' then 'female'
          end
        end

        # Incode birthDate is epoch milliseconds representing a UTC calendar date;
        # interpret in UTC so the parsed date does not shift with the app time zone.
        def parse_epoch_ms(value)
          return if value.blank?

          Time.zone.at(value.to_i / 1000).utc.to_date
        rescue ArgumentError, TypeError
          nil
        end

        def parse_date(value)
          return if value.blank?

          Date.parse(value.to_s)
        rescue ArgumentError, TypeError
          nil
        end
      end
    end
  end
end
