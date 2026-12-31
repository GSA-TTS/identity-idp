# Identity verification with digital evidence

This page describes a path through remote identity verification in which the
document step is satisfied by an ID that the server verifies itself from a
signed credential, instead of photos of a document checked by a vendor. The
person then gives a Social Security number, passes the existing identity
resolution check, confirms a phone or asks for a letter, and sets a password.
There is no document capture and no selfie.

It is off by default (`idv_digital_evidence_enabled: false`) and is meant for
a signed-in native app. Nothing about the website changes when it is off, or
when it is on and the person uses a browser.

## The flow

```text
native app, signed in                         server
---------------------                         ------
/verify  -> welcome -> agreement
choose_id_type page description  -------->    capture: { session, next }
  |
  |-- wallet ID (Apple Wallet / Google Wallet)
  |     GET  /api/verify/digital_id      ---> nonce, signed request
  |     POST /api/verify/digital_id      ---> mdoc verified against the issuer's IACA root,
  |                                            device signature bound to the nonce
  |                                            => capture session result, evidence: mdl_wallet
  |
  `-- passport chip
        GET  /api/verify/passport_chip   ---> nonce
        POST /api/verify/passport_chip   ---> SOD verified against the country's CSCA,
                                               copy check, issuing source (MRZ) check
                                               => capture session result, evidence: passport_chip

POST /verify/digital_evidence/ssn        ---> document step marked complete from the result
  { document_capture_session_uuid, ssn }      (pii_from_doc set, no photos, no selfie)
                                               SSN format checked and stored
                                          <--- { step: "address" | "verify_info" }

POST /verify/digital_evidence/address    ---> only when the ID carries no address (passports)
                                          <--- { step: "verify_info" }

POST /verify/digital_evidence/verify     ---> existing resolution job: SSN, name, DOB and
                                               address checked by the resolution vendor,
                                               device risk, phone precheck
                                          <--- { step: "verify_info", resolution: "pending" }
GET  /verify/digital_evidence            <--- poll until the result is in
                                          <--- { step: "phone" | "request_letter" |
                                                 "enter_password" } or an error

/verify/phone -> /verify/phone_confirmation -> /verify/enter_password -> /verify/personal_key
  (page descriptions the app already draws)   => profile, IAL2 when activated
```

Each JSON step runs the same code the website's steps run: the same SSN form,
the same address form, the same resolution job and adjudication, the same rate
limits, attempts API and fraud events, and the same step policy
(`Idv::FlowPolicy`). Where a step would redirect a browser, the endpoint answers
with the name of the step the redirect leads to and the path of its page
instead, so the rules about which step follows which stay in one place.

## Flags

| Setting | Default | What it does |
| --- | --- | --- |
| `idv_digital_evidence_enabled` | `false` | Turns the JSON steps on, and lets a verified wallet ID or chip read satisfy the document step for them. Records `digital_evidence` in proofing components. |
| `digital_id_in_app_enabled` | `false` | The wallet endpoints the app calls (from the wallet ID change). |
| `passport_chip_in_app_enabled` | `false` | The passport chip endpoints the app calls (from the passport chip change). |
| `native_app_attestation_enabled` | `false` | Both evidence endpoints refuse a request without a verified app attestation, and are off without it. |
| `native_app_document_step_enabled` | `false` | The document step's page description names the capture session the app submits evidence for. |
| `digital_id_satisfies_facial_match` | `false` | Unchanged by this path. When off, a wallet ID does not satisfy a request for facial match, and the profile is not given the digital ID level. See the open questions. |

With `idv_digital_evidence_enabled` off, a result stored by the wallet or chip
endpoints is picked up by the existing waiting page (`/verify/link_sent`) as
before, and the JSON steps answer `503 {"error":"unavailable"}`.

## API for the native app

All requests are made with the signed-in session the app already holds (the
cookie it used to draw the pages), send `Accept: application/json`, and carry
the page's CSRF token in `X-CSRF-Token`; `csrf_token` is on every page
description. Bodies are JSON. `document_capture_session_uuid` is the `session`
from the document step's `capture` and must be the capture session of the
current verification; another one is `404`.

The SSN is never put in a URL. Send it in the body only.

### `POST /verify/digital_evidence/ssn`

```json
{ "document_capture_session_uuid": "…", "ssn": "900-12-3456" }
```

Takes the verified evidence on the capture session for the document step if
that is not done yet, then checks and stores the SSN (nine digits, dashes
optional). Calling it again replaces the SSN and clears the later steps.

### `POST /verify/digital_evidence/address`

```json
{ "document_capture_session_uuid": "…",
  "address1": "1 Main St", "address2": "", "city": "Helena", "state": "MT", "zipcode": "59601" }
```

For an ID that carries no residential address. A passport (from the chip or
from a passport-derived wallet ID) never does, so this is the same address
step a photographed passport has. For an mDL the address on the credential is
used and this answers `422 {"error":"address_not_needed"}`.

### `POST /verify/digital_evidence/verify`

Starts the identity resolution check. Answers at once with
`{"step":"verify_info","resolution":"pending"}`, or with the result if the job
ran inline.

### `GET /verify/digital_evidence?document_capture_session_uuid=…`

Where the person is. Polls a pending resolution check. Before the SSN is sent
it also takes the evidence and answers `{"step":"ssn"}`.

### Answers

```json
{ "step": "phone", "path": "/verify/phone", "evidence": "mdl_wallet" }
```

| Field | Meaning |
| --- | --- |
| `step` | `ssn`, `address`, `verify_info`, `phone`, `request_letter`, `enter_password`, `personal_key`, `done`, or `page` for a page with no step name |
| `path` | The page that describes the step, to open with the page description header |
| `resolution` | With `verify_info`: `ready` (ask for the check) or `pending` (poll) |
| `evidence` | `mdl_wallet` or `passport_chip` once the document step is done |
| `device_profiling` | With `verify_info`, when device profiling is collected: `{ "session_id": … }` for the vendor's mobile SDK, which a browser gets from the SSN page's script |
| `error` | A failure code, below |
| `remaining_attempts` | With `resolution_failed` |

| Status | `error` | Meaning |
| --- | --- | --- |
| 401 | `unauthenticated` | Not fully signed in |
| 404 | `not_found` | Not this verification's capture session |
| 409 | `document_step_not_reached` | The welcome and agreement steps are not done |
| 409 | `evidence_missing` | No verified wallet ID or chip read on the capture session yet |
| 409 | `evidence_not_accepted` | The result does not meet the document step's checks (for example the issuing source check failed) |
| 409 | `facial_match_required` | The service provider asked for facial match and the evidence does not satisfy it |
| 410 | `cancelled` | The capture session was withdrawn |
| 422 | `ssn_invalid` | Not nine digits |
| 422 | `address_invalid`, `address_not_needed` | |
| 422 | `resolution_failed` | The resolution vendor could not match the SSN, name, date of birth or address; `path` is the warning page |
| 422 | `address_unverified` | Only the address failed; `path` is the address warning page |
| 422 | `vendor_error` | A vendor did not answer; try again |
| 422 | `timeout` | The check's result was lost; ask for it again |
| 422 | `csrf` | Missing or stale CSRF token; take `csrf_token` from a fresh page description |
| 429 | `rate_limited`, `ssn_rate_limited` | The resolution or SSN rate limit is reached; `path` is the page that says so |
| 503 | `unavailable` | `idv_digital_evidence_enabled` is off |

Phone and password are left to the pages the app already draws from their
descriptions (`/verify/phone`, `/verify/phone_confirmation`,
`/verify/by_mail/request_letter`, `/verify/enter_password`,
`/verify/personal_key`). They need nothing from the evidence, and wrapping them
in JSON would only duplicate the page descriptions.

## Trust model

| | Wallet mDL | Wallet passport-derived ID | Passport chip |
| --- | --- | --- | --- |
| Who signed the data | The state, through its IACA root | Apple or Google, through their IACA roots | The issuing country, through its CSCA |
| Checked on this server | Issuer chain to a configured root, MSO digests, validity dates, device signature over a transcript bound to a server nonce and the app's origin | Same | SOD signature to a configured CSCA, data group hashes, Active Authentication against a server nonce or Chip Authentication reported by the attested app |
| Is it the original | Device key held in the phone's secure hardware | Same | Only when the chip offers a copy check (see the passport chip readiness page) |
| Source check | None: the issuer signed it, so AAMVA is not called, as the wallet change already does for mDLs | None | State Department MRZ check, as for a photographed passport |
| Address | From the credential | Entered by the person | Entered by the person |
| SSN, name, DOB | Resolution vendor, unchanged | Same | Same |
| Person-to-ID match | The wallet's own checks at provisioning and presentation; no selfie here | Same | None; no selfie here |
| Profile level | `legacy_unsupervised` unless `digital_id_satisfies_facial_match` | Same | `legacy_unsupervised` |

**Why AAMVA is not run for a wallet mDL.** AAMVA's DLDV answers "does the
state's record match these fields". A wallet mDL's fields are signed by the
state's own issuing key and checked against the state's IACA root, which is a
stronger statement about the same record, made by the same issuer. The wallet
change already treats a verified wallet ID this way (`aamva_requirement_met?`
passes for an mDL), and this path keeps that. What AAMVA would add is a
check that the license was not revoked after the credential was provisioned;
wallets refresh credentials from the issuer, but whether that is often enough
is one of the questions below.

**The SSN check.** The SSN, name and date of birth are checked by whichever
resolution vendor is configured (`idv_resolution_default_vendor`), exactly as
for every other remote verification. This change does not add a direct
Social Security Administration check.

Proofing components gain `digital_evidence` (`mdl_wallet` or
`passport_chip`), saved on the profile and sent with every IdV analytics event,
so these profiles can be counted and found.

## Security and privacy

- The SSN is posted in a JSON body. Every parameter not on a short allowlist
  is filtered from the request log, so `ssn` is logged as `[FILTERED]`. It is
  stored only in the encrypted IdV session (`ssn` is in
  `SessionEncryptor::SENSITIVE_KEYS`), as the SSN page does. Analytics events
  carry no SSN: the SSN form's events are the existing ones with the existing
  PII guard, and the new events carry only step names, error codes and the
  evidence type. A request spec checks that the SSN appears in neither the
  analytics events nor the log.
- The JSON steps need a fully authenticated session and the CSRF token. The
  evidence endpoints keep their own protections (attestation, single-use
  nonce, claim of the capture session by the first client).
- The evidence is read only from the capture session the current verification
  named, and only once the person has passed the agreement step.
- Rate limits are the existing ones: document attempts on the evidence
  endpoints, SSN and resolution attempts on these steps.

## Open policy questions

These are decisions for identity assurance and privacy, not engineering.
Nothing here assumes an answer; each is left at its most cautious setting.

1. **Can a wallet presentation be the person-to-ID match at IAL2 without a
   selfie?** Apple and Google check the person's face and liveness when the ID
   is added to the wallet, and require the device's biometric or passcode to
   present it. Whether that counts as the binding of the person to the
   evidence that IAL2 needs, or whether a selfie compared with the
   credential's portrait is still required, is open. Until it is decided,
   `digital_id_satisfies_facial_match` stays off, a facial match request is
   refused with `facial_match_required`, and profiles are not given the digital
   ID level.
2. **A passport chip without a selfie.** A chip read proves the data came from
   the issuing country, and with a copy check that the chip is original. It
   says nothing about who is holding it. Whether a chip read alone can be IAL2
   evidence, or only with the portrait comparison in the selfie change, is
   open.
3. **State mDLs and Apple or Google passport-derived IDs are different
   evidence.** A state mDL is issued by the state that issued the license. A
   passport-derived ID is issued by Apple or Google after their own check of a
   passport; the country did not sign it. Whether they are the same strength,
   which roots to trust for each, and whether the passport-derived one needs
   the State Department check that a photographed passport gets, are open.
4. **Revocation.** Neither wallet ID carries a status the server can check
   today. How stale a credential may be is open.
5. **The SSN check.** Whether a data-matching agreement with the Social
   Security Administration exists or is planned, or whether the current
   resolution vendor's SSN check remains the check, is open. This path uses the
   vendor, unchanged.
6. **Address for a passport.** This reuses the passport flow's rule: the
   person enters an address, and it is verified by phone or letter. Whether
   that is enough for a fully digital path is the same question it is for a
   photographed passport.

## Code

- `Idv::DigitalEvidence` names the evidence types and reads the flag.
- `Idv::DigitalEvidenceController` is the JSON steps.
- The wallet and chip endpoints record `digital_evidence` on the capture
  session result. `Idv::DocumentCaptureConcern#extract_pii_from_doc` copies it
  to the IdV session; `Idv::ProofingComponents#digital_evidence` reports it.
- `Idv::ProfileMaker` gives the digital ID level to such a profile only when
  `digital_id_satisfies_facial_match` says the evidence stood in for a
  selfie.
- Specs: `spec/requests/native_app_digital_evidence_journey_spec.rb` and
  `spec/controllers/idv/digital_evidence_controller_spec.rb`.
