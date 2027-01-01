# frozen_string_literal: true

# A form an agency publishes for people to fill in through Login.gov. The agency writes it in the
# Partner Portal, which pushes each version here.
class HostedForm < ApplicationRecord
  has_many :versions,
           class_name: 'HostedFormVersion',
           dependent: :restrict_with_exception,
           inverse_of: :hosted_form

  def retired?
    retired_at.present?
  end

  # The version people fill in now. Older ones are kept for what was already sent on them.
  # @return [HostedFormVersion, nil]
  def open_version
    versions.order(number: :desc).first unless retired?
  end
end
