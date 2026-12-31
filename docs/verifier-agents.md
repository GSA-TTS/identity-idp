# Verifier agents

An agency's authorized employees, with the Login with America app, can verify a person in front of
them. The agent's phone reads the person's passport chip (or receives their mobile driver's license
in person), shows the chip's signed photo beside a prompt to compare it with the person, and the
agent attests that it is them with a fresh passkey. The person then adds their Social Security
number, phone and address on their own phone, and the server runs the same resolution (SSA) and
phone checks as the proofing agent API. This is meant as supervised in-person proofing in the sense
of NIST SP 800-63A, with the agent as the trained operator; whether it meets that is Login.gov's
decision (see "Open questions").

Everything is behind `verifier_agents_enabled`, which is off by default and also needs
`idv_proofing_agent_enabled`, because it runs on that pipeline.

## Who is an agent

An agency keeps a roster in the Partner Portal: a team with the permission adds named employees,
each with a Login.gov account (by UUID or confirmed email), a location ID and an expiry no more than
a year away, and removes them. The Partner Portal pushes the team's whole roster to
`PUT /api/verifier_agents/roster` after every change, with the token it already uses to push
service providers (`X-LOGIN-DASHBOARD-TOKEN`). Login.gov separately decides which teams may have
agents at all, in `verifier_agents_allowed_teams`, so an agency takes part only under an agreement.

An email domain or a PIV card is not used to decide who is an agent: either says where someone
works, not that their agency authorized them to verify people. A PIV-backed sign-in could later be
required as a stronger signal.

An agent is active while their entry is linked to an account, before its expiry, on an allowed
team. Every agent request checks again, so removing someone in the Partner Portal, or the team from
`verifier_agents_allowed_teams`, refuses them at their next step and cancels any verification they
have open.

## The flow

All of these are JSON, for a signed-in, fully authenticated account. GET responses carry an
`X-CSRF-Token` header that the next write sends back.

| Step | Who | Request |
| --- | --- | --- |
| Am I an agent? | agent | `GET /api/verifier_agent` |
| Start | agent | `POST /api/verifier_agent/verifications` gives a consent code and a URL to show as a QR code |
| Consent | person, on their own phone | `GET` then `POST /api/verifier_agent/consent` with the code |
| Read the document | agent | `GET /api/verifier_agent/verifications/:id/evidence` for a nonce, then `POST` it with the chip read |
| Attest | agent | `POST .../attestation/challenge`, then `POST .../attestation` with `face_matches`, the statement and a WebAuthn assertion |
| SSN, phone, address | person, on their own phone | `GET /api/verifier_agent/subject` to wait, then `POST` |
| Result | agent | `GET /api/verifier_agent/verifications/:id` |

The person's details go into `ProofingAgent::ProofUser` and `ProofingAgentJob`, as an agency's
proofing agent does today: the passport is checked with the Department of State, then resolution
and the phone check. On success the person is emailed, and they finish on their own account by
confirming their date of birth and SSN and entering their password, which is what encrypts the
profile. The profile's level is `proofing_agent`.

## Safeguards

- **A fresh passkey for every attestation.** The challenge is issued for that verification and
  lasts five minutes, the assertion must have user verification, and a password or a recent
  sign-in is not enough. An agent with no passkey cannot attest.
- **The person consents on their own phone,** signed in to their own account, with a code that
  lasts ten minutes and is stored only as a fingerprint. An agent cannot verify themselves, or
  someone who is already verified.
- **The agent never sees or types the SSN.** It is typed on the person's own phone. The agent's
  app is told the document type, issuer and expiry, and the result, never the name, number or
  address.
- **The chip's photo is required,** because the agent compares it with the person. It is read on
  the agent's phone and is not sent back by the server.
- **The document is verified on the server:** passive authentication of the chip against the
  trusted country signing certificates and the same copy checks as a chip read in the app.
- **Rate limits:** `verifier_agents_per_agent_max_attempts` verifications per agent per window, the
  existing resolution and SSN limits per person, and a limit on wrong consent codes per account.
- **Audit:** `verifier_agent_*` analytics events name the roster entry, team, agency, location,
  verification and the verified account's UUID, and the outcome. They carry no PII. The
  verification row keeps the same, plus when each step happened and which passkey attested.
- **The document's data** is kept in encrypted Redis only until proofing starts, and for no longer
  than the verification is open.

## Evidence

- `passport_chip`: the shape of the app's existing chip read (`sod`, `data_groups`, `device`,
  `active_authentication`), checked with `PassportChip::Verifier` and `PassportChip::CopyChecks`.
- `mdl_proximity`: an ISO 18013-5 `DeviceResponse` presented to the agent's phone, with its session
  transcript, checked with `DigitalId::MdocVerifier`. It is off (`verifier_agents_mdl_proximity_enabled`)
  until the transcript is bound to the server's nonce.
- `mock_document`: typed in, for trying the flow, outside production only
  (`verifier_agents_mock_evidence_enabled`, on in development).

## Open questions

These are for Login.gov identity assurance and privacy, and nothing here assumes an answer:

- Whether an agent's attestation, with a verified chip and its photo, meets IAL2 supervised
  in-person proofing, and what the agent must check beyond the face.
- Which agencies may have agents, and the training each must certify.
- Insider fraud and coercion: an agent verifying a confederate, or a person pressed into
  consenting. Mitigations here are the roster, consent on the person's own phone, the passkey, rate
  limits and the audit trail; review of outliers by agent and location is not built.
- How long verification records are kept, and what the agency may see of them.
- The terms of the agreement with each agency.
