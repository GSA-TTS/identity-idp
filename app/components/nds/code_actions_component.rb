# frozen_string_literal: true

module NDS
  # Renders the design system's code actions row (`.code-actions`): Copy,
  # Download and Print buttons for a code shown above it (personal key, backup
  # codes). Copy uses `copy_text`, briefly relabels itself "Copied" and shows a
  # `copied_message` toast; Download saves `download_text` (defaults to `copy_text`)
  # as `download_file_name`.
  class CodeActionsComponent < BaseComponent
    attr_reader :copy_text,
                :copied_message,
                :download_text,
                :download_file_name,
                :download_event_name

    def initialize(
      copy_text:,
      copied_message:,
      download_file_name:,
      download_event_name:,
      download_text: nil
    )
      @copy_text = copy_text
      @copied_message = copied_message
      @download_text = download_text || copy_text
      @download_file_name = download_file_name
      @download_event_name = download_event_name
    end

    def call
      safe_join(
        [
          tag.div(class: 'code-actions') do
            tag.div(class: 'code-actions__list') do
              safe_join([copy_button, download_button, print_button])
            end
          end,
          helpers.javascript_packs_tag_once(
            'clipboard_button_component',
            'print_button_component',
            preload_links_header: false,
          ),
        ],
      )
    end

    private

    def copy_button
      content_tag(:'lg-clipboard-button', 'clipboard-text': copy_text, data: { nds_copy: '' }) do
        safe_join(
          [
            action_button(icon: :copy, label: copy_label, type: :button),
            tag.template(data: { copy_toast: '' }) do
              render NDS::ToastComponent.new(message: copied_message, show_delay: 0)
            end,
          ],
        )
      end
    end

    def copy_label
      tag.span(class: 'clipboard-label') do
        safe_join(
          [
            tag.span(t('components.clipboard_button.label')),
            tag.span(
              t('nds.clipboard_button.copied'), data: { copy_confirmation: '' },
                                                hidden: true
            ),
          ],
        )
      end
    end

    def download_button
      render ClickObserverComponent.new(event_name: download_event_name) do
        action_button(
          icon: :download,
          label: tag.span(t('components.download_button.label')),
          url: "data:text/plain;charset=utf-8,#{ERB::Util.url_encode(download_text)}",
          download: download_file_name,
        )
      end
    end

    def print_button
      content_tag(
        :'lg-print-button',
        action_button(
          icon: :print,
          label: tag.span(t('components.print_button.label')),
          type: :button,
        ),
      )
    end

    def action_button(icon:, label:, **options)
      render ButtonComponent.new(variant: :tertiary, size: :md, **options) do
        safe_join([render(NDS::IconComponent.new(icon:, size: 20)), label])
      end
    end
  end
end
