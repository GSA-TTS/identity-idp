# frozen_string_literal: true

module NDS
  # The three PIV/CAC setup steps (nickname, card-reader animation, add) shared
  # by the PIV/CAC setup and add-from-sign-in pages. `mobile:` swaps in the
  # card-reader-on-phone animation.
  class PivCacSetupStepsComponent < BaseComponent
    attr_reader :form, :mobile

    def initialize(form:, mobile: false)
      @form = form
      @mobile = mobile
    end

    def call
      render NDS::SetupStepsComponent.new do |steps|
        steps.with_step(heading: t('nds.piv_cac_setup.step_1')) { nickname_input }
        steps.with_step(heading: t('nds.piv_cac_setup.step_2')) { animation }
        steps.with_step(
          heading: t('nds.piv_cac_setup.step_3'),
          description: t('nds.piv_cac_setup.step_3_info'),
        )
      end
    end

    private

    def nickname_input
      render NDS::InputComponent.new(
        form:,
        attribute: :name,
        label: t('nds.piv_cac_setup.nickname'),
        id: 'name',
        required: true,
        maxlength: 20,
      )
    end

    def animation
      suffix = '_mobile' if mobile
      render NDS::AnimatedMediaComponent.new(
        src: "mfa-options/piv_cac_animation#{suffix}.mp4",
        poster: "mfa-options/piv_cac_poster#{suffix}.webp",
        label: t('nds.piv_cac_setup.animation_alt'),
        width: 768,
        height: 356,
      )
    end
  end
end
