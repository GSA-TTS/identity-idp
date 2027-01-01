# frozen_string_literal: true

module NDS
  # Renders the design system's personal key card (`.personal-key-display`): the
  # generated-on date, the key in groups, and the shared Copy / Download / Print row.
  # Screen readers hear "Personal key" and the groups; the visual separators are hidden.
  class PersonalKeyComponent < BaseComponent
    attr_reader :code, :generated_at, :download_event_name

    def initialize(code:, generated_at: nil, download_event_name: 'IdV: download personal key')
      @code = code
      @generated_at = generated_at
      @download_event_name = download_event_name
    end

    def call
      tag.div(class: 'personal-key', data: { personal_key: '' }) do
        tag.div(class: 'personal-key-display') do
          safe_join([meta, code_display, code_actions])
        end
      end
    end

    private

    def meta
      tag.p(class: 'personal-key-display__meta') do
        t(
          'nds.personal_key.generated_on',
          date: I18n.l(generated_at || Time.zone.today, format: I18n.t('time.formats.event_date')),
        )
      end
    end

    def code_display
      separator = safe_join([' ', tag.span('-', aria: { hidden: true }), ' '])
      words = code.split('-').map { |word| tag.span(word, class: 'personal-key-display__word') }

      tag.div(class: 'personal-key-display__code') do
        tag.code do
          safe_join(
            [
              tag.span("#{t('forms.personal_key.confirmation_label')}: ", class: 'usa-sr-only'),
              safe_join(words, separator),
            ],
          )
        end
      end
    end

    def code_actions
      render NDS::CodeActionsComponent.new(
        copy_text: code,
        copied_message: t('nds.personal_key.copied'),
        download_file_name: 'personal_key.txt',
        download_event_name:,
      )
    end
  end
end
