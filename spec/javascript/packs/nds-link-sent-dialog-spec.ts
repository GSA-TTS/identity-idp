import sinon from 'sinon';
import { useDefineProperty } from '@18f/identity-test-helpers';
import { initialize } from '../../../app/javascript/packs/nds-link-sent-dialog';

describe('nds-link-sent-dialog', () => {
  const defineProperty = useDefineProperty();

  beforeEach(() => {
    // JSDOM does not implement HTMLDialogElement methods; stub the parts the pack uses.
    defineProperty(HTMLDialogElement.prototype, 'open', {
      get() {
        return this.hasAttribute('open');
      },
    });
    defineProperty(HTMLDialogElement.prototype, 'showModal', {
      value(this: HTMLDialogElement) {
        if (this.open) {
          throw new DOMException('InvalidStateError');
        }
        this.setAttribute('open', '');
      },
      configurable: true,
    });
    defineProperty(HTMLDialogElement.prototype, 'show', {
      value(this: HTMLDialogElement) {
        this.setAttribute('open', '');
      },
      configurable: true,
    });
    defineProperty(HTMLDialogElement.prototype, 'close', {
      value(this: HTMLDialogElement) {
        this.removeAttribute('open');
      },
      configurable: true,
    });
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  const buildPage = () => {
    document.body.innerHTML = `
      <dialog id="link-sent-dialog" class="modal is-open" open data-nds-link-sent-dialog>
        <h1>Your phone is connected</h1>
      </dialog>
    `;
    return document.querySelector<HTMLDialogElement>('dialog')!;
  };

  it('reopens the rendered-open dialog as a modal and focuses it', () => {
    const dialog = buildPage();
    const close = sinon.spy(dialog, 'close');
    const showModal = sinon.spy(dialog, 'showModal');
    const focus = sinon.fake();
    defineProperty(dialog, 'focus', { value: focus, configurable: true });

    initialize();

    expect(close).to.have.been.calledBefore(showModal);
    expect(showModal).to.have.been.calledOnce();
    expect(focus).to.have.been.calledOnce();
    expect(dialog.open).to.be.true();
  });

  it('keeps the dialog open on Escape', () => {
    const dialog = buildPage();
    initialize();

    const event = new Event('cancel', { cancelable: true });
    dialog.dispatchEvent(event);

    expect(event.defaultPrevented).to.be.true();
  });

  it('shows the dialog again if the browser closes it anyway', () => {
    const dialog = buildPage();
    initialize();
    const show = sinon.spy(dialog, 'show');

    dialog.close();
    dialog.dispatchEvent(new Event('close'));

    expect(show).to.have.been.calledOnce();
    expect(dialog.open).to.be.true();
  });

  it('does not reopen a dialog that is still open', () => {
    const dialog = buildPage();
    initialize();
    const show = sinon.spy(dialog, 'show');

    dialog.dispatchEvent(new Event('close'));

    expect(show).not.to.have.been.called();
  });

  it('does nothing without the dialog', () => {
    expect(() => initialize()).not.to.throw();
  });
});
