# frozen_string_literal: true

# The public halves of one of an agency's keys. An agency keeps a key as one file with two private
# halves: one opens what people send, the other signs what the agency writes back. Login.gov never
# has either.
#
# An agency has a current key and, if it set one up, a spare. People's answers are sealed to both,
# so an agency that loses one can still open everything with the other.
class HostedFormKey < ApplicationRecord
  ROLES = %w[current spare].freeze

  validates :role, inclusion: { in: ROLES }

  # @return [Array<Hash>] as people's devices get them, the current one first
  def self.published_for(issuer)
    where(issuer:).sort_by { |key| ROLES.index(key.role) }.map(&:published)
  end

  def published
    {
      'kid' => SealedEnvelope.thumbprint(sealing_jwk),
      'role' => role,
      'seal' => sealing_jwk,
      'sign' => signing_jwk,
    }
  end
end
