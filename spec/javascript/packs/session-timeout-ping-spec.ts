import { useSandbox } from '@18f/identity-test-helpers';

describe('session-timeout-ping', () => {
  const sandbox = useSandbox({ useFakeTimers: true });

  it('keeps checking the session after a failed request', async () => {
    document.body.innerHTML = `
      <div
        id="session-timeout-cntnr"
        data-start="1"
        data-frequency="2"
        data-warning="60"
        data-sessions-url="/api/internal/sessions"
      ></div>
      <lg-modal class="session-timeout-modal">
        <button id="session-keepalive-btn">Stay signed in</button>
      </lg-modal>
    `;
    const show = sandbox.stub();
    document.querySelector('lg-modal')!.show = show;
    sandbox
      .stub(global, 'fetch')
      .onFirstCall()
      .rejects(new TypeError('Failed to fetch'))
      .onSecondCall()
      .callsFake(() =>
        Promise.resolve(
          new Response(
            JSON.stringify({ live: true, timeout: new Date(Date.now() + 30_000).toISOString() }),
          ),
        ),
      );

    await import('../../../app/javascript/packs/session-timeout-ping');

    await sandbox.clock.tickAsync(1000);
    expect(global.fetch).to.have.been.calledOnce();
    expect(show).not.to.have.been.called();

    await sandbox.clock.tickAsync(2000);
    expect(global.fetch).to.have.been.calledTwice();
    expect(show).to.have.been.calledOnce();
  });
});
