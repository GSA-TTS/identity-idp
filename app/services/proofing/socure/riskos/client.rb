# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # Calls Socure's RiskOS Evaluation API. Each evaluation runs a workflow that is configured in
      # the RiskOS dashboard.
      class Client
        # Relative, so that a base URL with a path keeps it, such as the local mock's
        # (Proofing::Mock::SocureRiskos).
        EVALUATION_PATH = 'api/evaluation'

        # Quick retries for a brief interruption. Only reads are retried, since every POST starts a
        # new evaluation.
        #
        # 429 is left out because RiskOS says how long to wait, which can be longer than a caller
        # should block for. See RequestError#retry_after.
        MAX_RETRIES = 2
        RETRY_OPTIONS = {
          interval: 0.5,
          interval_randomness: 0.5,
          backoff_factor: 2,
          max_interval: 2,
          methods: %i[get],
          retry_statuses: [502, 503, 504],
          exceptions: [Faraday::ConnectionFailed, Faraday::RetriableResponse],
        }.freeze

        # @param [String] service_name name for this request in request metrics
        def initialize(service_name:)
          @service_name = service_name
        end

        # @param [String] workflow name of the workflow to run
        # @param [Hash] individual fields for data.individual
        # @param [String] user_uuid
        # @param [Hash] custom more fields for data.custom, which RiskOS passes on to each check
        # @param [Integer] timeout in seconds. RiskOS runs the whole workflow before it answers.
        # @return [Evaluation]
        # @raise [RequestError, Proofing::TimeoutError]
        def create_evaluation(
          workflow:,
          individual:,
          user_uuid:,
          custom: {},
          timeout: IdentityConfig.store.socure_riskos_timeout_in_seconds
        )
          body = {
            id: SecureRandom.uuid,
            timestamp: Time.zone.now.utc.iso8601(3),
            workflow:,
            data: {
              individual:,
              custom: { customer_user_id: user_uuid, **custom },
            },
          }.to_json

          parse_evaluation(
            request { connection(timeout:).post(EVALUATION_PATH, body, &request_options) },
          )
        end

        # Has a shorter timeout, since RiskOS only looks up an evaluation that already ran.
        #
        # @param [String] eval_id
        # @param [Integer] max_retries 0 when a user is waiting for the page to load
        # @return [Evaluation]
        # @raise [RequestError, Proofing::TimeoutError]
        def fetch_evaluation(eval_id:, max_retries: MAX_RETRIES)
          timeout = IdentityConfig.store.socure_riskos_fetch_timeout_in_seconds
          path = evaluation_path(eval_id)
          parse_evaluation(
            request { connection(timeout:, max_retries:).get(path, &request_options) },
          )
        end

        # @param [String] eval_id
        # @return [Faraday::Response] a ZIP file, or an empty 204 when there are no documents
        # @raise [RequestError, Proofing::TimeoutError]
        def fetch_documents(eval_id:)
          timeout = IdentityConfig.store.socure_riskos_timeout_in_seconds
          path = "#{evaluation_path(eval_id)}/documents"
          request { connection(timeout:).get(path, &request_options) }
        end

        private

        attr_reader :service_name

        def evaluation_path(eval_id)
          "#{EVALUATION_PATH}/#{ERB::Util.url_encode(eval_id)}"
        end

        def request
          yield
        rescue Faraday::Error => err
          raise Proofing::TimeoutError, 'Timed out waiting for RiskOS response' if timeout?(err)
          raise build_error(err)
        end

        def request_options
          ->(req) { req.options.context = { service_name: } }
        end

        def connection(timeout:, max_retries: MAX_RETRIES)
          Faraday.new(url: IdentityConfig.store.socure_riskos_base_url, headers:) do |conn|
            conn.response :raise_error
            conn.request :retry, max: max_retries, retry_block: method(:log_retry), **RETRY_OPTIONS
            conn.request :instrumentation, name: 'request_metric.faraday'
            conn.response :json
            conn.options.timeout = timeout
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
          raise RequestError.new('Unexpected response from RiskOS', status: response.status)
        end

        def log_retry(retry_count:, exception:, **)
          NewRelic::Agent.notice_error(
            exception,
            custom_params: { retry: retry_count, service_name: },
          )
        end

        # Leaves out RiskOS's invalid_args, which can repeat submitted values.
        def build_error(err)
          body = err.response_body
          body = {} unless body.is_a?(Hash)
          RequestError.new(
            body['error'] || 'RiskOS request failed',
            status: err.response_status,
            retry_after: retry_after(body, err.response_headers || {}),
          )
        end

        # RiskOS uses X-Retry-After instead of the standard Retry-After, and may leave it out.
        def retry_after(body, headers)
          value = body['retry_after_seconds'] || headers['X-Retry-After']
          Float(value, exception: false)&.ceil
        end

        def timeout?(err)
          err.is_a?(Faraday::TimeoutError) ||
            (err.is_a?(Faraday::ConnectionFailed) && err.wrapped_exception.is_a?(Net::OpenTimeout))
        end
      end
    end
  end
end
