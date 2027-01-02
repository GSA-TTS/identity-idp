module NDS
  # The previews in AnonymousMailerPreview, with the NDS versions of the emails
  class AnonymousMailerPreview < ::AnonymousMailerPreview
    class << self
      # Rails only lists the previews that a class defines itself
      def emails
        superclass.emails
      end

      def call(...)
        Current.set(nds_layout_check: -> { true }) { super }
      end
    end
  end
end
