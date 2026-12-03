# frozen_string_literal: true

# NDS modal. Renders the design system's documented modal markup inside the
# shared lg-modal wrapper (so the same JS drives it):
#   dialog.modal[aria-labelledby][autofocus] > .modal__body >
#     .modal__heading (h2.modal__title + the DS icon-only Secondary
#     .modal__close[data-close-modal]) + .modal__content (p.modal__description,
#     body, .modal__actions)
# The media variant follows the DS media modal (close first, then
# .modal__media-scroll > .modal__media + .modal__body-inner). Instantiated by
# ModalComponent when a render resolves to the NDS bucket; call sites always use
# ModalComponent directly. A standalone component (no legacy ModalComponent
# inheritance, so the legacy modal stylesheet never loads in the NDS bucket);
# it reuses only the lg-modal script.
class NDSModalComponent < BaseComponent
  renders_one :trigger
  renders_one :media
  renders_one :title
  renders_one :description
  renders_one :footer

  attr_reader :dismissible, :wide, :dialog_class, :tag_options
  attr_writer :unique_id

  # The lg-modal custom element, shared with the legacy modal (webpack keys
  # entries by basename, so a same-named NDS sidecar would collide).
  def self.scripts
    ::ModalComponent.scripts
  end

  def initialize(dismissible: true, wide: false, dialog_class: nil, **tag_options)
    @dismissible = dismissible
    @wide = wide
    @dialog_class = dialog_class
    @tag_options = tag_options
  end

  # Match ModalComponent's ids, so block-content sites that set
  # label_id/description_id on their own heading/description stay wired.
  def label_id
    "modal-label-#{unique_id}"
  end

  def description_id
    "modal-description-#{unique_id}"
  end

  def dialog_id
    tag_options[:id].presence || "modal-#{unique_id}"
  end

  def title_id
    "#{dialog_id}-title"
  end

  def nds_description_id
    "#{dialog_id}-description"
  end

  def nds_css_class
    ['modal', ('modal--wide' if wide), *dialog_class].compact
  end

  # The DS helpers/modal-close.html button (default size, so the icon-only
  # circle is 44px as in Figma).
  def close_button
    tag.button(
      type: 'button',
      class: 'usa-button usa-button--secondary usa-button--icon-only modal__close',
      data: { close_modal: '' },
      aria: { label: t('doc_auth.buttons.close') },
    ) { render NDS::IconComponent.new(icon: :close, size: 20) }
  end

  def content_section
    body = content
    return if !description? && body.blank? && !footer?

    tag.div(class: 'modal__content') do
      safe_join(
        [
          (tag.p(description, id: nds_description_id, class: 'modal__description') if description?),
          body,
          (tag.div(footer, class: 'modal__actions') if footer?),
        ].compact,
      )
    end
  end

  def body_css_class
    ['modal__body', ('modal__body--media' if media?)].compact
  end

  def nds_dialog_aria
    {
      # Fall back to the legacy label_id/description_id so block-content sites
      # (which set those ids on their own heading/description) stay labelled and
      # described without title/description slots, matching legacy a11y.
      labelledby: (title? ? title_id : label_id),
      describedby: (description? ? nds_description_id : description_id),
    }.compact
  end
end
