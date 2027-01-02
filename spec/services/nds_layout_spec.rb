require 'rails_helper'

RSpec.describe NDSLayout do
  let(:allowed_issuer) { 'urn:gov:gsa:openidconnect:sp:allowed' }
  let(:other_issuer) { 'urn:gov:gsa:openidconnect:sp:other' }
  let(:enabled) { false }
  let(:allowed_issuers) { [allowed_issuer] }
  let(:ui_test_bucket_params_enabled) { true }
  let(:issuer) { nil }
  let(:cookie_jar) { {} }
  let(:params) { {} }
  let(:request) { instance_double(ActionDispatch::Request, cookie_jar:, params:) }

  subject(:layout) { described_class.new(request:, issuer:) }

  before do
    allow(IdentityConfig.store).to receive_messages(
      nds_look_and_feel_enabled: enabled,
      nds_look_and_feel_allowed_sp_issuers: allowed_issuers,
      ui_test_bucket_params_enabled:,
    )
  end

  shared_examples 'the UI' do |bucket, remember: false|
    it "is #{bucket}#{' and is remembered' if remember}" do
      expect(layout.bucket).to eq(bucket)
      expect(layout.nds?).to eq(bucket == 'nds')
      expect(layout.remember?).to eq(remember)
    end
  end

  context 'when enabled' do
    let(:enabled) { true }

    context('with no SP') { it_behaves_like 'the UI', 'nds' }

    context 'with an SP that is not allowlisted' do
      let(:issuer) { other_issuer }

      it_behaves_like 'the UI', 'nds'
    end

    context 'with an allowlisted SP' do
      let(:issuer) { allowed_issuer }

      it_behaves_like 'the UI', 'nds'
    end

    context 'with an empty allowlist' do
      let(:allowed_issuers) { [] }

      it_behaves_like 'the UI', 'nds'
    end

    context 'when the person opted out' do
      let(:cookie_jar) { { nds_layout: 'opt_out' } }

      it_behaves_like 'the UI', 'opt_out'
    end
  end

  context 'when not enabled' do
    context('with no SP') { it_behaves_like 'the UI', 'legacy' }

    context 'with an SP that is not allowlisted' do
      let(:issuer) { other_issuer }

      it_behaves_like 'the UI', 'legacy'
    end

    context 'with an allowlisted SP' do
      let(:issuer) { allowed_issuer }

      it_behaves_like 'the UI', 'nds', remember: true

      context 'when the person opted out' do
        let(:cookie_jar) { { nds_layout: 'opt_out' } }

        it_behaves_like 'the UI', 'opt_out'
      end
    end

    context 'when an allowlisted SP moved the browser to NDS before' do
      let(:cookie_jar) { { nds_layout: 'nds' } }

      it_behaves_like 'the UI', 'nds'

      context 'with an empty allowlist' do
        let(:allowed_issuers) { [] }

        it_behaves_like 'the UI', 'legacy'
      end
    end
  end

  describe 'the ui_test_bucket override' do
    let(:enabled) { true }

    context 'with a param' do
      let(:params) { { ui_test_bucket: 'legacy' } }

      it_behaves_like 'the UI', 'legacy'
    end

    context 'with a cookie' do
      let(:cookie_jar) { { ui_test_bucket: 'legacy' } }

      it_behaves_like 'the UI', 'legacy'

      context 'when the param clears it' do
        let(:params) { { ui_test_bucket: 'clear' } }

        it_behaves_like 'the UI', 'nds'
      end

      context 'when overrides are not allowed' do
        let(:ui_test_bucket_params_enabled) { false }

        it_behaves_like 'the UI', 'nds'
      end
    end
  end
end
