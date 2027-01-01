require 'rails_helper'
RSpec.describe AttemptsApi::TrackerEvents do
  # To run these specs locally, you need to compile the OpenAPI spec.
  # Either run `npm run build:openapi` in the root of the project or uncomment out the below lines.
  # after(:all) do
  #   FileUtils.rm('./docs/attempts-api/compiled-api.yml')
  # end

  # result = system('npm run build:openapi')
  # raise 'Failed to compile OpenAPI spec' unless result

  @event_data = begin
    begin
      spec = Openapi3Parser.load(File.open('./docs/attempts-api/compiled-api.yml'))
    rescue Errno::ENOENT
      raise 'Compiled OpenAPI spec not found. Please run `npm run build:openapi`'
    end
    spec.components.schemas.each_with_object({}) do |(name, values), hash|
      next unless values['allOf']
      next if name.include?('Event')
      props = values['allOf'][1]&.properties&.keys&.map(&:to_sym)
      hash[name] = props || []
    end
  end

  let(:methods) do
    AttemptsApi::TrackerEvents.instance_methods
  end

  let(:tracker) do
    Class.new do
      include AttemptsApi::TrackerEvents

      attr_reader :event_type, :metadata

      def track_event(event_type, metadata = {})
        @event_type = event_type
        @metadata = metadata
      end
    end.new
  end

  @event_data.each do |name, props|
    it "defines a method for #{name} with the correct properties" do
      expect(methods).to include(name.underscore.to_sym)

      method = AttemptsApi::TrackerEvents.instance_method(name.underscore.to_sym)
      required_args = method.parameters.filter_map { |type, param| [param, {}] if type == :keyreq }
      tracker.public_send(name.underscore, **required_args.to_h)

      expect(tracker.event_type).to eq(name.underscore.dasherize)
      # Remove :user_id from the sent properties as it is not part of the API
      expect(tracker.metadata.keys - [:user_id]).to match_array(props)
    end
  end

  describe 'failure reasons' do
    def documented_failure_reasons(name)
      compiled = YAML.safe_load_file('./docs/attempts-api/compiled-api.yml', aliases: true)
      reasons = compiled.dig('components', 'schemas', name, 'allOf', 1, 'properties')
      reasons['failure_reason']['properties'].transform_values do |prop|
        prop.dig('items', 'enum') || prop['enum']
      end
    end

    it 'documents the state_id errors that AgentPiiForm sends' do
      documented = documented_failure_reasons('IdvProofingAgentVerificationRequested')
      state_id = {
        document_number: '1' * 65,
        jurisdiction: 'X' * 65,
        expiration_date: '01/01/2099',
        issue_date: '01/01/2020',
        address1: '1 Main St',
        city: 'Albany',
        state: 'NY',
        zip_code: '12345',
      }
      form = Idv::ProofingAgent::AgentPiiForm.new(
        pii: {
          first_name: 'Fakey',
          last_name: 'McFakerson',
          dob: '1980-01-01',
          email: 'fakey@example.com',
          phone: '2025550100',
          ssn: '900123456',
          id_type: 'drivers_license',
          state_id:,
        }.with_indifferent_access,
      )
      errors = form.submit.errors

      expect(errors.keys).to include(
        :'state_id.document_number', :'state_id.jurisdiction', :'state_id.issue_date'
      )
      errors.each do |key, messages|
        expect(documented).to have_key(key.to_s)
        expect(documented[key.to_s]).to include(*messages)
      end
    end

    it 'documents the otp errors that GpoVerifyForm sends' do
      documented = documented_failure_reasons('IdvVerifyByMailEnterCodeSubmitted')
      user = create(:user, :with_pending_gpo_profile)
      otp = 'ABCDE12345'
      user.pending_profile.gpo_confirmation_codes.first.update!(
        otp_fingerprint: Pii::Fingerprinter.fingerprint(otp),
        code_sent_at: 1.year.ago,
      )
      attempts_api_tracker = AttemptsApi::Tracker.new(
        enabled_for_session: false, session_id: nil, request: nil, user:, sp: nil,
        cookie_device_uuid: nil, sp_redirect_uri: nil
      )
      cases = [['', true], ['WRONGCODE1', true], [otp, true], [otp, false]]
      sent = cases.flat_map do |code, another|
        form = GpoVerifyForm.new(
          attempts_api_tracker:, fraud_ops_tracker: double(idv_enrollment_complete: nil),
          user:, pii: {}, resolved_authn_context_result: nil, otp: code
        )
        allow(form).to receive(:user_can_request_another_letter?).and_return(another)
        attempts_api_tracker.parse_failure_reason(form.submit)[:otp].map(&:to_s)
      end

      expect(sent).to match_array(
        %w[blank confirmation_code_incorrect gpo_otp_expired
           gpo_otp_expired_and_cannot_request_another],
      )
      expect(documented['otp']).to match_array(sent)
    end
  end
end
