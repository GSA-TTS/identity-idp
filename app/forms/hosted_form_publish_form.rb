# frozen_string_literal: true

# What the Partner Portal sends when an agency publishes a version of a form, or retires the form.
# The definition follows the published form schema. The app checks it in full before it draws it.
# What is checked here is what Login.gov has to be sure of to serve the form and carry what comes
# back.
class HostedFormPublishForm
  include ActiveModel::Model

  SCHEMA = 'https://slavingia.github.io/gsa/schema/form.v1.json'
  MAX_DEFINITION_LENGTH = 400_000
  MAX_NAME_LENGTH = 200
  ACR_VALUES = [
    Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
    Saml::Idp::Constants::IAL_VERIFIED_ACR,
  ].freeze
  VERSION_ATTRIBUTES = %i[
    number definition acr_values prefill retention_days sign_in_again
  ].freeze

  attr_reader :agency, :uuid, :retired, *VERSION_ATTRIBUTES

  validate :validate_uuid
  validate :validate_owner
  validate :validate_agency_publishes
  validate :validate_has_version
  validate :validate_retired
  validate :validate_number, if: :version?
  validate :validate_definition, if: :version?
  validate :validate_acr_values, if: :version?
  validate :validate_prefill, if: :version?
  validate :validate_facts, if: :version?
  validate :validate_retention_days, if: :version?
  validate :validate_sign_in_again, if: :version?
  validate :validate_unchanged, if: :version?

  # @param [HostedForms::Agency] agency
  # @param [String] uuid the form's ID, which the Partner Portal makes
  # @param [Hash, nil] version left out to retire a form without publishing anything
  def initialize(agency:, uuid:, version: nil, retired: false)
    @agency = agency
    @uuid = uuid
    @retired = retired.nil? ? false : retired
    @version = version
    version.to_h.symbolize_keys.slice(*VERSION_ATTRIBUTES).each do |name, value|
      instance_variable_set(:"@#{name}", value)
    end
    @sign_in_again = false if @sign_in_again.nil?
    @prefill = [] if @prefill.nil?
  end

  # @return [FormResponse]
  def submit
    success = valid?
    save if success

    FormResponse.new(
      success:,
      errors:,
      extra: {
        issuer: agency.issuer, form_id: uuid.to_s, form_version: number, retired:
      },
    )
  end

  private

  attr_reader :version

  def version?
    version.present?
  end

  def save
    HostedForm.transaction do
      record = form || HostedForm.new(uuid:, issuer: agency.issuer)
      record.retired_at = retired ? record.retired_at || Time.zone.now : nil
      record.save!
      if version? && existing_version.nil?
        record.versions.create!(
          number:, definition:, acr_values:, prefill:, retention_days:, sign_in_again:,
          name: parsed_definition['name']
        )
      end
    end
  end

  def form
    return @form if defined?(@form)

    @form = HostedForm.find_by(uuid: uuid.to_s)
  end

  def existing_version
    return @existing_version if defined?(@existing_version)

    @existing_version = form&.versions&.find_by(number:)
  end

  def validate_uuid
    reject(:id, :invalid, 'must be a UUID') unless uuid.to_s.match?(Idp::Constants::UUID_REGEX)
  end

  def validate_owner
    return if form.nil? || form.issuer == agency.issuer

    reject(:id, :taken, 'is already in use')
  end

  # A retired form can still be retired again, so an agency can always take one down.
  def validate_agency_publishes
    return if !version?

    reject(:issuer, :not_allowed, 'can’t publish forms yet') if !agency.publishes?
    reject(:keys, :missing, 'need to be set up before a form is published') if agency.keys.empty?
  end

  def validate_has_version
    reject(:version, :blank, 'is required') if !version? && form.nil?
  end

  def validate_retired
    reject(:retired, :invalid, 'must be true or false') if [true, false].exclude?(retired)
  end

  def validate_number
    return reject(:number, :invalid, 'must be a whole number, 1 or more') if !positive?(number)
    return if existing_version || form.nil?

    latest = form.versions.maximum(:number).to_i
    reject(:number, :not_newer, "must be more than #{latest}") if number <= latest
  end

  def validate_definition
    problem =
      if !definition.is_a?(String) then 'must be the form as JSON text'
      elsif definition.length > MAX_DEFINITION_LENGTH
        "must be #{MAX_DEFINITION_LENGTH} characters or fewer"
      elsif !parsed_definition.is_a?(Hash) then 'is not a JSON object'
      elsif parsed_definition['$schema'] != SCHEMA then "must name its schema, #{SCHEMA}"
      elsif !name? then "needs a name of #{MAX_NAME_LENGTH} characters or fewer"
      elsif !parsed_definition['fields'].is_a?(Array) || parsed_definition['fields'].empty?
        'needs at least one question'
      end
    reject(:definition, :invalid, problem) if problem
    return if problem || sendable?

    reject(
      :definition, :not_sendable,
      'ends in ink, with a notary, in person or with someone else’s signature, which can’t be ' \
      'sent through Login.gov yet'
    )
  end

  def validate_acr_values
    if !ACR_VALUES.include?(acr_values)
      reject(:acr_values, :invalid, "must be one of #{ACR_VALUES.join(', ')}")
    elsif verified? && !agency.service_provider.identity_proofing_allowed?
      reject(:acr_values, :not_allowed, 'asks for more than this agency’s integration allows')
    end
  end

  def validate_prefill
    unknown = Array(prefill) - HostedForms::SharedAttributes::ALL
    if !prefill.is_a?(Array) || unknown.any?
      reject(:prefill, :invalid, 'has an attribute Login.gov doesn’t share')
    elsif !verified? && (prefill & HostedForms::SharedAttributes::VERIFIED).any?
      reject(:prefill, :unverified, 'needs people to have verified their identity')
    end
  end

  # A fact is filled in from the account, so the form has to ask to share what it is made of.
  def validate_facts
    return if !parsed_definition.is_a?(Hash)

    facts = facts_in(parsed_definition['fields']).uniq
    supplied = HostedForms::SharedAttributes::FACTS
    if (facts - supplied.keys).any?
      reject(:definition, :unknown_fact, 'asks for a fact that Login.gov doesn’t have')
    elsif (supplied.values_at(*facts).flatten - Array(prefill)).any?
      reject(:prefill, :incomplete, 'leaves out something the form fills in')
    end
  end

  def validate_retention_days
    most = IdentityConfig.store.hosted_forms_max_retention_days
    return if positive?(retention_days) && retention_days <= most

    reject(:retention_days, :invalid, "must be a whole number from 1 to #{most}")
  end

  def validate_sign_in_again
    return if [true, false].include?(sign_in_again)

    reject(:sign_in_again, :invalid, 'must be true or false')
  end

  # People's submissions name a version and a digest, so what a version says can't change. Sending
  # the same version again is fine, and is how the Partner Portal retries.
  def validate_unchanged
    return if existing_version.nil?
    return if VERSION_ATTRIBUTES.all? { |name| existing_version[name] == public_send(name) }

    reject(:number, :published, 'is already published and can’t change')
  end

  def verified?
    acr_values == Saml::Idp::Constants::IAL_VERIFIED_ACR
  end

  def positive?(number)
    number.is_a?(Integer) && number.positive?
  end

  def parsed_definition
    return @parsed_definition if defined?(@parsed_definition)

    @parsed_definition = (JSON.parse(definition) if definition.is_a?(String))
  rescue JSON::ParserError
    @parsed_definition = nil
  end

  def name?
    name = parsed_definition['name']
    name.is_a?(String) && name.present? && name.length <= MAX_NAME_LENGTH
  end

  def sendable?
    [nil, 'sealed'].include?(parsed_definition['finish']) && parsed_definition['signers'].blank?
  end

  def facts_in(part)
    case part
    when Array then part.flat_map { |item| facts_in(item) }
    when Hash
      own = part['type'] == 'fact' ? [part['fact']] : []
      own + part.values.grep(Enumerable).flat_map { |item| facts_in(item) }
    else []
    end
  end

  def reject(attribute, type, message)
    errors.add(attribute, message, type:)
  end
end
