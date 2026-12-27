# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # Calls Socure's RiskOS Evaluation API. Each evaluation runs a workflow that is configured in
      # the RiskOS dashboard.
      class Client
        EVALUATION_PATH = '/api/evaluation'

        # Only reads are retried. Every POST starts a new evaluation.
        RETRY_OPTIONS = {
          max: 2,
          interval: 0.5,
          backoff_factor: 2,
          max_interval: 2,
          methods: %i[get],
          retry_statuses: [429, 502, 503, 504],
          exceptions: [Faraday::ConnectionFailed, Faraday::RetriableResponse],
        }.freeze

        # @param [String] service_name name for this request in request metrics
        def initialize(service_name:)
          @service_name = service_name
        end

        # @param [String] workflow name of the workflow to run
        # @param [Hash] individual fields for data.individual
        # @param [String] user_uuid
        # @return [Evaluation]
        # @raise [Error, Proofing::TimeoutError]
        def create_evaluation(workflow:, individual:, user_uuid:)
          body = {
            id: SecureRandom.uuid,
            timestamp: Time.zone.now.utc.iso8601(3),
            workflow:,
            data: {
              individual:,
              custom: { customer_user_id: user_uuid },
            },
          }.to_json

          parse_evaluation(request { connection.post(EVALUATION_PATH, body, &request_options) })
        end

        # @param [String] eval_id
        # @return [Evaluation]
        # @raise [Error, Proofing::TimeoutError]
        def fetch_evaluation(eval_id:)
          path = "#{EVALUATION_PATH}/#{ERB::Util.url_encode(eval_id)}"
          parse_evaluation(request { connection.get(path, &request_options) })
        end

        private

        attr_reader :service_name

        def request
          yield
        rescue Faraday::Error => err
          raise Proofing::TimeoutError, 'Timed out waiting for RiskOS response' if timeout?(err)
          raise build_error(err)
        end

        def request_options
          ->(req) { req.options.context = { service_name: } }
        end

        def connection
          Faraday.new(url: IdentityConfig.store.socure_riskos_base_url, headers:) do |conn|
            conn.response :raise_error
            conn.request :retry, **RETRY_OPTIONS
            conn.request :instrumentation, name: 'request_metric.faraday'
            conn.response :json
            conn.options.timeout = IdentityConfig.store.socure_riskos_timeout_in_seconds
          end
        end

        def headers
          {
            'Authorization' => "Bearer #{IdentityConfig.store.socure_riskos_api_key}",
            'Content-Type' => 'application/json',
            'X-API-Version' => IdentityConfig.store.socure_riskos_api_version,
          }
        end

        def parse_evaluation(response)
          return Evaluation.new(response.body) if response.body.is_a?(Hash)
          raise Error.new('Unexpected response from RiskOS', status: response.status)
        end

        # Leaves out RiskOS's invalid_args, which can repeat submitted values.
        def build_error(err)
          body = err.response_body
          message = body['error'] if body.is_a?(Hash)
          Error.new(message || 'RiskOS request failed', status: err.response_status)
        end

        def timeout?(err)
          err.is_a?(Faraday::TimeoutError) ||
            (err.is_a?(Faraday::ConnectionFailed) && err.wrapped_exception.is_a?(Net::OpenTimeout))
        end
      end
    end
  end
end
