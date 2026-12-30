# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # Base class for proofing requests. Takes the same input as the legacy ID+ requests and sends
      # the same values, so that results from the two APIs are comparable.
      class Request
        attr_reader :config, :input

        # @param [Config] config
        # @param [Proofing::Socure::IdPlus::Input] input
        def initialize(config:, input:)
          @config = config
          @input = input
        end

        # @return [Proofing::Socure::IdPlus::Response]
        # @raise [Error, Proofing::TimeoutError]
        def send_request
          build_response(
            client.create_evaluation(workflow:, individual:, user_uuid: config.user_uuid, custom:),
          )
        end

        # @return [Hash] fields for data.individual
        def individual
          {
            given_name: input.first_name,
            family_name: input.last_name,
            phone_number: input.phone,
            address: {
              line_1: input.address1,
              line_2: input.address2,
              locality: input.city,
              major_admin_division: input.state,
              postal_code: input.zipcode,
              country: 'US',
            }.compact_blank,
          }.compact_blank
        end

        # @return [Hash] fields for data.custom
        def custom
          {}
        end

        private

        def workflow
          raise NotImplementedError
        end

        def service_name
          raise NotImplementedError
        end

        # @param [Evaluation] evaluation
        def build_response(evaluation)
          raise NotImplementedError
        end

        def client
          Client.new(service_name:)
        end
      end
    end
  end
end
