# Verifier agents

An agency's authorized employees, with the Login with America app, can verify a person in front of
them. The agent's phone reads the person's passport chip (or receives their mobile driver's license
in person), shows the chip's signed photo beside a prompt to compare it with the person, and the
agent attests that it is them with a fresh passkey. The person then adds their Social Security
number, phone and address on their own phone, and the server runs the same resolution (SSA) and
phone checks as the proofing agent API.

## Which NIST pathway

NIST SP 800-63A-4 section 4.2.6 gives IAL2 three verification pathways, and the CSP must record
which one each verification used. This is the **non-biometric pathway, section 4.2.6.1**: a
person (the agent) visually compares the applicant's face with the portrait on the evidence (the
passport chip's signed photo, DG2). Section 4.2.6.1 allows that comparison on-site, remote
attended, or asynchronous; here it is **on-site attended**, the agent and the person in the same
place. The asynchronous option is not offered: it would also require that "the CSP SHALL
implement PAD" and passive or active document presence checks.

Each verification records `verification_pathway: non_biometric`,
`comparison_method: visual_comparison_by_agent` and `attendance: on_site`, on its row, in every
`verifier_agent_*` analytics event and in the proofing components of `ProofingAgentJob`, the same
way the digital evidence path (GSA-TTS/identity-idp#14224) records `verification_pathway`.

On-site attended proofing also puts requirements on the CSP about the physical setting and on a
way for the operator to "safely flag events for potential fraud":

- **Flagging fraud safely.** `POST /api/verifier_agent/verifications/:id/flag` with a reason
  (`face_mismatch`, `document_tampered`, `coercion_suspected`, `impersonation_suspected`,
  `other`) ends the verification at once. To the person it looks like any other cancellation, so an
  agent need not confront someone. It is recorded on the row and as `verifier_agent_fraud_flagged`.
- **The physical setting** is the agency's, and is a term of its agreement, not something the
  server can check: an agency office the agency controls, the agent able to see the person and the
  document clearly, no one else handling the agent's phone, and the agent's phone signed in only to
  the agent's own account. The location ID on each roster entry names that office.

The mailed-code option for address confirmation does not apply here: a passport has no address,
so the phone check (or another address source) is required.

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

- Confirmation that this meets section 4.2.6.1 on-site attended, and what the agent must check
  beyond the face; who receives fraud flags, and how fast.
- Which agencies may have agents, and the training each must certify.
- Insider fraud and coercion: an agent verifying a confederate, or a person pressed into
  consenting. Mitigations here are the roster, consent on the person's own phone, the passkey, rate
  limits and the audit trail; review of outliers by agent and location is not built.
- How long verification records are kept, and what the agency may see of them.
- The terms of the agreement with each agency.
