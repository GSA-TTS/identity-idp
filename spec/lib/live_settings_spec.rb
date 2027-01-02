require 'rails_helper'

RSpec.describe LiveSettings do
  let(:live_settings) { %i[idv_available idv_clear1_enabled_percent proofing_device_profiling] }
  let(:file) { {} }
  let(:s3_response) { nil }
  let(:s3_requests) { [] }

  before do
    stub_const('IdentityConfig::LIVE_SETTINGS', live_settings)
    allow(Identity::Hostdata).to receive_messages(
      in_datacenter?: true,
      env: 'int',
      instance_role: 'idp',
      aws_region: 'us-west-2',
      aws_account_id: '123456789',
    )
    Aws.config[:s3] = {
      stub_responses: {
        get_object: ->(context) do
          s3_requests << context.params.slice(:bucket, :key)
          s3_response || { body: file.to_yaml, version_id: 'version-2' }
        end,
      },
    }
    allow(Rails.logger).to receive(:info).and_call_original
    allow(Rails.logger).to receive(:error).and_call_original
    allow(NewRelic::Agent).to receive(:notice_error)
  end

  after do
    described_class.instance_variable_get(:@thread)&.kill&.join
    %i[@config @thread @s3_client].each { |name| described_class.instance_variable_set(name, nil) }
    Aws.config.delete(:s3)
  end

  describe '.refresh' do
    subject(:refresh) { described_class.refresh }

    let(:file) do
      {
        'idv_available' => false,
        'production' => { 'idv_clear1_enabled_percent' => 99 },
        'test' => { 'idv_clear1_enabled_percent' => 5 },
      }
    end

    it 'reads the same file as at startup' do
      refresh

      expect(s3_requests).to eq(
        [
          {
            bucket: 'login-gov.app-secrets.123456789-us-west-2',
            key: 'int/idp/v1/application.yml',
          },
        ],
      )
    end

    it 'changes the settings for the whole app' do
      expect { refresh }.to change { FeatureManagement.idv_available? }.from(true).to(false)
        .and change { IdentityConfig.store.idv_clear1_enabled_percent }.from(0).to(5)
    end

    it 'logs which settings changed, but not their values' do
      refresh

      expect(Rails.logger).to have_received(:info).with(
        {
          name: 'live_settings_changed',
          keys: %i[idv_available idv_clear1_enabled_percent],
          version: 'version-2',
        }.to_json,
      )
    end

    it 'goes back to the value from startup when it is removed from the file' do
      refresh
      file.delete('idv_available')

      expect { described_class.refresh }.to change { IdentityConfig.store.idv_available }.to(true)
    end

    context 'when nothing changed' do
      let(:file) { { 'idv_available' => true } }

      it 'keeps the same config and does not log' do
        expect { refresh }.to_not change { IdentityConfig.store }
        expect(Rails.logger).to_not have_received(:info).with(/live_settings/)
      end
    end

    context 'when a setting that is not live changes' do
      let(:file) { { 'proofer_mock_fallback' => false } }

      it 'ignores it' do
        expect { refresh }.to_not change { IdentityConfig.store.proofer_mock_fallback }.from(true)
      end
    end

    context 'with the percentage of an A/B test' do
      let(:live_settings) { %i[account_creation_passkey_auto_prompt_percent] }
      let(:file) { { 'account_creation_passkey_auto_prompt_percent' => 100 } }

      it 'changes who is in the test' do
        expect { refresh }.to change {
          AbTests::PASSKEY_AUTO_PROMPT.bucket(
            request: nil,
            service_provider: nil,
            session: {},
            user: build(:user),
            user_session: {},
          )
        }.from(nil).to(:auto_passkey_prompt)
      end
    end

    shared_examples 'a file that is not used' do |error_class|
      it 'keeps all of the current values and reports the error' do
        expect { refresh }.to_not change { IdentityConfig.store }

        expect(IdentityConfig.store.idv_available).to eq(true)
        expect(NewRelic::Agent).to have_received(:notice_error).with(error_class)
        expect(Rails.logger).to have_received(:error)
          .with({ name: 'live_settings_failed', error: error_class.name }.to_json)
      end
    end

    context 'when a value has the wrong type' do
      let(:file) { { 'idv_available' => false, 'idv_clear1_enabled_percent' => 'ten' } }

      it_behaves_like 'a file that is not used', ArgumentError
    end

    context 'when a value is not one of the allowed ones' do
      let(:file) { { 'idv_available' => false, 'proofing_device_profiling' => 'sometimes' } }

      it_behaves_like 'a file that is not used', RuntimeError
    end

    context 'when the percentages of an A/B test add up to more than 100' do
      let(:live_settings) do
        %i[
          doc_auth_vendor_lexis_nexis_percent
          doc_auth_vendor_socure_percent
          doc_auth_vendor_switching_enabled
          idv_available
        ]
      end
      let(:file) do
        {
          'doc_auth_vendor_lexis_nexis_percent' => 60,
          'doc_auth_vendor_socure_percent' => 60,
          'doc_auth_vendor_switching_enabled' => true,
          'idv_available' => false,
        }
      end

      it 'keeps all of the current values and names the test in the error' do
        expect { refresh }.to_not change { IdentityConfig.store }

        expect(NewRelic::Agent).to have_received(:notice_error).with(
          an_instance_of(LiveSettings::AbTestError)
            .and(having_attributes(message: 'DOC_AUTH_VENDOR: bucket percentages exceed 100')),
        )
        expect(Rails.logger).to have_received(:error).with(
          {
            name: 'live_settings_failed',
            error: 'LiveSettings::AbTestError',
            ab_test: 'DOC_AUTH_VENDOR',
          }.to_json,
        )
      end
    end

    context 'when the file is not valid YAML' do
      let(:s3_response) { { body: "idv_available: [false\n  broken" } }

      it_behaves_like 'a file that is not used', Psych::SyntaxError
    end

    context 'when S3 refuses access' do
      let(:s3_response) { 'AccessDenied' }

      it_behaves_like 'a file that is not used', Aws::S3::Errors::AccessDenied
    end

    context 'when S3 can not be reached' do
      let(:s3_response) { Seahorse::Client::NetworkingError.new(SocketError.new('no route')) }

      it_behaves_like 'a file that is not used', Seahorse::Client::NetworkingError
    end
  end

  describe '.start' do
    let(:interval) { 0.01 }
    let(:file) { { 'idv_available' => false } }
    let(:thread) { described_class.instance_variable_get(:@thread) }

    before do
      allow(Identity::Hostdata.config).to receive(:live_settings_refresh_interval_in_seconds)
        .and_return(interval)
    end

    it 'keeps refreshing in the background once a setting is read' do
      expect(IdentityConfig.store.idv_available).to eq(true)
      wait_until { IdentityConfig.store.idv_available == false }

      file['idv_available'] = true
      wait_until { IdentityConfig.store.idv_available == true }

      expect(thread.name).to eq('live_settings')
    end

    it 'keeps going after an error' do
      file['idv_available'] = 'maybe'
      IdentityConfig.store
      wait_until { s3_requests.size > 1 }

      file['idv_available'] = false
      wait_until { IdentityConfig.store.idv_available == false }
    end

    it 'starts a single thread when several ask at once' do
      allow(Thread).to receive(:new).and_call_original

      Array.new(5) { Thread.start { 100.times { IdentityConfig.store } } }.each(&:join)

      expect(Thread).to have_received(:new).once
    end

    it 'starts a new thread in a process that lost it, as after a fork' do
      IdentityConfig.store
      lost_thread = described_class.instance_variable_get(:@thread).tap { |t| t.kill.join }

      IdentityConfig.store

      expect(thread).to be_alive
      expect(thread).to_not eq(lost_thread)
    end

    shared_examples 'no thread' do
      it 'does not start a thread' do
        IdentityConfig.store

        expect(thread).to be_nil
      end
    end

    context 'when there are no live settings' do
      let(:live_settings) { [] }

      it_behaves_like 'no thread'
    end

    context 'when the interval is 0' do
      let(:interval) { 0 }

      it_behaves_like 'no thread'
    end

    context 'while the app is still starting' do
      before { allow(Rails.application).to receive(:initialized?).and_return(false) }

      it_behaves_like 'no thread'
    end
  end

  def wait_until
    Timeout.timeout(5) { sleep 0.005 until yield }
  end
end
