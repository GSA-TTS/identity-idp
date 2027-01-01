import sinon from 'sinon';
import quibble from 'quibble';
import { screen, waitFor } from '@testing-library/dom';
import userEvent from '@testing-library/user-event';
import { useDefineProperty } from '@18f/identity-test-helpers';

describe('PasskeySignInElement', () => {
  const defineProperty = useDefineProperty();
  const verifyWebauthnDevice = sinon.stub();
  const trackError = sinon.stub();

  const result = {
    credentialId: 'mock-id',
    authenticatorData: 'mock-data',
    clientDataJSON: 'mock-json',
    signature: 'mock-signature',
  };

  before(async () => {
    quibble('./verify-webauthn-device', verifyWebauthnDevice);
    quibble('@18f/identity-analytics', { trackError });
    await import('./passkey-sign-in-element');
  });

  beforeEach(() => {
    verifyWebauthnDevice.reset();
    trackError.reset();
  });

  after(() => {
    quibble.reset();
  });

  function stubPublicKeyCredential(value: Partial<typeof PublicKeyCredential> | undefined) {
    defineProperty(window, 'PublicKeyCredential', { configurable: true, value });
  }

  function createElement({ prfSalt }: { prfSalt?: string } = {}) {
    document.body.innerHTML = `
      <lg-passkey-sign-in data-user-challenge="[1,2,3]"${
        prfSalt ? ` data-prf-salt="${prfSalt}"` : ''
      }>
        <form>
          <input type="hidden" name="credential_id" value="">
          <input type="hidden" name="authenticator_data" value="">
          <input type="hidden" name="signature" value="">
          <input type="hidden" name="client_data_json" value="">
          <input type="hidden" name="webauthn_error" value="">
          ${prfSalt ? '<input type="hidden" name="prf_output" value="">' : ''}
          <button type="button" class="passkey-sign-in__button" aria-describedby="hint" hidden>Sign in with a passkey</button>
          <p id="hint" class="passkey-sign-in__hint" hidden>Uses face or touch unlock</p>
        </form>
      </lg-passkey-sign-in>
    `;
    const element = document.querySelector('lg-passkey-sign-in')!;
    const form = document.querySelector('form')!;
    sinon.stub(form, 'submit');
    return { element, form };
  }

  const getFormValues = (form: HTMLFormElement) =>
    Object.fromEntries(
      Array.from(form.querySelectorAll('input')).map((input) => [input.name, input.value]),
    );

  context('when the browser does not support WebAuthn', () => {
    beforeEach(() => {
      stubPublicKeyCredential(undefined);
    });

    it('keeps the button hidden and does not request a passkey', async () => {
      const { form } = createElement();
      await Promise.resolve();

      expect(form.querySelector('button')!.hidden).to.be.true();
      expect(form.querySelector<HTMLElement>('.passkey-sign-in__hint')!.hidden).to.be.true();
      expect(verifyWebauthnDevice).not.to.have.been.called();
    });
  });

  context('when the browser supports WebAuthn without passkey autofill', () => {
    beforeEach(() => {
      stubPublicKeyCredential({});
    });

    it('shows the button without requesting a passkey', async () => {
      createElement();

      await waitFor(() => expect(screen.getByRole('button').hidden).to.be.false());
      expect(screen.getByRole('button', { description: 'Uses face or touch unlock' })).to.exist();
      expect(verifyWebauthnDevice).not.to.have.been.called();
    });

    it('submits the assertion after the button is clicked', async () => {
      verifyWebauthnDevice.resolves(result);
      const { form } = createElement();

      await userEvent.click(await screen.findByRole('button'));

      await waitFor(() => expect(form.submit).to.have.been.calledOnce());
      expect(verifyWebauthnDevice).to.have.been.calledOnceWith(
        sinon.match({
          userChallenge: '[1,2,3]',
          credentials: [],
          userVerification: 'required',
          mediation: undefined,
        }),
      );
      expect(getFormValues(form)).to.deep.equal({
        credential_id: 'mock-id',
        authenticator_data: 'mock-data',
        client_data_json: 'mock-json',
        signature: 'mock-signature',
        webauthn_error: '',
      });
    });

    it('asks for the PRF result and submits it when given a salt', async () => {
      verifyWebauthnDevice.resolves({ ...result, prfOutput: 'mock-prf' });
      const { form } = createElement({ prfSalt: 'mock-salt' });

      await userEvent.click(await screen.findByRole('button'));

      await waitFor(() => expect(form.submit).to.have.been.calledOnce());
      expect(verifyWebauthnDevice).to.have.been.calledOnceWith(
        sinon.match({ prfSalt: 'mock-salt', userVerification: 'required' }),
      );
      expect(getFormValues(form)).to.include({ prf_output: 'mock-prf' });
    });

    it('does nothing if the user dismisses the passkey dialog', async () => {
      verifyWebauthnDevice.rejects(new DOMException('', 'NotAllowedError'));
      const { form } = createElement();

      await userEvent.click(await screen.findByRole('button'));

      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledOnce());
      await Promise.resolve();
      expect(form.submit).not.to.have.been.called();
      expect(trackError).not.to.have.been.called();
    });

    it('submits and tracks an unexpected error', async () => {
      const error = new DOMException('', 'SecurityError');
      verifyWebauthnDevice.rejects(error);
      const { form } = createElement();

      await userEvent.click(await screen.findByRole('button'));

      await waitFor(() => expect(form.submit).to.have.been.calledOnce());
      expect(trackError).to.have.been.calledOnceWith(error, { errorId: 'passkeySignIn' });
      expect(getFormValues(form)).to.deep.equal({
        credential_id: '',
        authenticator_data: '',
        client_data_json: '',
        signature: '',
        webauthn_error: 'SecurityError',
      });
    });
  });

  context('when the browser reports client capabilities', () => {
    it('requests a passkey through autofill if conditional get is supported', async () => {
      stubPublicKeyCredential({
        getClientCapabilities: () => Promise.resolve({ conditionalGet: true }),
        isConditionalMediationAvailable: () => Promise.resolve(false),
      });
      verifyWebauthnDevice.returns(new Promise(() => {}));
      createElement();

      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledOnce());
      expect(verifyWebauthnDevice).to.have.been.calledWith(
        sinon.match({ mediation: 'conditional' }),
      );
    });

    it('does not request a passkey through autofill if conditional get is unsupported', async () => {
      stubPublicKeyCredential({
        getClientCapabilities: () => Promise.resolve({ conditionalGet: false }),
        isConditionalMediationAvailable: () => Promise.resolve(true),
      });
      createElement();

      await waitFor(() => expect(screen.getByRole('button').hidden).to.be.false());
      await new Promise((resolve) => setTimeout(resolve, 0));
      expect(verifyWebauthnDevice).not.to.have.been.called();
    });

    it('falls back to the older check if conditional get is not reported', async () => {
      stubPublicKeyCredential({
        getClientCapabilities: () => Promise.resolve({}),
        isConditionalMediationAvailable: () => Promise.resolve(true),
      });
      verifyWebauthnDevice.returns(new Promise(() => {}));
      createElement();

      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledOnce());
    });
  });

  context('when the browser supports passkey autofill', () => {
    beforeEach(() => {
      stubPublicKeyCredential({ isConditionalMediationAvailable: () => Promise.resolve(true) });
    });

    it('requests a passkey through autofill as soon as it is connected', async () => {
      verifyWebauthnDevice.returns(new Promise(() => {}));
      const { form } = createElement();

      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledOnce());
      expect(verifyWebauthnDevice).to.have.been.calledWith(
        sinon.match({
          userChallenge: '[1,2,3]',
          credentials: [],
          userVerification: 'required',
          mediation: 'conditional',
        }),
      );
      expect(form.submit).not.to.have.been.called();
    });

    it('submits the assertion when the user picks a passkey from autofill', async () => {
      verifyWebauthnDevice.resolves(result);
      const { form } = createElement();

      await waitFor(() => expect(form.submit).to.have.been.calledOnce());
      expect(getFormValues(form).credential_id).to.equal('mock-id');
    });

    it('stays on the page if the autofill request fails', async () => {
      const error = new DOMException('', 'SecurityError');
      verifyWebauthnDevice.rejects(error);
      const { form } = createElement();

      await waitFor(() => expect(trackError).to.have.been.calledOnce());
      expect(trackError).to.have.been.calledWith(error, { errorId: 'passkeySignIn' });
      expect(form.submit).not.to.have.been.called();
    });

    it('replaces the pending autofill request when the button is clicked', async () => {
      let autofillSignal: AbortSignal | undefined;
      verifyWebauthnDevice.onFirstCall().callsFake(
        ({ signal }) =>
          new Promise((_resolve, reject) => {
            autofillSignal = signal;
            signal.addEventListener('abort', () => reject(new DOMException('', 'AbortError')));
          }),
      );
      verifyWebauthnDevice.onSecondCall().resolves(result);
      const { form } = createElement();
      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledOnce());

      await userEvent.click(screen.getByRole('button'));

      await waitFor(() => expect(form.submit).to.have.been.calledOnce());
      expect(autofillSignal!.aborted).to.be.true();
      expect(verifyWebauthnDevice.secondCall.args[0].mediation).to.be.undefined();
      expect(trackError).not.to.have.been.called();
      expect(getFormValues(form).credential_id).to.equal('mock-id');
      expect(getFormValues(form).webauthn_error).to.equal('');
    });

    it('does not submit an autofill request which resolves after being replaced', async () => {
      let resolveAutofill: (value: typeof result) => void;
      verifyWebauthnDevice.onFirstCall().returns(
        new Promise((resolve) => {
          resolveAutofill = resolve;
        }),
      );
      verifyWebauthnDevice.onSecondCall().returns(new Promise(() => {}));
      const { form } = createElement();
      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledOnce());

      await userEvent.click(screen.getByRole('button'));
      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledTwice());
      resolveAutofill!(result);
      await new Promise((resolve) => setTimeout(resolve, 0));

      expect(form.submit).not.to.have.been.called();
      expect(getFormValues(form).credential_id).to.equal('');
    });

    it('makes autofill available again if the user dismisses the passkey dialog', async () => {
      verifyWebauthnDevice.onFirstCall().callsFake(
        ({ signal }) =>
          new Promise((_resolve, reject) => {
            signal.addEventListener('abort', () => reject(new DOMException('', 'AbortError')));
          }),
      );
      verifyWebauthnDevice.onSecondCall().rejects(new DOMException('', 'NotAllowedError'));
      verifyWebauthnDevice.onThirdCall().returns(new Promise(() => {}));
      const { form } = createElement();
      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledOnce());

      await userEvent.click(screen.getByRole('button'));

      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledThrice());
      expect(verifyWebauthnDevice.thirdCall.args[0].mediation).to.equal('conditional');
      expect(form.submit).not.to.have.been.called();
    });

    it('does not cancel a dialog opened while checking for autofill support', async () => {
      let resolveCapabilities: (value: { conditionalGet: boolean }) => void;
      stubPublicKeyCredential({
        getClientCapabilities: () =>
          new Promise((resolve) => {
            resolveCapabilities = resolve;
          }),
      });
      verifyWebauthnDevice.returns(new Promise(() => {}));
      createElement();

      await userEvent.click(await screen.findByRole('button'));
      expect(verifyWebauthnDevice).to.have.been.calledOnce();
      resolveCapabilities!({ conditionalGet: true });
      await new Promise((resolve) => setTimeout(resolve, 0));

      expect(verifyWebauthnDevice).to.have.been.calledOnce();
      expect(verifyWebauthnDevice.firstCall.args[0].mediation).to.be.undefined();
      expect(verifyWebauthnDevice.firstCall.args[0].signal.aborted).to.be.false();
    });

    it('does not cancel a dialog reopened while checking for autofill support', async () => {
      const resolveCapabilities: Array<(value: { conditionalGet: boolean }) => void> = [];
      stubPublicKeyCredential({
        getClientCapabilities: () =>
          new Promise((resolve) => {
            resolveCapabilities.push(resolve);
          }),
      });
      verifyWebauthnDevice.onFirstCall().rejects(new DOMException('', 'NotAllowedError'));
      verifyWebauthnDevice.onSecondCall().returns(new Promise(() => {}));
      createElement();

      await userEvent.click(await screen.findByRole('button'));
      await waitFor(() => expect(resolveCapabilities).to.have.lengthOf(2));
      await userEvent.click(screen.getByRole('button'));
      resolveCapabilities.forEach((resolve) => resolve({ conditionalGet: true }));
      await new Promise((resolve) => setTimeout(resolve, 0));

      expect(verifyWebauthnDevice).to.have.been.calledTwice();
      expect(verifyWebauthnDevice.secondCall.args[0].signal.aborted).to.be.false();
    });

    it('cancels the pending request when removed from the page', async () => {
      verifyWebauthnDevice.returns(new Promise(() => {}));
      const { element } = createElement();
      await waitFor(() => expect(verifyWebauthnDevice).to.have.been.calledOnce());
      const { signal } = verifyWebauthnDevice.firstCall.args[0];

      element.remove();

      expect(signal.aborted).to.be.true();
    });
  });
});
