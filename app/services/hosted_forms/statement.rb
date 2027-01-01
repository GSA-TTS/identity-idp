# frozen_string_literal: true

module HostedForms
  # What Login.gov can say about a submission it can't read: who sent it, by the name that agency
  # knows them by, how they were verified, which form it was and exactly which envelopes were sent.
  # It is a JWT signed with the key that signs ID tokens, so an agency checks it against the
  # published JWKS without trusting whoever carried it.
  class Statement
    include Rails.application.routes.url_helpers

    # RFC 8725 §3.11: a type of its own, so it can't be taken for an ID token or an access token.
    TYPE = 'form-statement+jwt'

    def initialize(submission)
      @submission = submission
    end

    # @return [String]
    def sign
      JWT.encode(
        claims, private_key, IdTokenBuilder::JWT_SIGNING_ALGORITHM,
        typ: TYPE, kid: JWT::JWK.new(private_key).kid
      )
    end

    def url_options
      {}
    end

    private

    attr_reader :submission

    # It doesn't expire. It says what happened at `iat`.
    def claims
      {
        iss: root_url,
        aud: submission.issuer,
        sub: submission.subject,
        iat: submission.submitted_at.to_i,
        jti: SecureRandom.uuid,
        acr: submission.hosted_form_version.acr_values,
        verified_at: submission.verified_at&.to_i,
        submission: submission.uuid,
        form: submission.hosted_form_version.reference,
        device: submission.device,
        shared: submission.shared_attributes,
        envelopes: digests(submission.envelopes),
        identity: digests(submission.identity_envelopes),
      }.compact
    end

    def digests(envelopes)
      envelopes&.transform_values { |envelope| SealedEnvelope.digest(envelope) }
    end

    def private_key
      AppArtifacts.store.oidc_primary_private_key
    end
  end
end
