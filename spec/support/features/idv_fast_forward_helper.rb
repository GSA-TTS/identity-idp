# Starts a feature spec partway through identity verification. Instead of clicking through every
# earlier page, it writes what those pages would have left behind and opens the requested one.
#
# Tag a spec whose subject comes later in the flow:
#
#   RSpec.feature 'idv phone step', :js, :skip_earlier_idv_steps do
#
# The `complete_..._before_..._step` helpers then start at that step. Leave the tag off when the
# spec is about the earlier steps, or about what they log, charge for or count.
#
# spec/features/idv/fast_forward_spec.rb checks this against clicking through every page.
module IdvFastForwardHelper
  FAST_FORWARD_PATHS = {
    document_capture: :idv_document_capture_path,
    ssn: :idv_ssn_path,
    verify_info: :idv_verify_info_path,
    phone: :idv_phone_path,
  }.freeze

  # Runs in the same place as the app's own session code, so the values are stored the same way.
  class SessionWriter
    STEPS = FAST_FORWARD_PATHS.keys.freeze

    def initialize(user:, user_session:, sp_session:)
      @user = user
      @sp_session = sp_session || {}
      @idv_session = Idv::Session.new(
        user_session:,
        current_user: user,
        service_provider: ServiceProvider.find_by(issuer: issuer),
      )
    end

    def write_up_to(step)
      STEPS.take(STEPS.index(step) + 1).each { |reached| send(:"write_#{reached}") }
    end

    private

    attr_reader :user, :sp_session, :idv_session

    # The app counts views and submissions of each page
    def log_step(token, type = :view)
      Funnel::DocAuth::RegisterStep.new(user.id, issuer).call(token, type, true)
    end

    def issuer
      sp_session[:issuer] || sp_session['issuer']
    end

    # welcome, agreement, hybrid handoff and choice of ID
    def write_document_capture
      log_step('welcome')
      log_step('agreement')
      log_step('upload')
      document_capture_session = DocumentCaptureSession.create!(
        user:,
        issuer:,
        requested_at: Time.zone.now,
        document_type_requested: Idp::Constants::DocumentTypes::STATE_ID_CARD,
      )
      idv_session.document_capture_session_uuid = document_capture_session.uuid
      idv_session.proofing_started_at = Time.zone.now.iso8601
      idv_session.welcome_visited = true
      idv_session.clear1_allowed = false
      idv_session.idv_consent_given_at = Time.zone.now
      idv_session.opted_in_to_in_person_proofing = false
      idv_session.skip_doc_auth_from_how_to_verify = false
      idv_session.selfie_check_required = false
      idv_session.flow_path = 'standard'
    end

    def write_ssn
      log_step('document_capture')
      %w[front_image back_image document_capture].each { |token| log_step(token, :update) }
      DocAuthLog.find_by!(user:).update!(state: Idp::Constants::MOCK_IDV_APPLICANT[:state])
      idv_session.pii_from_doc = Pii::StateId.new(**Idp::Constants::MOCK_IDV_APPLICANT)
      idv_session.had_barcode_read_failure = false
      idv_session.selfie_check_performed = false
      idv_session.digital_id_facial_match = false
      idv_session.source_check_vendor = 'StateIdMock'
      idv_session.aamva_verified_attributes = %w[address dob state_id_number]
    end

    def write_verify_info
      log_step('ssn')
      idv_session.threatmetrix_session_id = SecureRandom.uuid
      idv_session.ssn = DocAuthHelper::GOOD_SSN
      idv_session.national_id_type = Idp::Constants::NationalIdType::SSN
    end

    def write_phone
      log_step('verify')
      log_step('verify', :update)
      idv_session.mark_verify_info_step_complete!
      idv_session.resolution_vendor = 'ResolutionMock'
      idv_session.residential_resolution_vendor = 'ResidentialAddressNotRequired'
      idv_session.threatmetrix_review_status = 'pass'
      idv_session.stepdown_attempts = 0
      idv_session.precheck_phone = {
        source: :mfa,
        phone: user.default_phone_configuration&.formatted_phone,
      }
      idv_session.applicant = idv_session.pii_from_doc.to_h.merge(
        aamva_verified_attributes: idv_session.aamva_verified_attributes,
        address_edited: false,
        consent_given_at: idv_session.idv_consent_given_at,
        ssn: idv_session.ssn,
        uuid: user.uuid,
      )
    end
  end

  # Phones take a different path through these steps, so specs for them always click through.
  def skip_earlier_idv_steps?
    RSpec.current_example.metadata[:skip_earlier_idv_steps].present? &&
      page.mode != :headless_chrome_mobile
  end

  # @param step [Symbol] a key of FAST_FORWARD_PATHS
  def fast_forward_idv_to(step)
    Warden.on_next_request do |proxy|
      session = proxy.env['rack.session']
      SessionWriter.new(
        user: proxy.user(:user),
        user_session: proxy.session(:user),
        sp_session: session['sp'] || session[:sp],
      ).write_up_to(step)
    end

    visit public_send(FAST_FORWARD_PATHS.fetch(step))
  end
end
