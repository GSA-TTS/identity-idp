class MaskedTextToggle {
  elements: {
    toggle: HTMLInputElement;
    texts: NodeListOf<HTMLElement>;
  };

  constructor(toggle: HTMLInputElement) {
    this.elements = {
      toggle,
      texts: document.querySelectorAll<HTMLElement>(
        `#${toggle.getAttribute('aria-controls')} .masked-text__text`,
      ),
    };
  }

  bind() {
    this.elements.toggle.addEventListener('change', () => this.toggleTextVisibility());
    this.toggleTextVisibility();
  }

  toggleTextVisibility() {
    const { toggle, texts } = this.elements;
    const isMasked = !toggle.checked;
    texts.forEach((text) => {
      text.classList.toggle('display-none', text.dataset.masked !== isMasked.toString());
    });
  }
}

export default MaskedTextToggle;
