# frozen_string_literal: true

class AbTestAssignment < ApplicationRecord
  OPT_OUT_BUCKET = 'opt_out'

  class << self
    def bucket(**)
      find_by(**)&.bucket&.to_sym
    end

    def opt_out!(experiment:, discriminator:)
      find_or_initialize_by(experiment:, discriminator:).update!(bucket: OPT_OUT_BUCKET)
    end

    def assign_unless_opted_out!(experiment:, discriminator:, bucket:)
      assignment = find_or_initialize_by(experiment:, discriminator:)
      assignment.update!(bucket:) if assignment.bucket != OPT_OUT_BUCKET
      assignment.bucket.to_sym
    rescue ActiveRecord::RecordNotUnique
      # Another request for the same browser saved the assignment first.
      find_by!(experiment:, discriminator:).bucket.to_sym
    end
  end
end
