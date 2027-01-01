# frozen_string_literal: true

module Proofing
  module Mock
    # A local stand-in for the RiskOS Evaluation API, so that developers can run the RiskOS paths
    # without a Socure sandbox. It answers from the fixtures in spec/fixtures/socure_riskos.
    #
    # To use it, point socure_riskos_base_url at Test::MockSocureRiskosController, for example
    # http://localhost:3000/test/mock_socure_riskos. It only works outside production, with test
    # routes on. Evaluations are kept in memory.
    class SocureRiskos
      include Singleton

      PATH = '/test/mock_socure_riskos'
      PRODUCTS = %i[docv kyc phone_risk].freeze

      Outcome = Struct.new(:id, :text)
      OUTCOMES = [
        Outcome.new('pass', 'Pass'),
        Outcome.new('fail', 'Fail'),
        Outcome.new('review', 'Review (RiskOS decision only, the check passes)'),
      ].freeze

      CaptureStatus = Struct.new(:id, :text)
      CAPTURE_STATUSES = [
        CaptureStatus.new('SESSION_COMPLETE', 'Complete'),
        CaptureStatus.new('SESSION_EXPIRED', 'Link expired'),
        CaptureStatus.new('CONSENT_DECLINED', 'Consent declined'),
      ].freeze

      # A paused capture is kept until the user finishes it. Tests and local runs need few.
      MAX_EVALUATIONS = 100

      # @return [Hash{Symbol => String}] the outcome of each product's next evaluation
      attr_reader :outcomes

      def initialize
        @mutex = Mutex.new
        reset!
      end

      def reset!
        @mutex.synchronize do
          @evaluations = {}
          @outcomes = PRODUCTS.index_with { 'pass' }
        end
      end

      def enabled?
        return false if Rails.env.production? || !IdentityConfig.store.enable_test_routes

        URI(IdentityConfig.store.socure_riskos_base_url.to_s).path.to_s.start_with?(PATH)
      rescue URI::Error
        false
      end

      # @param [Hash{String => String}] new_outcomes product name to one of OUTCOMES' ids
      def outcomes=(new_outcomes)
        valid = OUTCOMES.map(&:id)
        PRODUCTS.each do |product|
          value = new_outcomes[product.to_s] || new_outcomes[product]
          @outcomes[product] = value if valid.include?(value)
        end
      end

      # @param [Hash] request_body the parsed body of a POST to the Evaluation API
      # @param [String] capture_url where the Capture App page for a DocV evaluation is
      # @return [Hash, nil] the evaluation, or nil for an unknown workflow
      def create_evaluation(request_body, capture_url:)
        workflow = request_body['workflow']
        product = product_for(workflow)
        return if product.nil?

        eval_id = SecureRandom.uuid
        body = product == :docv ?
          paused_docv_body(eval_id:, capture_url: capture_url.call(eval_id)) :
          apply_outcome(fixture(product), product:, outcome: outcomes[product])
        body.merge!('eval_id' => eval_id, 'id' => request_body['id'], 'workflow' => workflow)
        redirect_url = request_body.dig('data', 'individual', 'docv', 'config', 'redirect', 'url')
        store(eval_id, body:, redirect_url:)
        body
      end

      # @return [Hash, nil]
      def evaluation(eval_id)
        @mutex.synchronize { @evaluations[eval_id]&.fetch(:body) }
      end

      # @return [String, nil] where the Capture App sends the user afterwards, if Login.gov said
      def redirect_url(eval_id)
        @mutex.synchronize { @evaluations[eval_id]&.fetch(:redirect_url) }
      end

      # Ends a paused DocV evaluation, as RiskOS does when the user leaves the Capture App.
      #
      # @param [String] eval_id
      # @param [String] capture_status one of CAPTURE_STATUSES' ids
      # @return [Boolean] whether there was a paused evaluation
      def finish_capture(eval_id:, capture_status:)
        @mutex.synchronize do
          stored = @evaluations[eval_id]
          next false if stored.nil? || stored[:body]['eval_status'] != 'evaluation_paused'

          stored[:body] = completed_docv_body(stored[:body], capture_status:)
          true
        end
      end

      # Tells Login.gov that an evaluation finished, as RiskOS does.
      #
      # @param [String] eval_id
      # @param [String] url of SocureRiskosWebhookController
      # @return [Faraday::Response, nil] nil when no webhook token is set
      def send_webhook(eval_id:, url:)
        token = IdentityConfig.store.socure_riskos_webhook_bearer_token
        return if token.blank?

        Faraday.post(url) do |req|
          req.body = {
            event_id: SecureRandom.uuid,
            event_at: Time.zone.now.utc.iso8601(3),
            event_type: 'evaluation_completed',
            data: { eval_id: },
          }.to_json
          req.headers = {
            'Content-Type' => 'application/json',
            'Authorization' => "Bearer #{token}",
          }
          req.options.context = { service_name: 'socure_riskos_mock_webhook' }
        end
      end

      # @return [String, nil] a ZIP file like RiskOS's, with the test document images
      def documents_zip(eval_id)
        body = evaluation(eval_id)
        return if body.nil? || body['eval_status'] != 'evaluation_completed'

        Zip::OutputStream.write_buffer do |stream|
          {
            'documentfrontDoc_Front_1_blob.jpg' => 'id-front.jpg',
            'documentbackDoc_Back_1_blob.jpg' => 'id-back.jpg',
          }.each do |name, fixture_name|
            stream.put_next_entry("#{DocAuth::Socure::Riskos::ImagesRequest::IMAGE_FOLDER}#{name}")
            stream.write(Rails.root.join('spec/fixtures/doc_auth_images', fixture_name).binread)
          end
        end.string
      end

      private

      def product_for(workflow)
        {
          IdentityConfig.store.socure_riskos_workflow_docv => :docv,
          IdentityConfig.store.socure_riskos_workflow_kyc => :kyc,
          IdentityConfig.store.socure_riskos_workflow_phone_risk => :phone_risk,
        }[workflow]
      end

      def store(eval_id, **attributes)
        @mutex.synchronize do
          @evaluations.shift while @evaluations.size >= MAX_EVALUATIONS
          @evaluations[eval_id] = attributes
        end
      end

      def fixture(product)
        name = { docv: :docv_completed, kyc: :kyc_plus, phone_risk: :phone_risk }.fetch(product)
        JSON.parse(Rails.root.join('spec', 'fixtures', 'socure_riskos', "#{name}.json").read)
      end

      def paused_docv_body(eval_id:, capture_url:)
        body = JSON.parse(
          Rails.root.join('spec', 'fixtures', 'socure_riskos', 'docv_paused.json').read,
        )
        response = body['data_enrichments'].first['response']
        response['data']['docvTransactionToken'] = eval_id
        response['data']['url'] = capture_url
        body
      end

      def completed_docv_body(paused_body, capture_status:)
        body = apply_outcome(fixture(:docv), product: :docv, outcome: outcomes[:docv])
        body.merge!(paused_body.slice('id', 'eval_id', 'workflow'))
        capture = body['data_enrichments'].first['response']
        capture['data'] = paused_body['data_enrichments'].first['response']['data']
        capture['status'] = capture_status
        body
      end

      def apply_outcome(body, product:, outcome:)
        body['decision'] = { 'pass' => 'ACCEPT', 'fail' => 'REJECT', 'review' => 'REVIEW' }[outcome]
        return body unless outcome == 'fail'

        check = body['data_enrichments'].find { |item| item['enrichment_provider'] == 'Socure' }
        fail_check(check['response'], product:)
        body
      end

      def fail_check(response, product:)
        case product
        when :docv
          response['documentVerification']['decision']['value'] = 'reject'
          response['documentVerification']['reasonCodes'] += ['R827']
        when :kyc
          response['kycPlus']['fieldValidations'].transform_values! { 0.01 }
        when :phone_risk
          response['phoneRisk']['score'] = 0.99
          response['namePhoneCorrelation']['score'] = 0.01
        end
      end
    end
  end
end
