import sinon from 'sinon';
import './toast-element';

describe('NDS ToastElement', () => {
  let clock: sinon.SinonFakeTimers;

  beforeEach(() => {
    clock = sinon.useFakeTimers();
  });

  afterEach(() => {
    clock.restore();
    document.body.innerHTML = '';
  });

  function addToast(attrs = '') {
    document.body.insertAdjacentHTML(
      'beforeend',
      `<lg-toast class="toast" data-open="false" ${attrs}>
         <div class="toast__announcement" data-nds-toast-announcement>
           <span class="toast__icon"></span>
           <p class="toast__text">Saved</p>
         </div>
       </lg-toast>`,
    );
    return document.querySelector('lg-toast') as HTMLElementTagNameMap['lg-toast'];
  }

  it('marks the announcement live while it is empty, then adds the message when it opens', () => {
    const toast = addToast('data-show-delay="500" data-dismiss-after="3000"');
    expect(toast.dataset.open).to.equal('false');
    const announcement = toast.querySelector('[data-nds-toast-announcement]')!;
    expect(announcement.getAttribute('role')).to.equal('status');
    expect(announcement.getAttribute('aria-live')).to.equal('polite');
    expect(announcement.textContent!.trim()).to.equal('');

    clock.tick(500);
    clock.next();

    expect(toast.dataset.open).to.equal('true');
    expect(announcement.querySelector('.toast__text')!.textContent).to.equal('Saved');
    expect(announcement.querySelector('.toast__icon')).to.exist();
  });

  it('gives a screen reader time to register the region when there is no show delay', () => {
    const toast = addToast('data-show-delay="0" data-dismiss-after="3000"');

    clock.tick(149);
    expect(toast.dataset.open).to.equal('false');
    expect(toast.textContent!.trim()).to.equal('');

    clock.tick(1);
    clock.next();
    expect(toast.dataset.open).to.equal('true');
    expect(toast.textContent!.trim()).to.equal('Saved');
  });

  it('auto-dismisses after dismiss_after (reduced-motion removes immediately)', () => {
    sinon.stub(window, 'matchMedia').returns({ matches: true } as MediaQueryList);
    const toast = addToast('data-show-delay="500" data-dismiss-after="3000"');

    clock.tick(500);
    clock.next();
    expect(toast.dataset.open).to.equal('true');

    clock.tick(3000);
    expect(toast.dataset.open).to.equal('false');
    expect(document.querySelector('lg-toast')).to.be.null();
    (window.matchMedia as sinon.SinonStub).restore();
  });

  it('announces when it starts dismissing', () => {
    const toast = addToast('data-show-delay="0" data-dismiss-after="3000"');
    const onDismiss = sinon.spy();
    toast.addEventListener('lg-toast:dismiss', onDismiss);

    clock.tick(150);
    clock.next();
    clock.tick(2999);
    expect(onDismiss).not.to.have.been.called();

    clock.tick(1);
    expect(onDismiss).to.have.been.calledOnce();
    expect(toast.dataset.open).to.equal('false');
  });

  it('dismisses on click', () => {
    sinon.stub(window, 'matchMedia').returns({ matches: true } as MediaQueryList);
    const toast = addToast('data-show-delay="0" data-dismiss-after="0"');
    clock.tick(150);
    clock.next();

    toast.dispatchEvent(new MouseEvent('click'));
    expect(document.querySelector('lg-toast')).to.be.null();
    (window.matchMedia as sinon.SinonStub).restore();
  });

  it('does not auto-dismiss when dismiss_after <= 0', () => {
    const toast = addToast('data-show-delay="0" data-dismiss-after="0"');
    clock.tick(150);
    clock.next();
    expect(toast.dataset.open).to.equal('true');

    clock.tick(100000);
    expect(toast.dataset.open).to.equal('true');
    expect(document.querySelector('lg-toast')).to.not.be.null();
  });
});
