# frozen_string_literal: true

module NDS
  # Net-new NDS official government banner. Renders only in the NDS layout via
  # NDS::PageChromeComponent. Emits the design system's
  # helpers/official-banner.html markup: the flag, text and an info-16
  # icon-only `.official-banner__how` button (aria-label "Here's how you know")
  # that opens the explainer, a DS header-bar modal
  # (dialog.modal.modal--header-bar.official-banner-modal) rendered through
  # ModalComponent.
  class OfficialBannerComponent < BaseComponent
    DIALOG_ID = 'official-banner-modal'

    def dialog_id
      DIALOG_ID
    end

    def show_test_notice?
      FeatureManagement.show_no_pii_banner?
    end
  end
end
