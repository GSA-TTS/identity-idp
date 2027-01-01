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
        values = prop['items'] || prop
        (values['anyOf'] || [values]).flat_map do |option|
          option['enum'] || Regexp.new(option['pattern'])
        end
      end
    end

    it 'documents the errors that AgentPiiForm sends' do
      documented = documented_failure_reasons('IdvProofingAgentVerificationRequested')
      state_id = {
        document_number: '123456789',
        jurisdiction: 'NY',
        expiration_date: '2099-01-01',
        issue_date: '2020-01-01',
        address1: '1 Main St',
        city: 'Albany',
        state: 'NY',
        zip_code: '12345',
      }
      pii = {
        first_name: 'Fakey',
        last_name: 'McFakerson',
        dob: '1980-01-01',
        email: 'fakey@example.com',
        phone: '2025550100',
        ssn: '900123456',
        id_type: 'drivers_license',
        state_id:,
      }
      numbers = %i[document_number jurisdiction expiration_date issue_date].index_with(12345678)
      unsupported = { address1: '1 Main St & Co', address2: 'Apt *', city: 'Troy 12' }
      cases = [
        { state_id: state_id.merge(document_number: '1' * 65, jurisdiction: 'X' * 65) },
        { state_id: state_id.merge(expiration_date: '01/01/2099', issue_date: '01/01/2020') },
        { state_id: state_id.merge(numbers) },
        { state_id: state_id.merge(unsupported) },
        { ssn: '' },
      ]
      sent = cases.flat_map do |bad_pii|
        form = Idv::ProofingAgent::AgentPiiForm.new(pii: pii.merge(bad_pii).with_indifferent_access)
        form.submit.errors.flat_map { |key, messages| [key.to_s].product(messages) }
      end

      expect(sent).to include(
        ['state_id.document_number', 'is too long (maximum is 64 characters)'],
        ['state_id.jurisdiction', 'is too long (maximum is 64 characters)'],
        ['state_id.issue_date', 'must be in YYYY-MM-DD format'],
        ['state_id.document_number', 'must be a string'],
        ['state_id.jurisdiction', 'must be a string'],
        ['state_id.expiration_date', 'must be a string'],
        ['state_id.issue_date', 'must be a string'],
        ['address1', 'has invalid characters (&)'],
        ['address2', 'has invalid characters (*)'],
        ['city', 'has invalid characters (1, 2)'],
        ['ssn', 'Please fill in this field.'],
      )
      undocumented = sent.reject do |key, message|
        documented[key]&.any? do |reason|
          reason.is_a?(Regexp) ? reason.match?(message) : reason == message
        end
      end
      expect(undocumented).to be_empty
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
