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

  context('while hovered or focused', () => {
    function openToast(attrs = 'data-show-delay="0" data-dismiss-after="3000"') {
      const toast = addToast(attrs);
      clock.tick(150);
      clock.next();
      expect(toast.dataset.open).to.equal('true');
      return toast;
    }

    it('pauses the automatic dismissal while hovered and resumes it on leave', () => {
      const toast = openToast();

      clock.tick(1000);
      toast.dispatchEvent(new MouseEvent('mouseenter'));
      clock.tick(10000);
      expect(toast.dataset.open).to.equal('true');

      toast.dispatchEvent(new MouseEvent('mouseleave'));
      clock.tick(1999);
      expect(toast.dataset.open).to.equal('true');

      clock.tick(1);
      expect(toast.dataset.open).to.equal('false');
    });

    it('pauses the automatic dismissal while focused and resumes it on blur', () => {
      const toast = openToast();
      toast.insertAdjacentHTML('beforeend', '<a href="#">One</a><a href="#">Two</a>');
      const [one, two] = toast.querySelectorAll('a');

      clock.tick(2500);
      one.focus();
      clock.tick(10000);
      expect(toast.dataset.open).to.equal('true');

      // Moving focus within the toast keeps it paused.
      two.focus();
      clock.tick(10000);
      expect(toast.dataset.open).to.equal('true');

      two.blur();
      clock.tick(499);
      expect(toast.dataset.open).to.equal('true');

      clock.tick(1);
      expect(toast.dataset.open).to.equal('false');
    });

    it('stays paused until both the pointer and focus leave', () => {
      const toast = openToast();
      toast.insertAdjacentHTML('beforeend', '<a href="#">Link</a>');
      const link = toast.querySelector('a')!;

      toast.dispatchEvent(new MouseEvent('mouseenter'));
      link.focus();
      toast.dispatchEvent(new MouseEvent('mouseleave'));
      clock.tick(10000);
      expect(toast.dataset.open).to.equal('true');

      link.blur();
      clock.tick(3000);
      expect(toast.dataset.open).to.equal('false');
    });

    it('starts paused when hovered before it opens', () => {
      const toast = addToast('data-show-delay="500" data-dismiss-after="3000"');

      toast.dispatchEvent(new MouseEvent('mouseenter'));
      clock.tick(500);
      clock.next();
      expect(toast.dataset.open).to.equal('true');
      clock.tick(10000);
      expect(toast.dataset.open).to.equal('true');

      toast.dispatchEvent(new MouseEvent('mouseleave'));
      clock.tick(3000);
      expect(toast.dataset.open).to.equal('false');
    });

    it('does not schedule a dismissal on leave when dismiss_after <= 0', () => {
      const toast = openToast('data-show-delay="0" data-dismiss-after="0"');

      toast.dispatchEvent(new MouseEvent('mouseenter'));
      toast.dispatchEvent(new MouseEvent('mouseleave'));
      clock.tick(100000);
      expect(toast.dataset.open).to.equal('true');
    });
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
