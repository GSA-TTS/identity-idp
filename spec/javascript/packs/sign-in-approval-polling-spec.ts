import type { SinonStub } from 'sinon';
import { useSandbox } from '@18f/identity-test-helpers';
import {
  POLL_INTERVAL,
  waitForApproval,
} from '../../../app/javascript/packs/sign-in-approval-polling';

describe('sign-in-approval-polling', () => {
  const sandbox = useSandbox({ useFakeTimers: true });

  let form: HTMLFormElement;
  let fetch: SinonStub;

  beforeEach(() => {
    form = document.createElement('form');
    form.dataset.signInApprovalStatusUrl = '/status';
    sandbox.stub(form, 'submit');
    fetch = sandbox.stub(global, 'fetch');
  });

  it('waits while the server says to', async () => {
    fetch.resolves(new Response(null, { status: 202 }));

    waitForApproval(form);
    await sandbox.clock.tickAsync(POLL_INTERVAL * 3);

    expect(fetch).to.have.been.calledThrice();
    expect(form.submit).not.to.have.been.called();
  });

  it('submits the form once the phone has answered', async () => {
    fetch.onFirstCall().resolves(new Response(null, { status: 202 }));
    fetch.onSecondCall().resolves(new Response(null, { status: 200 }));

    waitForApproval(form);
    await sandbox.clock.tickAsync(POLL_INTERVAL * 3);

    expect(fetch).to.have.been.calledTwice();
    expect(form.submit).to.have.been.calledOnce();
  });

  it('keeps waiting after a request fails', async () => {
    fetch.onFirstCall().rejects(new TypeError('Failed to fetch'));
    fetch.onSecondCall().resolves(new Response(null, { status: 500 }));
    fetch.onThirdCall().resolves(new Response(null, { status: 200 }));

    waitForApproval(form);
    await sandbox.clock.tickAsync(POLL_INTERVAL * 2);
    expect(form.submit).not.to.have.been.called();

    await sandbox.clock.tickAsync(POLL_INTERVAL);
    expect(form.submit).to.have.been.calledOnce();
  });
});
