import { resetCopyFeedback, showCopyFeedback, tooltip } from '@18f/identity-design-system';

class ClipboardButtonElement extends HTMLElement {
  button: HTMLButtonElement;

  toast?: HTMLElement;

  connectedCallback() {
    this.button = this.querySelector('button')!;

    if (this.isNDSCopy) {
      this.button.addEventListener('click', () => this.handleNDSClick());
      this.querySelector('input, textarea')?.addEventListener('copy', (event) =>
        this.handleNDSCopy(event as ClipboardEvent),
      );
      return;
    }

    this.setUpTooltip();
    this.button.addEventListener('click', () => this.handleClick());
  }

  /**
   * Whether the element uses the design system copy markup (`data-nds-copy`), where the button is
   * an input's trailing action and confirmation is shown as a toast instead of a tooltip.
   */
  get isNDSCopy(): boolean {
    return this.hasAttribute('data-nds-copy');
  }

  /**
   * Returns the text to be copied to the clipboard.
   */
  get clipboardText(): string {
    return this.getAttribute('clipboard-text')!;
  }

  /**
   * Returns the text to be shown in the confirmation tooltip.
   */
  get tooltipText(): string {
    return this.getAttribute('tooltip-text')!;
  }

  /**
   * Initializes the tooltip element.
   */
  setUpTooltip() {
    const { tooltipBody } = tooltip.setup(this.button);

    // A default USWDS tooltip will always be visible when the trigger has focus. The clipboard
    // button only shows the tooltip once activated. To ensure the tooltip content is read when
    // made visible, change its contents to a live region.
    tooltipBody.setAttribute('aria-live', 'polite');
  }

  /**
   * Handles behaviors associated with clicking the button.
   */
  async handleClick() {
    if (await this.writeToClipboard()) {
      this.showTooltip();
    }
  }

  /**
   * Handles clicks for the design system copy markup: copies, swaps the button label for its
   * `[data-copy-confirmation]` label, then shows the confirmation toast from the element's
   * `template[data-copy-toast]`, replacing one that is still showing. With a toast, the label
   * reverts when the toast dismisses, so both end together. Nothing is confirmed if the copy fails.
   */
  async handleNDSClick() {
    if (!(await this.writeToClipboard())) {
      return;
    }

    const template = this.querySelector<HTMLTemplateElement>('template[data-copy-toast]');
    const toast = template?.content.firstElementChild?.cloneNode(true);
    if (!(toast instanceof HTMLElement)) {
      showCopyFeedback(this);
      return;
    }

    showCopyFeedback(this, { resetAfter: 0 });
    this.toast?.remove();
    this.toast = toast;
    toast.addEventListener('lg-toast:dismiss', () => resetCopyFeedback(this), { once: true });
    document.body.append(toast);
  }

  /**
   * Copies a manual selection of the readout without the spaces that group it for reading.
   */
  handleNDSCopy(event: ClipboardEvent) {
    const input = event.currentTarget as HTMLInputElement | HTMLTextAreaElement;
    const selection = input.value.slice(input.selectionStart ?? 0, input.selectionEnd ?? 0);
    if (!selection || !event.clipboardData) {
      return;
    }

    event.preventDefault();
    event.clipboardData.setData('text/plain', selection.replace(/\s+/g, ''));
  }

  /**
   * Writes the element's clipboard text to the clipboard, resolving to whether it succeeded.
   */
  async writeToClipboard(): Promise<boolean> {
    try {
      await navigator.clipboard.writeText(this.clipboardText);
      return true;
    } catch {
      return false;
    }
  }

  /**
   * Displays confirmation tooltip and binds event to dismiss tooltip on next blur.
   */
  showTooltip() {
    const { trigger, body } = tooltip.getTooltipElements(this.button);
    body.textContent = this.tooltipText;
    tooltip.show(body, trigger, 'top');

    function hideTooltip() {
      body.textContent = '';
      tooltip.hide(body);
    }

    // In most browsers, clicking the button will focus it, and the tooltip should remain visible
    // until the user moves away. In Safari, clicking a button does not give it focus (by design),
    // so the tooltip sould remain visible as long as the user's cursor remains over the button.
    //
    // See: https://developer.mozilla.org/en-US/docs/Web/HTML/Element/button#clicking_and_focus
    if (document.activeElement === this.button) {
      this.button.addEventListener('blur', hideTooltip, { once: true });
    } else {
      this.button.addEventListener('mouseout', hideTooltip, { once: true });
    }
  }
}

declare global {
  interface HTMLElementTagNameMap {
    'lg-clipboard-button': ClipboardButtonElement;
  }
}

if (!customElements.get('lg-clipboard-button')) {
  customElements.define('lg-clipboard-button', ClipboardButtonElement);
}

export default ClipboardButtonElement;
