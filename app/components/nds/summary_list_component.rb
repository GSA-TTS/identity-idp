# frozen_string_literal: true

module NDS
  # The design system's summary list (`.nds-summary`): a read-only review of
  # labeled values in an elevated card, one row per field. A row's content is
  # its value; `edit_url:` adds a medium tertiary Edit action, labeled for
  # screen readers by `edit_label:`, and `edit_event:` logs clicks on it. An
  # optional footer (e.g. consent and actions) renders inside the card below them.
  # Pass `elevated: false` for a flat, bordered card when the list already sits
  # inside another surface, such as an accordion.
  #
  #   render NDS::SummaryListComponent.new do |list|
  #     list.with_row(label: 'First name') { 'Jane' }
  #     list.with_row(label: 'Address', edit_url: url, edit_label: 'Update address') { … }
  #   end
  class SummaryListComponent < BaseComponent
    class RowComponent < BaseComponent
      attr_reader :label, :edit_url, :edit_label, :edit_event

      def initialize(label:, edit_url: nil, edit_label: nil, edit_event: nil)
        @label = label
        @edit_url = edit_url
        @edit_label = edit_label
        @edit_event = edit_event
      end

      def call = content
    end

    renders_many :rows, RowComponent
    renders_one :footer

    attr_reader :elevated, :tag_options

    def initialize(elevated: true, **tag_options)
      @elevated = elevated
      @tag_options = tag_options
    end

    def call
      render NDS::CardComponent.new(
        **tag_options,
        class: [('card--elevated' if elevated), *tag_options[:class]].compact,
      ) do
        if footer?
          render(NDS::StackComponent.new(align: :stretch, gap: 24)) do
            safe_join([list, footer])
          end
        else
          list
        end
      end
    end

    private

    def list
      tag.dl(class: 'nds-summary') do
        safe_join(rows.map { |row| row_markup(row) })
      end
    end

    # A <dl> may hold only <dt>/<dd> groups, each optionally wrapped in one <div>, so the label,
    # value and Edit action are direct children of the row. The action is a second <dd> for the
    # term, as in GOV.UK's summary list.
    def row_markup(row)
      tag.div(class: 'nds-summary__row') do
        safe_join(
          [
            tag.dt(row.label, class: 'nds-summary__label'),
            tag.dd(row.to_s, class: 'nds-summary__value'),
            (edit_action(row) if row.edit_url),
          ].compact,
        )
      end
    end

    def edit_action(row)
      button = render ButtonComponent.new(
        url: row.edit_url,
        variant: :tertiary,
        size: :md,
        'aria-label': row.edit_label,
      ).with_content(t('forms.buttons.edit'))

      if row.edit_event
        button = render ClickObserverComponent.new(event_name: row.edit_event)
          .with_content(button)
      end

      tag.dd(button, class: 'nds-summary__action')
    end
  end
end
