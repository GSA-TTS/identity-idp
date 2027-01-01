# frozen_string_literal: true

module Test
  # Pages and API endpoints of Proofing::Mock::SocureRiskos, a local stand-in for RiskOS.
  class MockSocureRiskosController < ApplicationController
    layout 'no_card'

    # The API endpoints are called by Login.gov's own RiskOS client, not by a browser.
    skip_before_action :verify_authenticity_token,
                       only: %i[create_evaluation show_evaluation documents]
    before_action :check_enabled

    # Sets the outcome of the next evaluations
    def index; end

    def update
      mock.outcomes = params.require(:outcomes).permit(*Proofing::Mock::SocureRiskos::PRODUCTS).to_h
      redirect_to test_mock_socure_riskos_url
    end

    # Fake Capture App
    def capture
      @eval_id = params[:eval_id]
      render_not_found if mock.evaluation(@eval_id).nil?
    end

    def finish_capture
      eval_id = params[:eval_id]
      mock.outcomes = { docv: params[:outcome] }
      return render_not_found unless mock.finish_capture(
        eval_id:,
        capture_status: capture_status_param,
      )

      mock.send_webhook(eval_id:, url: api_webhooks_socure_riskos_url)
      redirect_to mock.redirect_url(eval_id) || idv_socure_document_capture_update_url,
                  allow_other_host: true
    end

    # Fake Evaluation API
    def create_evaluation
      evaluation = mock.create_evaluation(
        JSON.parse(request.raw_post),
        capture_url: ->(eval_id) { test_mock_socure_riskos_capture_url(eval_id:) },
      )
      return render json: { error: 'workflow not found' }, status: :bad_request if evaluation.nil?

      render json: evaluation, status: :created
    rescue JSON::ParserError
      render json: { error: 'invalid body' }, status: :bad_request
    end

    def show_evaluation
      evaluation = mock.evaluation(params[:eval_id])
      return render_evaluation_not_found if evaluation.nil?

      render json: evaluation
    end

    def documents
      zip = mock.documents_zip(params[:eval_id])
      return head :no_content if zip.nil?

      send_data zip, filename: "#{params[:eval_id]}.zip", type: :zip
    end

    private

    def mock
      Proofing::Mock::SocureRiskos.instance
    end

    def check_enabled
      return if mock.enabled?

      raise ActionController::RoutingError, 'Test RiskOS is disabled'
    end

    def capture_status_param
      valid = Proofing::Mock::SocureRiskos::CAPTURE_STATUSES.map(&:id)
      valid.include?(params[:capture_status]) ? params[:capture_status] : valid.first
    end

    def render_evaluation_not_found
      render json: { error: "couldn't find evaluation record" }, status: :bad_request
    end
  end
end
