import { webcrypto } from 'crypto';

const { subtle } = webcrypto;

// A site key is released at the user-information endpoint as a compact JWE sealed with ECDH-ES
// (RFC 7518 section 4.6) to the public key of the page's DPoP proof. The page signs its DPoP proofs
// with ECDSA, and WebCrypto binds every key to one algorithm, so a non-extractable ECDSA key cannot
// be used for ECDH. The page therefore creates the key pair as exportable, exports the private key
// once, re-imports it as two non-extractable keys (ECDSA for signing, ECDH for opening the
// envelope) and discards the exportable copy.
//
// These tests run that flow with Node's WebCrypto, which applies the same rules as browsers, against
// an envelope produced by SiteKeys::Sealer. The fixture was made by generating an exportable ECDSA
// P-256 key with WebCrypto, exporting it as a JWK, and sealing a random 32-byte site key to its
// public half with SiteKeys::Sealer.seal(jwk.to_json, recipient:, client_id:, cty: 'jwk+json'),
// exactly as the user-information presenter does.
const PRIVATE_JWK: JsonWebKey = {
  key_ops: ['sign'],
  ext: true,
  kty: 'EC',
  x: 'GcotUB2x_Z9mnVWYhBMhEzNyb4_EAd1ZOrRvFdypye0',
  y: 'JpZoLJa9_2icgMEodM7cmTcLaHnyLIf7DO2RTrxA0ws',
  crv: 'P-256',
  d: 'K_9wwL_MvwT5PZSgLftV49EPUwWjFmSDP-Wr3BJVojY',
};
const CLIENT_ID = 'urn:gov:gsa:openidconnect:sp:mybenefits';
const SEALED =
  'eyJhbGciOiJFQ0RILUVTIiwiZW5jIjoiQTI1NkdDTSIsImN0eSI6Imp3aytqc29uIiwiYXB2IjoiZFhKdU9tZHZkanBuYzJFNmIzQmxibWxrWTI5dWJtVmpkRHB6Y0RwdGVXSmxibVZtYVhSeiIsImtpZCI6IlNnWjRBZzRDSTdmX242Q1ZNb2x0TFJuMTJPbWV6MmRCYjA5Z1FIOXlHQXciLCJlcGsiOnsia3R5IjoiRUMiLCJjcnYiOiJQLTI1NiIsIngiOiJXaEhjOW95eUNxV3YzZURKYUJ2cUw0dVVzN2lTQ1dXeXNfVk04R1ZuWElJIiwieSI6Ink2SzByNlU1ZnRVRGZkSkhBc2Y2SXdoWTZQd0g3UHRIRngxOVdJbG5zUE0ifX0..-lfXLlNEMzQDQv2N.Q0NBLQ2e2t8gwW2YsuwA9w7a6e_Nd_3LQpsArc_pmgr9doO9rA_DogYSiZx1hHQbAbqT2McpZ6axAIH9ojeC3Uau0cHsla2oeL1E8_M2RA.c7vHO-mqcd4u8sl9Bd8-Ng';
// A random test value, not a credential.
const EXPECTED_SITE_KEY = '5Y0uhUuT8HiUkJYzc_BirXjtuBM0rx0ScHGD7KLzlDE'; // gitleaks:allow

const encoder = new TextEncoder();
const fromBase64Url = (value: string) => new Uint8Array(Buffer.from(value, 'base64url'));
const uint32 = (n: number) => {
  const bytes = new Uint8Array(4);
  new DataView(bytes.buffer).setUint32(0, n);
  return bytes;
};
const concat = (...parts: Uint8Array[]) => {
  const out = new Uint8Array(parts.reduce((length, part) => length + part.length, 0));
  let offset = 0;
  parts.forEach((part) => {
    out.set(part, offset);
    offset += part.length;
  });
  return out;
};
const lengthPrefixed = (bytes: Uint8Array) => concat(uint32(bytes.length), bytes);

// The page's two keys from the one exported JWK. `key_ops` and `alg` are dropped first: the export
// records the ECDSA usages, and importKey refuses a JWK whose `key_ops` do not cover the requested
// ECDH usage.
async function importPageKeys(jwk: JsonWebKey) {
  const { kty, crv, x, y, d } = jwk;
  const bare = { kty, crv, x, y, d };
  const signing = await subtle.importKey(
    'jwk',
    bare,
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );
  const agreement = await subtle.importKey(
    'jwk',
    bare,
    { name: 'ECDH', namedCurve: 'P-256' },
    false,
    ['deriveBits'],
  );
  return { signing, agreement };
}

// Opens the envelope: ECDH between the page's key and the `epk`, the Concat KDF of NIST SP 800-56A
// section 5.8.1 with the client identifier as PartyVInfo (RFC 7518 section 4.6.2), then AES-256-GCM
// with the encoded protected header as the additional authenticated data (RFC 7516 section 5.2).
async function openEnvelope(sealed: string, agreement: CryptoKey, clientId: string) {
  const [headerPart, encryptedKey, ivPart, ciphertextPart, tagPart] = sealed.split('.');
  expect(encryptedKey).to.equal('');
  const header = JSON.parse(Buffer.from(headerPart, 'base64url').toString());
  const epk = await subtle.importKey(
    'jwk',
    header.epk,
    { name: 'ECDH', namedCurve: 'P-256' },
    false,
    [],
  );
  const shared = new Uint8Array(
    await subtle.deriveBits({ name: 'ECDH', public: epk }, agreement, 256),
  );
  const otherInfo = concat(
    lengthPrefixed(encoder.encode(header.enc)),
    lengthPrefixed(new Uint8Array(0)),
    lengthPrefixed(encoder.encode(clientId)),
    uint32(256),
  );
  const derived = new Uint8Array(
    await subtle.digest('SHA-256', concat(uint32(1), shared, otherInfo)),
  );
  const contentKey = await subtle.importKey('raw', derived, 'AES-GCM', false, ['decrypt']);
  const plaintext = await subtle.decrypt(
    {
      name: 'AES-GCM',
      iv: fromBase64Url(ivPart),
      additionalData: encoder.encode(headerPart),
      tagLength: 128,
    },
    contentKey,
    concat(fromBase64Url(ciphertextPart), fromBase64Url(tagPart)),
  );
  return { header, jwk: JSON.parse(new TextDecoder().decode(plaintext)) };
}

describe('site key envelope in WebCrypto', () => {
  it('cannot be opened with a non-extractable ECDSA key, which is why the page imports an ECDH copy', async () => {
    const dpop = await subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
    const peer = await subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, [
      'deriveBits',
    ]);

    await expect(
      subtle.deriveBits({ name: 'ECDH', public: peer.publicKey }, dpop.privateKey, 256),
    ).to.be.rejectedWith(Error);
  });

  it('lets one exported key sign DPoP proofs and open the envelope as two non-extractable keys', async () => {
    const { signing, agreement } = await importPageKeys(PRIVATE_JWK);
    expect(signing.extractable).to.equal(false);
    expect(agreement.extractable).to.equal(false);

    const proof = encoder.encode('a DPoP proof signing input');
    const signature = await subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, signing, proof);
    const { kty, crv, x, y } = PRIVATE_JWK;
    const publicJwk = { kty, crv, x, y };
    const verifier = await subtle.importKey(
      'jwk',
      publicJwk,
      { name: 'ECDSA', namedCurve: 'P-256' },
      false,
      ['verify'],
    );
    expect(
      await subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, verifier, signature, proof),
    ).to.equal(true);

    const { header, jwk } = await openEnvelope(SEALED, agreement, CLIENT_ID);
    expect(header).to.include({ alg: 'ECDH-ES', enc: 'A256GCM', cty: 'jwk+json' });
    expect(jwk).to.deep.equal({ kty: 'oct', k: EXPECTED_SITE_KEY, alg: 'A256GCM' });
  });

  it('does not open under another client identifier', async () => {
    const { agreement } = await importPageKeys(PRIVATE_JWK);

    await expect(
      openEnvelope(SEALED, agreement, 'urn:gov:gsa:openidconnect:sp:other'),
    ).to.be.rejectedWith(Error);
  });

  it('imports the released site key as a non-extractable AES-GCM key the page can encrypt with', async () => {
    const { agreement } = await importPageKeys(PRIVATE_JWK);
    const { jwk } = await openEnvelope(SEALED, agreement, CLIENT_ID);
    const siteKey = await subtle.importKey('jwk', jwk, 'AES-GCM', false, ['encrypt', 'decrypt']);
    expect(siteKey.extractable).to.equal(false);

    const iv = webcrypto.getRandomValues(new Uint8Array(12));
    const ciphertext = await subtle.encrypt(
      { name: 'AES-GCM', iv },
      siteKey,
      encoder.encode('saved for later'),
    );
    const plaintext = await subtle.decrypt({ name: 'AES-GCM', iv }, siteKey, ciphertext);
    expect(new TextDecoder().decode(plaintext)).to.equal('saved for later');
  });
});
