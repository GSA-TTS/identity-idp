import { useSandbox } from '@18f/identity-test-helpers';
import {
  WaitPagePoll,
  WAIT_PAGE_POLL_HEADER,
  initialize,
} from '../../../app/javascript/packs/wait-page-poll';

describe('WaitPagePoll', () => {
  const sandbox = useSandbox({ useFakeTimers: true });

  const URL = 'https://example.test/verify/verify_info';
  const STILL_WAITING = () =>
    new Response('<div data-wait-page-poll></div>', {
      status: 200,
      headers: { 'Content-Type': 'text/html' },
    });
  const READY = () =>
    new Response(JSON.stringify({ ready: true }), {
      status: 200,
      headers: { 'Content-Type': 'application/json' },
    });

  function createPoll() {
    const reload = sandbox.stub();
    const poll = new WaitPagePoll({ pollIntervalMs: 15000, url: URL, reload });
    return { poll, reload };
  }

  async function tick(ms: number) {
    await sandbox.clock.tickAsync(ms);
  }

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('does not request anything before the interval passes', async () => {
    const fetch = sandbox.stub(window, 'fetch').resolves(STILL_WAITING());
    const { poll } = createPoll();

    poll.start();
    await tick(14999);

    expect(fetch).not.to.have.been.called();
    poll.stop();
  });

  it('re-requests the page in the background with the poll header', async () => {
    const fetch = sandbox.stub(window, 'fetch').resolves(STILL_WAITING());
    const { poll, reload } = createPoll();

    poll.start();
    await tick(15000);

    expect(fetch).to.have.been.calledOnceWith(URL, {
      credentials: 'same-origin',
      redirect: 'manual',
      headers: { [WAIT_PAGE_POLL_HEADER]: '1' },
    });
    expect(reload).not.to.have.been.called();
    poll.stop();
  });

  it('keeps waiting without changing the page while the result is pending', async () => {
    document.body.innerHTML = '<h1 tabindex="-1">Waiting</h1>';
    const heading = document.querySelector('h1')!;
    heading.focus();
    const fetch = sandbox.stub(window, 'fetch').callsFake(() => Promise.resolve(STILL_WAITING()));
    const { poll, reload } = createPoll();

    poll.start();
    await tick(15000 * 3);

    expect(fetch).to.have.callCount(3);
    expect(reload).not.to.have.been.called();
    expect(document.activeElement).to.equal(heading);
    poll.stop();
  });

  it('reloads once when the server says the result is ready', async () => {
    const fetch = sandbox.stub(window, 'fetch');
    fetch.onFirstCall().resolves(STILL_WAITING());
    fetch.onSecondCall().resolves(READY());
    const { poll, reload } = createPoll();

    poll.start();
    await tick(15000 * 4);

    expect(fetch).to.have.been.calledTwice();
    expect(reload).to.have.been.calledOnce();
  });

  it('reloads when the server redirects elsewhere', async () => {
    const redirect = Response.error();
    sandbox.stub(redirect, 'type').get(() => 'opaqueredirect');
    sandbox.stub(window, 'fetch').resolves(redirect);
    const { poll, reload } = createPoll();

    poll.start();
    await tick(15000);

    expect(reload).to.have.been.calledOnce();
  });

  it('reloads when the server returns a page other than the wait page', async () => {
    sandbox
      .stub(window, 'fetch')
      .resolves(new Response('<h1>Next</h1>', { headers: { 'Content-Type': 'text/html' } }));
    const { poll, reload } = createPoll();

    poll.start();
    await tick(15000);

    expect(reload).to.have.been.calledOnce();
  });

  it('reloads on a server error so the user sees it', async () => {
    sandbox.stub(window, 'fetch').resolves(new Response('error', { status: 500 }));
    const { poll, reload } = createPoll();

    poll.start();
    await tick(15000);

    expect(reload).to.have.been.calledOnce();
  });

  it('tries again on the next interval when the network fails', async () => {
    const fetch = sandbox.stub(window, 'fetch');
    fetch.onFirstCall().rejects(new TypeError('Failed to fetch'));
    fetch.onSecondCall().resolves(READY());
    const { poll, reload } = createPoll();

    poll.start();
    await tick(15000 * 2);

    expect(fetch).to.have.been.calledTwice();
    expect(reload).to.have.been.calledOnce();
  });

  it('does not reload for JSON that is not ready', async () => {
    sandbox.stub(window, 'fetch').callsFake(() =>
      Promise.resolve(
        new Response(JSON.stringify({ ready: false }), {
          headers: { 'Content-Type': 'application/json' },
        }),
      ),
    );
    const { poll, reload } = createPoll();

    poll.start();
    await tick(15000);

    expect(reload).not.to.have.been.called();
    poll.stop();
  });

  describe('initialize', () => {
    it('does nothing without a wait page marker', async () => {
      const fetch = sandbox.stub(window, 'fetch');

      initialize();
      await tick(60000);

      expect(fetch).not.to.have.been.called();
    });

    it('starts polling at the interval from the page', async () => {
      document.body.innerHTML = '<div data-wait-page-poll data-poll-interval-ms="7000"></div>';
      const fetch = sandbox.stub(window, 'fetch').callsFake(() => Promise.resolve(STILL_WAITING()));

      initialize();
      await tick(6999);
      expect(fetch).not.to.have.been.called();
      await tick(1);

      expect(fetch).to.have.been.calledOnce();
    });
  });
});
