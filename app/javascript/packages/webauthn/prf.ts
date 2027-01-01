import { base64ToArrayBuffer, arrayBufferToBase64 } from './converters';

/**
 * Client extension inputs which ask the authenticator to evaluate its PRF (WebAuthn Level 3 §10.1.4)
 * at the given salt, so that a passkey can unlock the user's encrypted data.
 *
 * @param prfSalt Base64-encoded salt.
 */
export const prfExtensionInputs = (prfSalt: string): AuthenticationExtensionsClientInputs => ({
  prf: { eval: { first: base64ToArrayBuffer(prfSalt) } },
});

/**
 * Returns the base64-encoded PRF result from a credential, if the browser and authenticator
 * returned one. The value is a secret: it is only ever submitted in the form which verifies the
 * credential, and must never be logged.
 *
 * @param credential Credential returned by the browser.
 */
export function extractPrfOutput(credential: PublicKeyCredential): string | undefined {
  try {
    const first = credential.getClientExtensionResults?.()?.prf?.results?.first;
    if (!first) {
      return undefined;
    }

    const bytes = ArrayBuffer.isView(first)
      ? new Uint8Array(first.buffer, first.byteOffset, first.byteLength)
      : new Uint8Array(first);
    return arrayBufferToBase64(bytes.slice().buffer);
  } catch {
    return undefined;
  }
}
