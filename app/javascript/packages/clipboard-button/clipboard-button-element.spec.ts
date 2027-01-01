import sinon from 'sinon';
import { getByRole, fireEvent, waitFor } from '@testing-library/dom';
import userEvent from '@testing-library/user-event';
import { computeAccessibleDescription } from 'dom-accessibility-api';
import './clipboard-button-element';

describe('ClipboardButtonElement', () => {
  const sandbox = sinon.createSandbox();

  beforeEach(() => {
    sandbox.stub(navigator.clipboard, 'writeText').resolves();
  });

  function rejectClipboardWrites() {
    (navigator.clipboard.writeText as sinon.SinonStub).rejects(
      new Error('Write permission denied'),
    );
  }

  async function settleCopy() {
    await (navigator.clipboard.writeText as sinon.SinonStub).returnValues.at(-1)?.catch(() => {});
    await Promise.resolve();
  }

  afterEach(() => {
    sandbox.restore();
  });

  function createAndConnectElement({ clipboardText = '' } = {}) {
    const element = document.createElement('lg-clipboard-button');
    element.setAttribute('clipboard-text', clipboardText);
    element.setAttribute('tooltip-text', 'Copied!');
    element.innerHTML = '<button type="button" class="usa-button">Copy</button>';
    document.body.appendChild(element);
    return element;
  }

  it('copies text to clipboard when clicking its button', async () => {
    const clipboardText = 'example';
    const element = createAndConnectElement({ clipboardText });
    const button = getByRole(element, 'button');

    await userEvent.click(button);

    expect(navigator.clipboard.writeText).to.have.been.calledWith(clipboardText);
  });

  it('copies the latest clipboard attribute value after initialization', async () => {
    const clipboardText = 'example';
    const element = createAndConnectElement({ clipboardText });
    const changedClipbordText = 'example2';
    element.setAttribute('clipboard-text', changedClipbordText);

    const button = getByRole(element, 'button');

    await userEvent.click(button);

    expect(navigator.clipboard.writeText).to.have.been.calledWith(changedClipbordText);
  });

  it('shows a tooltip when activated, until blur', async () => {
    const element = createAndConnectElement();

    const button = getByRole(element, 'button');
    expect(computeAccessibleDescription(button)).to.be.empty();

    await userEvent.click(button);
    await settleCopy();
    expect(computeAccessibleDescription(button)).to.be.equal('Copied!');

    await userEvent.tab();
    expect(computeAccessibleDescription(button)).to.be.empty();
  });

  it('shows a tooltip when activated by click without focus (Safari), until mouseout', async () => {
    const element = createAndConnectElement();

    const button = getByRole(element, 'button');
    expect(computeAccessibleDescription(button)).to.be.empty();

    fireEvent.click(button);
    await waitFor(() => expect(computeAccessibleDescription(button)).to.be.equal('Copied!'));

    fireEvent.mouseOut(button);
    expect(computeAccessibleDescription(button)).to.be.empty();
  });

  it('does not show a tooltip when the copy fails', async () => {
    rejectClipboardWrites();
    const element = createAndConnectElement();
    const button = getByRole(element, 'button');

    await userEvent.click(button);
    await settleCopy();

    expect(computeAccessibleDescription(button)).to.be.empty();
  });

  context('with design system copy markup', () => {
    function createAndConnectNDSElement({ clipboardText = 'example' } = {}) {
      const element = document.createElement('lg-clipboard-button');
      element.setAttribute('clipboard-text', clipboardText);
      element.setAttribute('data-nds-copy', '');
      element.innerHTML = `
        <div class="usa-input-group--floating">
          <input class="usa-input" readonly value="${clipboardText}">
          <button type="button" class="usa-input__toggle" aria-label="Copy"></button>
        </div>
        <template data-copy-toast><div class="toast">Copied!</div></template>`;
      document.body.appendChild(element);
      return element;
    }

    afterEach(() => {
      document.body.innerHTML = '';
    });

    it('does not wrap its button in a tooltip', () => {
      const element = createAndConnectNDSElement();
      const button = getByRole(element, 'button');

      expect(button.parentElement!.classList.contains('usa-input-group--floating')).to.be.true();
      expect(element.querySelector('.usa-tooltip')).to.be.null();
    });

    it('copies text and shows a single confirmation toast', async () => {
      const element = createAndConnectNDSElement({ clipboardText: 'ABC' });
      const button = getByRole(element, 'button');

      await userEvent.click(button);
      await settleCopy();

      expect(navigator.clipboard.writeText).to.have.been.calledWith('ABC');
      expect(document.body.querySelectorAll(':scope > .toast')).to.have.lengthOf(1);
      expect(computeAccessibleDescription(button)).to.be.empty();

      await userEvent.click(button);
      await settleCopy();

      expect(document.body.querySelectorAll(':scope > .toast')).to.have.lengthOf(1);
    });

    function setCopyLabel(element: HTMLElement) {
      const button = element.querySelector('button')!;
      button.removeAttribute('aria-label');
      button.innerHTML = `
        <span class="clipboard-label">
          <span>Copy</span>
          <span data-copy-confirmation hidden>Copied</span>
        </span>`;
      return button;
    }

    it('shows no toast and keeps its label when the copy fails', async () => {
      rejectClipboardWrites();
      const element = createAndConnectNDSElement();
      const button = setCopyLabel(element);

      await userEvent.click(button);
      await settleCopy();

      expect(document.body.querySelector(':scope > .toast')).to.be.null();
      expect(element.hasAttribute('data-copied')).to.be.false();
      expect(getByRole(element, 'button', { name: 'Copy' })).to.exist();
    });

    it('shows its copied label until the confirmation toast dismisses', async () => {
      const element = createAndConnectNDSElement();
      const button = setCopyLabel(element);
      const clock = sandbox.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });

      fireEvent.click(button);
      await settleCopy();

      expect(getByRole(element, 'button', { name: 'Copied' })).to.exist();

      clock.tick(10000);

      expect(getByRole(element, 'button', { name: 'Copied' })).to.exist();

      document.body.querySelector(':scope > .toast')!.dispatchEvent(new Event('lg-toast:dismiss'));

      expect(element.hasAttribute('data-copied')).to.be.false();
      expect(getByRole(element, 'button', { name: 'Copy' })).to.exist();
    });

    it('briefly shows its copied label without a confirmation toast', async () => {
      const element = createAndConnectNDSElement();
      element.querySelector('template')!.remove();
      const button = setCopyLabel(element);
      const clock = sandbox.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });

      fireEvent.click(button);
      await settleCopy();

      expect(getByRole(element, 'button', { name: 'Copied' })).to.exist();

      clock.tick(2000);

      expect(getByRole(element, 'button', { name: 'Copy' })).to.exist();
    });
  });

  context('with nothing to copy', () => {
    it('does writes an empty string to the clipboard', async () => {
      const element = createAndConnectElement();
      const button = getByRole(element, 'button');

      await userEvent.click(button);

      expect(navigator.clipboard.writeText).to.have.been.calledWith('');
    });
  });
});
