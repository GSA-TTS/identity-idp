# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DocAuth::BaseRequest do
  let(:endpoint) { 'https://api.example.test/test' }
  let(:request_headers) { {} }
  let(:status) { 200 }
  let(:subject) { described_class.new }

  describe '#fetch' do
    let(:metric_name) { 'Test Metric' }
    let(:body) { { item: 'test' } }

    context 'when not implemented methods are implemented' do
      before do
        allow(subject).to receive_messages(
          metric_name:, body:, endpoint:, request_headers:,
        )
      end

      context 'when the request is successful' do
        context 'when the request method is the default' do
          before do
            stub_request(:get, endpoint).to_return(status: status, body: { success: true }.to_json)
          end

          context 'when handle_http_response is not implemented' do
            it 'raises a NotImplementedError for the handle http response method' do
              expect { subject.fetch }.to raise_error(NotImplementedError)
            end
          end

          context 'when handle_http_response is implemented' do
            let(:response) { { success: true } }

            before do
              allow(subject).to receive(:handle_http_response).and_return(response)
            end

            it 'returns the result of handle_http_response' do
              expect(subject.fetch).to eq(response)
            end
          end
        end

        context 'when the request method is get' do
          let(:http_method) { :get }

          before do
            stub_request(http_method, endpoint).to_return(
              status: status,
              body: { success: true }.to_json,
            )
            allow(subject).to receive_messages(http_method:)
          end

          context 'when handle_http_response is not implemented' do
            it 'raises a NotImplementedError for the handle http response method' do
              expect { subject.fetch }.to raise_error(NotImplementedError)
            end
          end

          context 'when handle_http_response is implemented' do
            let(:response) { { success: true } }

            before do
              allow(subject).to receive(:handle_http_response).and_return(response)
            end

            it 'returns the result of handle_http_response' do
              expect(subject.fetch).to eq(response)
            end
          end
        end

        context 'when the request method is post' do
          let(:http_method) { :post }

          before do
            stub_request(http_method, endpoint).to_return(
              status: status,
              body: { success: true }.to_json,
            )
            allow(subject).to receive_messages(http_method:)
          end

          it 'raises a NotImplementedError for the handle http response method' do
            expect { subject.fetch }.to raise_error(NotImplementedError)
          end
        end

        context 'when the request method is not implemented' do
          let(:http_method) { :patch }

          before do
            stub_request(http_method, endpoint).to_return(
              status: status,
              body: { success: true }.to_json,
            )
            allow(subject).to receive_messages(http_method:)
          end

          it 'raises a NotImplementedError for the handle http response method' do
            expect do
              subject.fetch
            end.to raise_error(NotImplementedError, 'HTTP method patch not implemented')
          end
        end
      end

      context 'when the request is unsuccessful' do
        context 'when the request returns a 5XX response' do
          context 'when the response has a response body' do
            before do
              stub_request(:get, endpoint).to_return(status: 500, body: { success: false }.to_json)
            end

            it 'raises a NotImplementedError for the handle_invalid_response_hook method' do
              expect { subject.fetch }.to raise_error(NotImplementedError)
            end
          end

          context 'when the response does not have a response body' do
            before do
              stub_request(:get, endpoint).to_return(status: 500)
            end

            it 'raises a NotImplementedError for the handle_invalid_response_hook method' do
              expect { subject.fetch }.to raise_error(NotImplementedError)
            end
          end
        end

        context 'when the request returns a 4XX response' do
          context 'when the response has a response body' do
            before do
              stub_request(:get, endpoint).to_return(status: 400, body: { success: false }.to_json)
            end

            it 'raises a NotImplementedError for the handle_invalid_response_hook method' do
              expect { subject.fetch }.to raise_error(NotImplementedError)
            end
          end

          context 'when the response does not have a response body' do
            before do
              stub_request(:get, endpoint).to_return(status: 400)
            end

            it 'raises a NotImplementedError for the handle_invalid_response_hook method' do
              expect { subject.fetch }.to raise_error(NotImplementedError)
            end
          end
        end

        context 'when the request returns a 404 response' do
          let(:response) { { success: true } }

          before do
            allow(subject).to receive(:handle_http_response).and_return(response)
            stub_request(:get, endpoint)
              .to_return(status: 404, body: { success: false }.to_json)
              .then
              .to_return(status: 200, body: response.to_json)
          end

          it 'retries and returns the result of handle_http_response' do
            expect(NewRelic::Agent).to receive(:notice_error)

            expect(subject.fetch).to eq(response)
          end
        end

        context 'when faraday throws a timeout exception' do
          let(:result) { subject.fetch }

          before do
            allow_any_instance_of(Faraday::Connection).to receive(:get).and_raise(
              Faraday::TimeoutError.new,
            )
            subject.fetch
          end

          it 'returns a connection error response' do
            expect(result).to be_an_instance_of(DocAuth::Response)
            expect(result.to_h).to include(
              success: false,
              errors: { network: true },
              exception: instance_of(Faraday::TimeoutError),
            )
          end
        end
      end
    end

    context 'not implemented methods' do
      context 'when metric_name is not implemented' do
        before do
          allow(subject).to receive_messages(
            body:, endpoint:, request_headers:,
          )
        end

        it 'raises a NotImplementedError for the metric_name method' do
          expect { subject.fetch }.to raise_error(NotImplementedError)
        end
      end

      context 'when body is not implemented' do
        let(:http_method) { :post }

        before do
          allow(subject).to receive_messages(
            http_method:, metric_name:, endpoint:, request_headers:,
          )
        end

        it 'raises a NotImplementedError for the body method' do
          expect { subject.fetch }.to raise_error(NotImplementedError)
        end
      end

      context 'when endpoint is not implemented' do
        before do
          allow(subject).to receive_messages(metric_name:, request_headers:)
        end

        it 'raises a NotImplementedError for the endpoint method' do
          expect { subject.fetch }.to raise_error(NotImplementedError)
        end
      end

      context 'when request_header is not implemented' do
        before do
          allow(subject).to receive_messages(metric_name:, endpoint:)
        end

        it 'raises a NotImplementedError for the request_header method' do
          expect { subject.fetch }.to raise_error(NotImplementedError)
        end
      end
    end
  end
end
