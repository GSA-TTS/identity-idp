# frozen_string_literal: true

module HostedForms
  # Opens a submission once a person has signed in, met what the form asks for and agreed to what it
  # shares. What they agreed to share is sealed to the agency now, while their information is
  # unlocked, and nobody gets it unless they send the form.
  class StartSubmission
    # @param [Hash{String=>Object}] attributes what the person agreed to share
    def initialize(version:, agency:, user:, shared_attributes:, attributes:)
      @version = version
      @agency = agency
      @user = user
      @shared_attributes = shared_attributes
      @attributes = attributes
    end

    # @return [HostedFormSubmission]
    def call
      submission = HostedFormSubmission.new(
        uuid: SecureRandom.uuid,
        hosted_form_version: version,
        issuer: agency.issuer,
        user:,
        subject: agency.subject_for(user),
        status: HostedFormSubmission::STARTED,
        shared_attributes:,
        verified_at: (user.active_profile.verified_at if version.verified_identity_required?),
        agency_keys: agency.keys,
        expires_at: IdentityConfig.store.hosted_forms_started_hours.hours.from_now,
      )
      seal_identity(submission) if attributes.present?
      submission.save!
      submission
    end

    private

    attr_reader :version, :agency, :user, :shared_attributes, :attributes

    # The key is made for this submission and forgotten. Login.gov's signature on the statement,
    # which has the digest of each envelope, is what shows that Login.gov sealed them.
    def seal_identity(submission)
      signing_key = OpenSSL::PKey::EC.generate(SealedEnvelope::CURVE)

      submission.identity_signing_jwk = SealedEnvelope.public_jwk(
        JWT::JWK.new(signing_key).export,
      )
      submission.identity_envelopes = submission.agency_keys.to_h do |key|
        sealed = SealedEnvelope.seal(
          attributes,
          recipient: key['seal'],
          signing_key:,
          context: Contexts.identity(submission, kid: key['kid']),
        )
        [key['kid'], sealed]
      end
    end
  end
end
