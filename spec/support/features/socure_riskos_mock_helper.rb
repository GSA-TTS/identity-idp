# Sends Login.gov's RiskOS calls to the local mock (Proofing::Mock::SocureRiskos). The calls reach
# the mock's controller in the same process, so specs go through the real client, webhook and jobs.
module SocureRiskosMockHelper
  # Handles each call in its own thread, as a real server would. A call made while the app handles
  # another request would otherwise reset that request's state when it ends. WebMock also puts plain
  # hashes in rack.session, which Rails' session store cannot read.
  MOCK_APP = ->(env) do
    Thread.new do
      Rails.application.call(env.except('rack.session', 'rack.session.options'))
    end.value
  end.freeze

  # @param [String] host where the app runs. In JavaScript specs, the browser also opens the mock's
  #   Capture App page there.
  # @param [Hash] settings more IdentityConfig values, such as a product's percentage
  def use_socure_riskos_mock(host: 'http://www.example.com', **settings)
    allow(IdentityConfig.store).to receive_messages(
      socure_riskos_enabled: true,
      socure_riskos_base_url: "#{host}#{Proofing::Mock::SocureRiskos::PATH}",
      socure_riskos_webhook_bearer_token: 'riskos-mock-webhook-token',
      **settings,
    )
    reload_ab_tests
    Proofing::Mock::SocureRiskos.instance.reset!
    stub_request(:any, %r{\A#{Regexp.escape(host)}/(test/mock_socure_riskos|api/webhooks)/})
      .to_rack(MOCK_APP)
  end

  # @return [String] the host of the app server that the browser uses
  def socure_riskos_mock_server_host
    "http://#{page.server.host}:#{page.server.port}"
  end

  # @param [Hash{Symbol => String}] outcomes product to 'pass', 'fail' or 'review'
  def set_socure_riskos_mock_outcomes(**outcomes)
    Proofing::Mock::SocureRiskos.instance.outcomes = outcomes
  end

  # Finishes the capture on the mock's Capture App page, which the user is on.
  def complete_socure_riskos_mock_capture(outcome: 'pass', capture_status: 'SESSION_COMPLETE')
    expect(page).to have_content('Test RiskOS Document Capture')
    choose "outcome_#{outcome}", allow_label_click: true
    choose "capture_status_#{capture_status}", allow_label_click: true
    click_on 'Continue'
  end

  # @param [String] workflow
  # @return [WebMock::RequestPattern] evaluations started with this workflow
  def socure_riskos_mock_evaluation_request(workflow)
    a_request(:post, "#{IdentityConfig.store.socure_riskos_base_url}/api/evaluation")
      .with { |request| JSON.parse(request.body)['workflow'] == workflow }
  end
end
