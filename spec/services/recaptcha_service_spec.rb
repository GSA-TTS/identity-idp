require 'rails_helper'

RSpec.describe RecaptchaService do
  let(:analytics) { FakeAnalytics.new }

  describe '#initialize' do
    before do
      allow(Google::Auth::APIKeyCredentials).to receive(:make_creds)
        .and_return(:this_channel_is_insecure)
    end

    it 'configures timeout and bounded retry policy on create_assessment' do
      client_config = described_class.new.recaptcha_client.configure

      expect(client_config.rpcs.create_assessment.timeout).to eq(
        IdentityConfig.store.recaptcha_request_timeout_in_seconds,
      )
      expect(client_config.rpcs.create_assessment.retry_policy).to eq(
        initial_delay: 0.2,
        max_delay: 1.0,
        multiplier: 2.0,
        jitter: 0.1,
        retry_codes: ['UNAVAILABLE', 'DEADLINE_EXCEEDED'],
      )
      expect(client_config.rpcs.annotate_assessment.retry_policy).to be_nil
    end
  end

  describe '#create_assessment' do
    let(:recaptcha_token) { 'TOKEN' }
    let(:recaptcha_action) { 'ACTION' }
    let(:user_agent) { 'Example/1.0' }
    let(:user_ip_address) { '127.0.0.1' }
    let(:ja3_fingerprint) { 'e7d705a3286e19ea42f587b344ee6865' }
    let(:ja4_fingerprint) { 't13d1516h2_8daaf6152771_b186095e22b6' }
    subject(:create_assessment) do
      RecaptchaService.new.create_assessment(
        recaptcha_token:,
        recaptcha_action:,
        user_agent:,
        user_ip_address:,
        ja3_fingerprint:,
        ja4_fingerprint:,
      )
    end
    let(:recaptcha_client) { instance_double('Google::Cloud::RecaptchaEnterprise::RecaptchaEnterpriseService::Client') }
    let(:recaptcha_assessment) { instance_double('Google::Cloud::RecaptchaEnterprise::Assessment') }

    before(:example) do
      allow(Google::Auth::APIKeyCredentials).to receive(:make_creds)
      allow(Google::Cloud::RecaptchaEnterprise).to receive(:recaptcha_enterprise_service)
        .and_return(recaptcha_client)
      allow(recaptcha_client).to receive(:create_assessment).with(anything, anything)
        .and_return(recaptcha_assessment)
    end

    context 'when the token is invalid' do
      let(:invalid_reason) { 'MALFORMED' }

      before do
        allow(recaptcha_assessment).to receive_message_chain('token_properties.valid')
          .and_return(false)
        allow(recaptcha_assessment).to receive_message_chain('token_properties.invalid_reason')
          .and_return(invalid_reason)
      end

      it 'fails with the correct error' do
        result = create_assessment
        expect(result.success).to be(false)
        expect(result.errors).to eq([invalid_reason])
      end
    end

    context 'when the token is valid' do
      context 'when the action is different from the expected action' do
        let(:different_action) { 'DIFFERENT ACTION' }

        before do
          allow(recaptcha_assessment).to receive_message_chain('token_properties.valid')
            .and_return(true)
          allow(recaptcha_assessment).to receive_message_chain('token_properties.action')
            .and_return(different_action)
        end

        it 'fails with the correct error' do
          result = create_assessment
          expect(result.success).to be(false)
          expect(result.errors).to eq(
            ["Unexpected action #{different_action}, expected #{recaptcha_action}"],
          )
        end
      end

      context 'when the action is the same as the expected action' do
        before do
          allow(recaptcha_assessment).to receive_message_chain('token_properties.valid')
            .and_return(true)
          allow(recaptcha_assessment).to receive_message_chain('token_properties.action')
            .and_return(recaptcha_action)
          allow(recaptcha_assessment).to receive('name')
            .and_return('ASSESSMENT_ID')
          allow(recaptcha_assessment).to receive_message_chain('risk_analysis.score')
            .and_return(0.1)
          allow(recaptcha_assessment).to receive_message_chain('risk_analysis.reasons')
            .and_return('AUTOMATION')
          allow(recaptcha_assessment).to receive_message_chain(
            'risk_analysis.extended_verdict_reasons',
          ).and_return('Suspicious origin')
        end

        it 'succeeds with the assessment_id, score, and reasons' do
          result = create_assessment
          expect(result.success).to be(true)
          expect(result.errors).to be_empty
          expect(result.assessment_id).to eq('ASSESSMENT_ID')
          expect(result.score).to eq(0.1)
          expect(result.reasons).to eq('AUTOMATION')
          expect(result.extended_verdict_reasons).to eq('Suspicious origin')
        end

        it 'includes the user agent and user ip address in the assessment event' do
          allow(FeatureManagement).to receive(:recaptcha_enterprise_additional_context_enabled?)
            .and_return(true)

          expect(recaptcha_client).to receive(:create_assessment) do |request|
            event = request[:assessment][:event]
            expect(event[:user_agent]).to eq(user_agent)
            expect(event[:user_ip_address]).to eq(user_ip_address)
            recaptcha_assessment
          end

          create_assessment
        end

        it 'includes the JA3 and JA4 fingerprints in the assessment event' do
          allow(FeatureManagement).to receive(:recaptcha_enterprise_additional_context_enabled?)
            .and_return(true)

          expect(recaptcha_client).to receive(:create_assessment) do |request|
            event = request[:assessment][:event]
            expect(event[:ja3]).to eq(ja3_fingerprint)
            expect(event[:ja4]).to eq(ja4_fingerprint)
            recaptcha_assessment
          end

          create_assessment
        end

        context 'when additional context is enabled' do
          before do
            allow(FeatureManagement).to receive(:recaptcha_enterprise_additional_context_enabled?)
              .and_return(true)
          end

          context 'when the user agent and user ip address are not provided' do
            subject(:create_assessment) do
              RecaptchaService.new.create_assessment(recaptcha_token:, recaptcha_action:)
            end

            it 'omits them from the assessment event' do
              expect(recaptcha_client).to receive(:create_assessment) do |request|
                event = request[:assessment][:event]
                expect(event).not_to have_key(:user_agent)
                expect(event).not_to have_key(:user_ip_address)
                recaptcha_assessment
              end

              create_assessment
            end
          end

          context 'when the JA3 and JA4 fingerprints are not provided' do
            subject(:create_assessment) do
              RecaptchaService.new.create_assessment(recaptcha_token:, recaptcha_action:)
            end

            it 'omits them from the assessment event' do
              expect(recaptcha_client).to receive(:create_assessment) do |request|
                event = request[:assessment][:event]
                expect(event).not_to have_key(:ja3)
                expect(event).not_to have_key(:ja4)
                recaptcha_assessment
              end

              create_assessment
            end
          end

          context 'when the user agent and user ip address are blank' do
            let(:user_agent) { '' }
            let(:user_ip_address) { '' }

            it 'omits them from the assessment event' do
              expect(recaptcha_client).to receive(:create_assessment) do |request|
                event = request[:assessment][:event]
                expect(event).not_to have_key(:user_agent)
                expect(event).not_to have_key(:user_ip_address)
                recaptcha_assessment
              end

              create_assessment
            end
          end

          context 'when the JA3 and JA4 fingerprints are blank' do
            let(:ja3_fingerprint) { '' }
            let(:ja4_fingerprint) { '' }

            it 'omits them from the assessment event' do
              expect(recaptcha_client).to receive(:create_assessment) do |request|
                event = request[:assessment][:event]
                expect(event).not_to have_key(:ja3)
                expect(event).not_to have_key(:ja4)
                recaptcha_assessment
              end

              create_assessment
            end
          end
        end

        context 'when additional context is disabled' do
          before do
            allow(FeatureManagement).to receive(:recaptcha_enterprise_additional_context_enabled?)
              .and_return(false)
          end

          it 'omits the user agent, user ip address, and fingerprints from the event' do
            expect(recaptcha_client).to receive(:create_assessment) do |request|
              event = request[:assessment][:event]
              expect(event.keys).to contain_exactly(:site_key, :token)
              recaptcha_assessment
            end

            create_assessment
          end
        end
      end
    end
  end

  describe 'retry behavior' do
    let(:service) { described_class.new }
    let(:grpc_stub) do
      service.recaptcha_client
        .instance_variable_get(:@recaptcha_enterprise_service_stub)
        .instance_variable_get(:@grpc_stub)
    end
    let(:assessment_response) do
      Google::Cloud::RecaptchaEnterprise::V1::Assessment.new(
        name: 'projects/project-id/assessments/assessment-id',
        token_properties: Google::Cloud::RecaptchaEnterprise::V1::TokenProperties.new(
          valid: true,
          action: 'ACTION',
        ),
        risk_analysis: Google::Cloud::RecaptchaEnterprise::V1::RiskAnalysis.new(
          score: 0.9,
        ),
      )
    end

    let(:delays) { [] }

    before do
      allow(Google::Auth::APIKeyCredentials).to receive(:make_creds)
        .and_return(:this_channel_is_insecure)
      # Load Gapic::CallOptions::RetryPolicy before stubbing it and record delays without sleeping.
      service
      allow(Gapic::CallOptions::RetryPolicy).to receive(:new).and_wrap_original do |method, **args|
        method.call(**args).tap do |policy|
          policy.start!(mock_delay: ->(delay) { delays << delay })
        end
      end
    end

    it 'retries transient GRPC::Unavailable errors with exponential backoff and succeeds' do
      attempts = 0
      allow(grpc_stub).to receive(:create_assessment) do
        attempts += 1
        operation = instance_double(GRPC::ActiveCall::Operation)
        allow(operation).to receive(:execute) do
          raise GRPC::Unavailable, '502:Bad Gateway' if attempts <= 4

          assessment_response
        end
        operation
      end

      result = service.create_assessment(recaptcha_token: 'TOKEN', recaptcha_action: 'ACTION')

      expect(attempts).to eq(5)
      expect(delays.length).to eq(4)
      expect(delays[0]).to be_between(0.2, 0.3)
      expect(delays[1]).to be_between(0.4, 0.5)
      expect(delays[2]).to be_between(0.8, 0.9)
      expect(delays[3]).to eq(1.0)
      expect(result.success?).to be(true)
      expect(result.assessment_id).to eq('projects/project-id/assessments/assessment-id')
      expect(result.score).to be_within(0.001).of(0.9)
    end

    it 'stops retrying GRPC::Unavailable once the timeout deadline expires' do
      allow(IdentityConfig.store).to receive(:recaptcha_request_timeout_in_seconds)
        .and_return(0.05)

      attempts = 0
      allow(grpc_stub).to receive(:create_assessment) do
        attempts += 1
        operation = instance_double(GRPC::ActiveCall::Operation)
        allow(operation).to receive(:execute) do
          sleep 0.03
          raise GRPC::Unavailable, '502:Bad Gateway'
        end
        operation
      end

      expect do
        service.create_assessment(recaptcha_token: 'TOKEN', recaptcha_action: 'ACTION')
      end.to raise_error(Google::Cloud::UnavailableError)

      expect(attempts).to be >= 2
    end

    it 'does not retry non-retryable GRPC::InvalidArgument errors' do
      attempts = 0
      allow(grpc_stub).to receive(:create_assessment) do
        attempts += 1
        operation = instance_double(GRPC::ActiveCall::Operation)
        allow(operation).to receive(:execute).and_raise(GRPC::InvalidArgument, 'invalid argument')
        operation
      end

      expect do
        service.create_assessment(recaptcha_token: 'TOKEN', recaptcha_action: 'ACTION')
      end.to raise_error(Google::Cloud::InvalidArgumentError)

      expect(attempts).to eq(1)
    end
  end
end
