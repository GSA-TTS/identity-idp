# frozen_string_literal: true

class AbTestAssignment < ApplicationRecord
  OPT_OUT_BUCKET = 'opt_out'
  UI_REFRESH_BUCKET = 'updated_ui'

  class << self
    def bucket(**)
      find_by(**)&.bucket&.to_sym
    end

    def opt_out!(experiment:, discriminator:)
      find_or_initialize_by(experiment:, discriminator:).update!(bucket: OPT_OUT_BUCKET)
    end

    def opt_in_ui_refresh!(experiment:, discriminator:)
      find_or_initialize_by(experiment:, discriminator:).update!(bucket: UI_REFRESH_BUCKET)
    end
  end
end
