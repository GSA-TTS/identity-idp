# frozen_string_literal: true

# One published version of a form. It never changes: what people sent names it by number and by the
# digest of its definition.
class HostedFormVersion < ApplicationRecord
  belongs_to :hosted_form, inverse_of: :versions
  has_many :submissions,
           class_name: 'HostedFormSubmission',
           dependent: :restrict_with_exception,
           inverse_of: :hosted_form_version

  # @return [String] base64url SHA-256 of the definition, byte for byte as the agency published it
  def digest
    Digest::SHA256.urlsafe_base64digest(definition)
  end

  def verified_identity_required?
    acr_values == Saml::Idp::Constants::IAL_VERIFIED_ACR
  end

  # How a submission, and the statement about it, names the form.
  def reference
    { id: hosted_form.uuid, version: number, digest: }
  end
end
