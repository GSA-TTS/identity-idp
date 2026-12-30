# Apple's sample Digital ID response

From Apple's identity verification sample,
https://developer.apple.com/sample-code/wallet/identity_verification_sample.zip
(`sample_digital_id/`), read 2026-12-30, under the licence in `LICENSE`.

`hpke_envelope.cbor` is `PKIdentityDocument.encryptedData` as hex, sealed to
`merchant_encryption.key`, a test key Apple publishes in that sample. It is no
one's merchant key. The other files are the request it answers and the test
issuer's root.
