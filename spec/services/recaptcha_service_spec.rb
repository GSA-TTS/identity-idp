require 'rails_helper'
require 'grpc'

RSpec.describe RecaptchaService do
  let(:analytics) { FakeAnalytics.new }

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

  describe '#annotate_assessment' do
    let(:service) { described_class.new }
    let(:assessment_id) { 'projects/project-id/assessments/assessment-id' }
    let(:reason) { RecaptchaAnnotator::AnnotationReasons::PASSED_TWO_FACTOR }
    let(:annotation) { RecaptchaAnnotator::Annotations::LEGITIMATE }

    before do
      allow(Google::Auth::APIKeyCredentials).to receive(:make_creds)
        .and_return(:this_channel_is_insecure)
      allow(service.recaptcha_client).to receive(:annotate_assessment)
    end

    it 'sends the assessment id, reason, and annotation' do
      service.annotate_assessment(assessment_id:, reason:, annotation:)

      expect(service.recaptcha_client).to have_received(:annotate_assessment).once do |request|
        expect(request.name).to eq(assessment_id)
        expect(request.reasons).to eq([:PASSED_TWO_FACTOR])
        expect(request.annotation).to eq(:LEGITIMATE)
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
    let(:request_timeout) { 5 }

    before do
      allow(Google::Auth::APIKeyCredentials).to receive(:make_creds)
        .and_return(:this_channel_is_insecure)
      # The client reads the timeout when it is built, so stub it before `service` is created.
      allow(IdentityConfig.store).to receive(:recaptcha_request_timeout_in_seconds)
        .and_return(request_timeout)
      # Capture the client's actual backoff without waiting between attempts.
      allow(Kernel).to receive(:sleep) { |delay| delays << delay }
    end

    def stub_rpc(method, &execute)
      allow(grpc_stub).to receive(method) do
        operation = instance_double(GRPC::ActiveCall::Operation)
        allow(operation).to receive(:execute, &execute)
        operation
      end
    end

    it 'retries unavailable assessments with exponential backoff up to the maximum delay' do
      stub_rpc(:create_assessment) do
        raise GRPC::Unavailable, 'unavailable' if delays.size < 4

        assessment_response
      end

      result = service.create_assessment(recaptcha_token: 'TOKEN', recaptcha_action: 'ACTION')

      expect(delays).to match(
        [
          be_between(0.2, 0.3),
          be_between(0.4, 0.5),
          be_between(0.8, 0.9),
          1.0,
        ],
      )
      expect(result.success?).to be(true)
      expect(result.assessment_id).to eq('projects/project-id/assessments/assessment-id')
      expect(result.score).to be_within(0.001).of(0.9)
    end

    context 'when Google stays unavailable past the request timeout' do
      let(:request_timeout) { 0.35 }

      it 'stops retrying once the shared deadline passes' do
        # Advance GAPIC's deadline clock by the mocked backoff instead of sleeping.
        start = Time.current
        allow_any_instance_of(Gapic::ServiceStub::RpcCall).to receive(:current_time) do
          start + delays.sum
        end
        stub_rpc(:create_assessment) { raise GRPC::Unavailable, 'unavailable' }

        expect do
          service.create_assessment(recaptcha_token: 'TOKEN', recaptcha_action: 'ACTION')
        end.to raise_error(Google::Cloud::UnavailableError)

        expect(delays.size).to eq(2)
      end
    end

    {
      GRPC::InvalidArgument => Google::Cloud::InvalidArgumentError,
      GRPC::DeadlineExceeded => Google::Cloud::DeadlineExceededError,
    }.each do |grpc_error, cloud_error|
      it "does not retry #{grpc_error}" do
        stub_rpc(:create_assessment) { raise grpc_error, 'request failed' }

        expect do
          service.create_assessment(recaptcha_token: 'TOKEN', recaptcha_action: 'ACTION')
        end.to raise_error(cloud_error)

        expect(grpc_stub).to have_received(:create_assessment).once
      end
    end

    it 'retries unavailable annotations with the same initial backoff' do
      stub_rpc(:annotate_assessment) do
        raise GRPC::Unavailable, 'unavailable' if delays.empty?

        Google::Cloud::RecaptchaEnterprise::V1::AnnotateAssessmentResponse.new
      end

      service.annotate_assessment(
        assessment_id: 'projects/project-id/assessments/assessment-id',
        reason: RecaptchaAnnotator::AnnotationReasons::INITIATED_TWO_FACTOR,
        annotation: RecaptchaAnnotator::Annotations::LEGITIMATE,
      )

      expect(grpc_stub).to have_received(:annotate_assessment).twice
      expect(delays).to match([be_between(0.2, 0.3)])
    end
  end
end
