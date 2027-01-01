# frozen_string_literal: true

# Decides which UI a request gets: the refreshed one (NDS) or the legacy one. The layout and the
# ui_refresh_bucket label on analytics events both come from here, so that they cannot disagree.
class NDSLayout
  COOKIE = :nds_layout
  NDS = 'nds'
  LEGACY = 'legacy'
  OPT_OUT = 'opt_out'

  # @param [ActionDispatch::Request] request
  # @param [String,nil] issuer Issuer of the service provider that the person came from
  def initialize(request:, issuer:)
    @request = request
    @issuer = issuer
  end

  def nds?
    bucket == NDS
  end

  # @return [String] the UI that this request gets, with opt_out for the legacy UI by choice
  def bucket
    return OPT_OUT if cookies[COOKIE] == OPT_OUT

    forced_bucket || (enabled? ? NDS : LEGACY)
  end

  # Whether to keep a browser on NDS for later visits without an allowlisted service provider
  def remember?
    return false if config.nds_look_and_feel_enabled || !allowed_issuer?

    [NDS, OPT_OUT].exclude?(cookies[COOKIE])
  end

  private

  attr_reader :request, :issuer

  # With the setting off, only the allowlist can turn NDS on. An empty allowlist then means that
  # nobody gets it, including browsers that an allowlisted service provider moved to NDS before.
  def enabled?
    return true if config.nds_look_and_feel_enabled
    return false if config.nds_look_and_feel_allowed_sp_issuers.empty?

    cookies[COOKIE] == NDS || allowed_issuer?
  end

  def allowed_issuer?
    config.nds_look_and_feel_allowed_sp_issuers.include?(issuer)
  end

  # Lets testers pick a UI. Not available in production.
  def forced_bucket
    return unless config.ui_test_bucket_params_enabled

    param = request.params[:ui_test_bucket]
    return if param == 'clear'

    [param, cookies[:ui_test_bucket]].find { |value| [NDS, LEGACY].include?(value) }
  end

  def cookies
    request.cookie_jar
  end

  def config
    IdentityConfig.store
  end
end
