# frozen_string_literal: true

module NDS
  # Net-new NDS masked Social Security number for read-only reviews (nds bucket
  # only). Emits the design system's documented `.masked-text` markup: a
  # numeric `__value` with `__concealed` / `__revealed` states and the
  # CSS-only `__toggle` checkbox + `__icon-toggle` label, so revealing needs no
  # JavaScript. The icon slots follow Figma: "not visible, hide" while masked,
  # "visible, show" while revealed.
  class MaskedTextComponent < BaseComponent
    attr_reader :ssn, :toggle_label, :tag_options

    # @param ssn [String] the number to mask
    # @param toggle_label [String, nil] accessible name of the show/hide
    #   toggle. Defaults to the Social Security number wording.
    def initialize(ssn:, toggle_label: nil, **tag_options)
      @ssn = ssn
      @toggle_label = toggle_label
      @tag_options = tag_options
    end

    def css_class
      ['masked-text', 'masked-text--toggleable', *tag_options[:class]]
    end

    def value_id
      "masked-text-value-#{unique_id}"
    end

    def toggle_id
      "masked-text-toggle-#{unique_id}"
    end

    def masked_label
      t('nds.masked_value.ssn_label', last_four: NDSMaskedValue.last_four(ssn))
    end

    # Groups of [digits, ...] for the formatted SSN (e.g. ["123", "45", "6789"]).
    def groups
      SsnFormatter.format(ssn).split('-')
    end
  end
end
