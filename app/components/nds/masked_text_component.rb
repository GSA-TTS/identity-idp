# frozen_string_literal: true

module NDS
  # Net-new NDS masked Social Security number for read-only reviews (nds bucket
  # only). Emits the design system's documented `.masked-text` markup: a
  # numeric `__value` with `__concealed` / `__revealed` states and the
  # CSS-only `__toggle` checkbox + `__icon-toggle` label, so revealing needs no
  # JavaScript. The icon slots follow Figma: "not visible, hide" while masked,
  # "visible, show" while revealed.
  class MaskedTextComponent < BaseComponent
    attr_reader :ssn, :tag_options

    def initialize(ssn:, **tag_options)
      @ssn = ssn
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
      t('idv.accessible_labels.masked_ssn', first_number: ssn[0], last_number: ssn[-1])
    end

    # Groups of [digits, ...] for the formatted SSN (e.g. ["123", "45", "6789"]).
    def groups
      SsnFormatter.format(ssn).split('-')
    end
  end
end
