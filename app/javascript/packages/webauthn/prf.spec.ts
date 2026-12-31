import { prfExtensionInputs, extractPrfOutput } from './prf';

describe('prf', () => {
  describe('prfExtensionInputs', () => {
    it('evaluates the PRF at the decoded salt', () => {
      const inputs = prfExtensionInputs(btoa('salt'));

      expect(new Uint8Array(inputs.prf!.eval!.first as ArrayBuffer)).to.deep.equal(
        new Uint8Array([115, 97, 108, 116]),
      );
    });
  });

  describe('extractPrfOutput', () => {
    const credentialWith = (getClientExtensionResults?: () => any) =>
      ({ getClientExtensionResults }) as unknown as PublicKeyCredential;

    it('encodes an ArrayBuffer result', () => {
      const credential = credentialWith(() => ({
        prf: { results: { first: new Uint8Array([1, 2]).buffer } },
      }));

      expect(extractPrfOutput(credential)).to.equal(btoa(String.fromCharCode(1, 2)));
    });

    it('encodes only the viewed bytes of a typed array result', () => {
      const view = new Uint8Array([0, 1, 2, 3]).subarray(1, 3);
      const credential = credentialWith(() => ({ prf: { results: { first: view } } }));

      expect(extractPrfOutput(credential)).to.equal(btoa(String.fromCharCode(1, 2)));
    });

    it('returns undefined without a result', () => {
      expect(extractPrfOutput(credentialWith(() => ({})))).to.be.undefined();
      expect(
        extractPrfOutput(credentialWith(() => ({ prf: { enabled: true } }))),
      ).to.be.undefined();
      expect(extractPrfOutput(credentialWith())).to.be.undefined();
    });

    it('returns undefined if reading the results throws', () => {
      const credential = credentialWith(() => {
        throw new Error();
      });

      expect(extractPrfOutput(credential)).to.be.undefined();
    });
  });
});
