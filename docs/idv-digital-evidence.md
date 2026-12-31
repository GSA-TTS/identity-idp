# Identity verification with digital evidence

This page describes a path through remote identity verification in which the
document step is satisfied by an ID that the server verifies itself from a
signed credential, instead of photos of a document checked by a vendor. The
person is then verified to that ID by a pathway NIST SP 800-63A-4 names: a
wallet mDL by the wallet's own activation, with no selfie; a passport chip by a
selfie compared with the chip's photo. Then they give a Social Security number,
pass the existing identity resolution check, confirm a phone or ask for a
letter, and set a password. There is no document capture.

It is off by default (`idv_digital_evidence_enabled: false`) and is meant for
a signed-in native app. Nothing about the website changes when it is off, or
when it is on and the person uses a browser.

**Rev. 3 and Rev. 4.** Login.gov's IAL2 today is assessed against SP 800-63-3.
The digital evidence pathway named below exists only in SP 800-63-4 (Rev. 4).
Accepting it means proofing to Rev. 4, which is a decision for Login.gov's
identity assurance team, so every part of this path stays behind flags that
are off by default.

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
  |                                               (or platform_wallet_id for an ID a wallet
  |                                               platform made from a passport)
  |
  `-- passport chip
        GET  /api/verify/passport_chip   ---> nonce
        POST /api/verify/passport_chip   ---> SOD verified against the country's CSCA,
                                               copy check, issuing source (MRZ) check,
                                               chip photo (data group 2) kept for the selfie
                                               => capture session result, evidence: passport_chip
        GET  /verify/digital_evidence/selfie  <--- { step: "selfie", nonce, capture? }
        POST /verify/digital_evidence/selfie  ---> live capture compared with the chip photo
          { nonce, selfie: { image | liveness } }  by the configured FaceMatch service
                                          <--- { step: "ssn" } or { error: "selfie_no_match" … }

POST /verify/digital_evidence/ssn        ---> document step marked complete from the result
  { document_capture_session_uuid, ssn }      (pii_from_doc set, no photos), and the
                                               verification pathway recorded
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
| `idv_digital_evidence_enabled` | `false` | Turns the JSON steps on, and lets a verified wallet ID or chip read satisfy the document step for them. Records `digital_evidence` and `verification_pathway` in proofing components. |
| `digital_id_in_app_enabled` | `false` | The wallet endpoints the app calls (from the wallet ID change). |
| `passport_chip_in_app_enabled` | `false` | The passport chip endpoints the app calls (from the passport chip change). |
| `native_app_attestation_enabled` | `false` | Both evidence endpoints refuse a request without a verified app attestation, and are off without it. |
| `native_app_document_step_enabled` | `false` | The document step's page description names the capture session the app submits evidence for. |
| `digital_id_satisfies_facial_match` | `false` | From the wallet ID change, and the one switch for accepting the Rev. 4 digital evidence pathway (section 4.2.6.2). When on, a state mDL from a wallet is the person's verification to the evidence with no selfie: it satisfies a request for facial match, the profile gets the `unsupervised_with_digital_id` level, and `verification_pathway: digital_evidence` is recorded. When off, a wallet mDL is taken as before, at `legacy_unsupervised`, with no pathway recorded, and a request for facial match is refused. It no longer applies to an ID a wallet platform made, unless the next setting names its issuer. |
| `digital_id_platform_id_issuers` | `[]` | From the wallet ID change. The trusted roots (by certificate subject) of wallet platforms whose own IDs Login.gov has decided to accept as evidence. Empty, so such an ID is refused here with `issuer_not_accepted`. See open question 1. |
| `passport_chip_portrait_requested` | `false` | From the selfie change. The chip read asks for and keeps the chip photo so a selfie can be compared with it. A chip read is never taken on this path without that comparison. |
| `face_match_adapter` | `none` | From the selfie change. The service that compares the selfie with the chip photo. With `none`, no selfie can pass, and a chip read is answered `verification_to_evidence_required`. |

**Why the existing flag and not a new one.** `digital_id_satisfies_facial_match`
already decides the only thing the digital evidence pathway changes for a wallet
ID: whether it stands in for the selfie, and so which level the profile is
given. A second flag meaning the same thing would let the two disagree. The
wallet change now limits it to a state's mDL (or an issuer the platform list
names), which is what section 4.2.6.2 and the evidence appendix allow, so the
name and the rule match.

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

### `GET /verify/digital_evidence/selfie?document_capture_session_uuid=…`

For a passport chip read. Answers `{ "step": "selfie", "nonce", "expires_in" }`,
and `capture` (`kind`, `session_id`, `region`, short-lived `credentials`) when
the comparison service runs its own live capture (Amazon Rekognition Face
Liveness). The nonce is also the app attestation challenge for the POST.

### `POST /verify/digital_evidence/selfie`

```json
{ "document_capture_session_uuid": "…", "nonce": "…",
  "selfie": { "image": "<base64 JPEG>" } }
```

With a vendor capture, send `"selfie": { "liveness": { "provider": "<capture.kind>" } }`
and no image; the server reads the result of the session it opened. Needs
`X-Login-App-Attestation`. The comparison is the one the passport chip selfie
change added (`FaceMatch`, `face_match_adapter`), the same service and rules as
`POST /api/verify/passport_chip/selfie`, with the outcome stored as the capture
session result's selfie status, where the document step and the profile's
level already read a vendor's selfie check. On a match it takes the evidence
and answers the next step (`{ "step": "ssn", "evidence": "passport_chip" }`).
Errors (422): `attestation`, `nonce`, `selfie_no_match`, `selfie_not_live`,
`selfie_liveness_unavailable`, `selfie_unavailable`, `selfie_malformed`,
`selfie_quality`. 409 `selfie_not_needed` for wallet evidence, `chip_read_missing`
when no chip photo is held.

**Which face comparison this uses, and why.** Login.gov has two: the doc auth
vendors' selfie check (`facial_match` / `biometric_comparison_required`, done
inside the vendor's document call, `DocAuth::LexisNexis` TrueID or Socure's
capture flow), and `FaceMatch` from the passport chip selfie change. The vendor
check compares the selfie with the document images sent in the same call, and
neither vendor's API here takes a separate reference portrait, so it cannot
compare a selfie with the chip's photo. `FaceMatch` takes exactly that
reference. Both store their outcome in the same place (the capture session
result's selfie status) and give the same `unsupervised_with_selfie` level, so
a service provider's facial match request is satisfied the same way. The JSON
step here is a thin, signed-in wrapper over that change's comparison, so the
app's flow keeps the `step` shape of the other digital evidence endpoints; the
API endpoint `POST /api/verify/passport_chip/selfie` remains for the hand-off
from a browser.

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
| `step` | `selfie`, `ssn`, `address`, `verify_info`, `phone`, `request_letter`, `enter_password`, `personal_key`, `done`, or `page` for a page with no step name |
| `path` | The page that describes the step, to open with the page description header |
| `resolution` | With `verify_info`: `ready` (ask for the check) or `pending` (poll) |
| `evidence` | `mdl_wallet`, `platform_wallet_id` or `passport_chip` once the document step is done |
| `nonce`, `expires_in`, `capture` | With `selfie`, from `GET /verify/digital_evidence/selfie` |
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
| 409 | `selfie_required` | A passport chip read with no matching selfie yet; `step` is `selfie` and `path` its endpoint. `GET /verify/digital_evidence` answers this as `{ "step": "selfie" }` with 200 |
| 409 | `verification_to_evidence_required` | A passport chip read, and no face comparison service or no chip photo, so the only way left is a visual comparison by a person (section 4.2.6.1) |
| 409 | `issuer_not_accepted` | An ID a wallet platform made, whose issuer `digital_id_platform_id_issuers` does not name |
| 409 | `expiry_missing` | A wallet ID that names no expiry date |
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

| | Wallet mDL | Wallet ID a platform made from a passport | Passport chip |
| --- | --- | --- | --- |
| Who signed the data | The state, through its IACA root | Apple or Google, through their IACA roots | The issuing country, through its CSCA |
| Checked on this server | Issuer chain to a configured root, every certificate within its validity, MSO signature, `validFrom`/`validUntil`, signing time within the signer certificate, element digests, the document's expiry, and the device signature (`DeviceAuth`, `deviceSignature`) over a transcript bound to a server nonce and the app's origin | Same | SOD signature to a configured CSCA, data group hashes, MRZ expiry, Active Authentication against a server nonce or Chip Authentication reported by the attested app, revocation lists when configured |
| Is it the original | Device key held in the phone's secure hardware | Same | Only when the chip offers a copy check (see the passport chip readiness page) |
| Source check | None: the issuer signed it, so AAMVA is not called, as the wallet change already does for mDLs | None | State Department MRZ check, as for a photographed passport |
| Address | From the credential | Entered by the person | Entered by the person |
| SSN, name, DOB | Resolution vendor, unchanged | Same | Same |
| Person-to-ID verification | The wallet's local activation (device unlock) before it signs: the digital evidence pathway, section 4.2.6.2. No selfie | Refused unless `digital_id_platform_id_issuers` names the issuer | A selfie compared with the chip photo: the biometric pathway, section 4.2.6.3. Or a visual comparison by a person (section 4.2.6.1), the proofing agent's route, not this path |
| `verification_pathway` recorded | `digital_evidence` (with `digital_id_satisfies_facial_match`) | `digital_evidence` (only when allowed) | `biometric` |
| Profile level | `unsupervised_with_digital_id` with `digital_id_satisfies_facial_match`, otherwise `legacy_unsupervised` | Same, when allowed | `unsupervised_with_selfie` |

**Why AAMVA is not run for a wallet mDL.** AAMVA's DLDV answers "does the
state's record match these fields". A wallet mDL's fields are signed by the
state's own issuing key and checked against the state's IACA root, which is the
validation section 4.2.4 asks for SUPERIOR evidence. The wallet change already
treats a verified wallet ID this way (`aamva_requirement_met?` passes for an
mDL), and this path keeps that.

**The device signature is the activation.** ISO 18013-5 mdoc authentication
(section 9.1.3) has the device key named in the issuer-signed security object
sign the session transcript. `DigitalId::MdocVerifier#check_device_signature!`
verifies that signature against a transcript bound to this server's nonce and
the requesting app's origin, and refuses the MAC form (`device_mac_unsupported`)
and a missing signature (`device_signature`). Apple Wallet and Google Wallet
release the device key only after the person unlocks the credential on the
phone with its biometric or passcode. That unlock is the "local activation
factor" of section 4.2.6.2; the server sees its effect (a signature only that
device's key can make, for this request) rather than the unlock itself, as a
verifier of a multi-factor cryptographic authenticator does.

Proofing components gain `digital_evidence` (`mdl_wallet`,
`platform_wallet_id` or `passport_chip`) and `verification_pathway`
(`digital_evidence` or `biometric`), saved on the profile and sent with every
IdV analytics event, so these profiles can be counted and found, and an RP can
be told which pathway was used.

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

## What NIST SP 800-63A-4 says

Quotations are from SP 800-63A-4, [Identity Assurance Level
requirements](https://pages.nist.gov/800-63-4/sp800-63a/ial/) and [Appendix A,
Evidence](https://pages.nist.gov/800-63-4/sp800-63a/evidence/). The NIST pages
number the IAL2 verification section 4.2.6 and the digital evidence pathway
4.2.6.2; the non-biometric and biometric pathways are the subsections before
and after it, cited here as 4.2.6.1 and 4.2.6.3.

1. **A wallet mDL, with no selfie, can reach IAL2.** Appendix A lists "Mobile
   Driver's License (MDL)" under Superior Evidence Examples, validated by
   "Validation of mobile security object" and "Revocation check if available",
   and verified by "Authentication consistent with multi-factor cryptographic
   authenticators per SP 800-63B". Section 4.2.6.2, the Digital Evidence
   Pathway, "allows individuals to use digital forms of evidence as part of the
   verification process"; for SUPERIOR evidence the CSP verifies the applicant
   by "confirming the applicant's possession of the evidence through the use of
   a local activation factor" and "the presentation of a cryptographically
   verifiable attribute bundle". The wallet's device unlock is the activation
   factor, and the device signature above is its proof. Section 4.2.4 says
   "Each piece of SUPERIOR evidence SHALL be validated through the
   cryptographic verification of the evidence contents and the issuing source":
   the issuer signature chained to a configured state IACA root.
   *In the code:* `Idv::DigitalEvidence.pathway_for` gives a state mDL the
   `digital_evidence` pathway when `digital_id_satisfies_facial_match` is on.
2. **A passport chip, with no selfie, cannot.** Appendix A lists "US Passport"
   as Superior, validated by "Validation of stored PKI certificate", and
   verified by "Visual comparison of image on ID on stored in ID", "Biometric
   comparison to image stored on ID" or "Biometric comparisons to issuing source
   records". Reading the chip validates the evidence; it proves possession of
   the book, with no activation factor, so it does not verify the person to it.
   That takes the Biometric Pathway (4.2.6.3), which "supports the automated
   comparison of biometric samples provided by the applicant", by "Using
   automated means to compare a facial image represented on or stored in the
   identity evidence" "to a live sample provided by the applicant"; or the
   Non-Biometric Pathway (4.2.6.1), "Visually comparing the applicant's facial
   image to a facial portrait on the presented evidence", on site, remote
   attended, or asynchronously, where "the CSP SHALL implement PAD" and
   "passive or active document presence checks". A mailed code does not help:
   for STRONG and SUPERIOR evidence it must go to "a physical address (i.e.,
   postal address) that was obtained from the evidence", and a passport carries
   none.
   *In the code:* a chip read is never taken without a matching selfie
   (`selfie_required`, with `step: "selfie"`); with no comparison service the
   answer is `verification_to_evidence_required`. The self-serve route is the
   selfie endpoint here, which uses the chip-photo comparison of the passport
   chip selfie change. The visual comparison route is the proofing agent's.
3. **An ID a wallet platform made from a passport is not a NIST-listed
   SUPERIOR type.** Its issuer is Apple or Google, which did their own proofing
   of a passport; the country did not sign it, and Appendix A's mDL is a
   state-issued credential ("State issuance processes, AAMVA guidance, or Real
   ID Act"). Accepting one is a trust decision for Login.gov, not something
   NIST answers. *In the code:* refused (`issuer_not_accepted`) unless
   `digital_id_platform_id_issuers` names its root.
4. **Revocation and expiry.** Appendix A asks for a "Revocation check if
   available". *In the code:* an expired document, an mDL whose security object
   is outside `validFrom`/`validUntil`, one signed outside its signer
   certificate's validity, and one whose certificates are outside their
   validity are refused when verified; a wallet ID that names no expiry is
   refused here (`expiry_missing`). Passport chips are checked against
   configured revocation lists (`passport_chip_revocation_lists`; required only
   with `passport_chip_revocation_required`). *Gap:* neither wallet's mDL
   presentation carries a status the server can check (no ISO 18013-5 status
   list or OCSP for the document signer is offered), so no wallet revocation
   check is done; the wallets refresh credentials from the issuer. When an
   issuer publishes status, it should be checked.
5. **SSN.** Section 4.2.5 calls for "Comparing the government identifier and
   other core attributes against an authoritative or credible source to
   determine accuracy". The Social Security Administration (authoritative) and
   the current resolution vendor (credible) both comply; which to use is a
   contracting choice. This path uses the configured resolution vendor,
   unchanged.
6. **Address and phone.** NIST asks only that "the CSP SHALL send a
   notification of proofing to a validated address for the applicant" and that
   "CSPs SHOULD send the notification of proofing to the applicant's postal
   address." Login.gov's phone or letter step is its own anti-fraud control,
   not a NIST verification requirement, and this path keeps it as it is.
7. **Recording the pathway.** "CSPs that offer multiple verification pathways
   SHALL record in the subscriber record which pathways were followed" and
   "SHALL make that information available to RPs." *In the code:*
   `verification_pathway` in the profile's proofing components and in the
   `idv_digital_evidence_accepted` event. (Making it available to RPs, for
   example in a claim, is not part of this change.)

## Open questions

Only these are left; everything else is answered above.

1. **Issuer trust for wallet platforms' passport-derived IDs.** Whether
   Login.gov trusts Apple's or Google's ID made from a passport as evidence, and
   if so on which pathway. Until it decides, `digital_id_platform_id_issuers`
   is empty and they are refused here.
2. **The Rev. 4 transition.** Login.gov's IAL2 is assessed against Rev. 3; the
   digital evidence pathway is Rev. 4. Turning on
   `digital_id_satisfies_facial_match` for this path means proofing wallet mDL
   holders to Rev. 4. That is a decision for identity assurance.

## Code

- `Idv::DigitalEvidence` names the evidence types and the pathways, and
  decides the pathway each result verifies the person by (`pathway_for`).
- `Idv::DigitalEvidenceController` is the JSON steps, including the selfie for
  a chip read.
- `DigitalId::Config.evidence_issuer_accepted?` (wallet change) limits a wallet
  ID standing in for the selfie to a state mDL or a named platform issuer.
- The wallet and chip endpoints record `digital_evidence` on the capture
  session result. `Idv::DocumentCaptureConcern#extract_pii_from_doc` copies it
  to the IdV session; `Idv::ProofingComponents#digital_evidence` and
  `#verification_pathway` report it.
- `Idv::ProfileMaker` gives the digital ID level to such a profile only when
  `digital_id_facial_match` says it met the digital evidence pathway; a chip
  read's selfie gives the selfie level.
- Specs: `spec/services/idv/digital_evidence_spec.rb`,
  `spec/controllers/idv/digital_evidence_controller_spec.rb` and
  `spec/requests/native_app_digital_evidence_journey_spec.rb`.
