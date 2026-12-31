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

On-site attended proofing (section 4.2.9) also asks for a physical setting, baseline security on
every device, agents trained to notice manipulation and coercion, and "a method or mechanism to
covertly flag events for potential fraud":

- **Flagging fraud safely.** `POST /api/verifier_agent/verifications/:id/flag` with a reason
  (`face_mismatch`, `document_tampered`, `coercion_suspected`, `impersonation_suspected`,
  `other`) ends the verification at once. To the person it looks like any other cancellation, so an
  agent need not confront someone. It is recorded on the row and as `verifier_agent_fraud_flagged`.
- **The physical setting** is the agency's, and is a term of its agreement, not something the
  server can check: an agency office the agency controls, the agent able to see the person and the
  document clearly, no one else handling the agent's phone, and the agent's phone signed in only to
  the agent's own account. The location ID on each roster entry names that office.

- **Training and yearly reassessment.** Section 3.12 says agents "SHALL be trained to conduct visual
  facial image comparison", assessed on it, and "reassessed on an annual basis". Each roster entry
  has `trained_on`, the day the agent last passed. An entry with no date is refused, and after
  `verifier_agents_training_valid_days` (365) the agent is refused at the next request with
  `training_expired`, until the Partner Portal pushes a new date. The date in force is kept on each
  verification (`agent_trained_on`). The server records the date; it does not give the training or
  check it.
- **Devices the CSP controls.** Section 2.1.3 defines on-site attended proofing as one where "the
  physical location and devices are controlled by the CSP". With
  `verifier_agents_managed_device_required` (on by default) every agent request needs the
  `X-Login-Managed-Device` token that the agency's device management puts in the app's managed
  configuration. Its SHA-256 goes in the team's `managed_device_token_digests`, and a team with none
  is refused. The token is shared by an agency's phones: it shows that the agency's device management
  set the app up. It does not identify one phone or prove what is enforced on it, and someone who
  extracted it could copy it. Whether a phone the agency manages counts as controlled by the CSP is
  an open question below.
- **Collusion.** Section 3.2.1 says CSPs "SHALL implement insider threat controls to detect and
  prevent collusion". When the person submits their details, `VerifierAgents::RiskSignals` looks for:

  | Signal | Meaning | By default |
  | --- | --- | --- |
  | `shared_device` | both accounts were used in the same browser or app | stops it |
  | `shared_phone` | the person's phone number is on the agent's own account | stops it |
  | `previously_flagged` | an agent flagged this person's account before | for review |
  | `rapid_comparison` | attested within `verifier_agents_min_comparison_seconds` (5) of the read | for review |

  `verifier_agents_blocking_signals` says which stop it. A stopped verification reads as `failed`
  with `not_verified`, to both phones; the signals are only on the row and in
  `verifier_agent_subject_submitted`. None is proof of fraud: relatives share phones. A person who
  was stopped can still verify another way.
- **Review.** `rake verifier_agents:review[30]` prints a CSV with a line per agent and location for the last 30
  days: outcomes, flags, signals, and the median time to compare, with the most concerning first. It
  names agents by roster entry and nobody else. Someone has to read it: who, and how often, is open.

The mailed-code option for address confirmation does not apply here: a passport has no address,
so the phone check (or another address source) is required.

Everything is behind `verifier_agents_enabled`, which is off by default and also needs
`idv_proofing_agent_enabled`, because it runs on that pipeline.

## Who is an agent

An agency keeps a roster in the Partner Portal: a team with the permission adds named employees,
each with a Login.gov account (by UUID or confirmed email), a location ID, the day they last passed
their assessment (`trained_on`) and an expiry no more than a year away, and removes them. The Partner Portal pushes the team's whole roster to
`PUT /api/verifier_agents/roster` after every change, with the token it already uses to push
service providers (`X-LOGIN-DASHBOARD-TOKEN`). Login.gov separately decides which teams may have
agents at all, in `verifier_agents_allowed_teams`, so an agency takes part only under an agreement.

An email domain or a PIV card is not used to decide who is an agent: either says where someone
works, not that their agency authorized them to verify people. A PIV-backed sign-in could later be
required as a stronger signal.

An agent is active while their entry is linked to an account, before its expiry, trained within the
year, on an allowed team, and on a phone the agency manages. Someone on a roster who lacks one of
the last two gets `active: false` with a `reason`, `training_expired` or `device_not_managed`. Every agent request checks again, so removing someone in the Partner Portal, or the team from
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

- Whether an agency's employees, on phones and in offices the agency manages, count as proofing agents
  of the CSP with devices and a location the CSP controls. The assessor has to answer that.
- Confirmation that this meets section 4.2.6.1 on-site attended, and what the agent must check
  beyond the face; who receives fraud flags, and how fast.
- Which agencies may have agents, and who gives and certifies the training and yearly assessment.
- Insider fraud and coercion: an agent verifying a confederate, or a person pressed into
  consenting. Mitigations here are the roster, consent on the person's own phone, the passkey, rate
  limits, the risk signals and the review report. Who reads the report, and how often, and whether a
  second employee should confirm a sample of verifications.
- How long verification records are kept, and what the agency may see of them.
- The terms of the agreement with each agency.
