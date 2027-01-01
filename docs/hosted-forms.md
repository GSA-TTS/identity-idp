# Forms (pilot)

An agency can collect a form from a person through Login.gov without running a public website for
it. The agency writes the form and holds the key. Login.gov signs the person in, verifies them when
the form asks for it, and carries their answers. It can't read the answers, and it deletes them once
the agency says it has them.

It is off everywhere (`hosted_forms_enabled: false`) and nobody has approved turning it on. See
[Before this is turned on](#before-this-is-turned-on).

| Part | Where |
| --- | --- |
| Writing a form, the agency's keys, reading what came in | Partner Portal (GSA-TTS/identity-dashboard) |
| Serving the form, identity, carrying sealed answers | This repository |
| Filling the form in | The phone app (slavingia/gsa). A web page for it isn't built |

## What Login.gov can see

| Login.gov can see | Login.gov can't see |
| --- | --- |
| The form itself, which is public | Any answer, document or signature |
| Who sent a form to which agency, when, and how big it was | What an agency wrote back, or whether it was a question or a decision |
| When the agency picked it up, and when a message went each way | What the person wrote in reply |
| What it already holds about the person, which it seals to the agency if they agree | |

That rests on two things a reader should know about:

- **The person's device seals the answers.** Whoever ships that code could ship code that doesn't.
- **Login.gov hands out the agency's public key.** Whoever controls Login.gov or the Partner Portal
  could hand out a key of their own and read what is sealed to it from then on. An agency would
  notice, because it couldn't open those submissions and the statement names the key. Nothing here
  prevents it.

## The form

A form is JSON that follows the published schema,
<https://slavingia.github.io/gsa/schema/form.v1.json>. The IdP keeps it as text, byte for byte,
because a submission names it by its SHA-256.

When a form is published, the IdP checks what it has to rely on: the schema, a name, at least one
question, that it can be sent from a phone, and that every fact in it is one Login.gov has. It
doesn't check the questions or the rules. The app does, before it draws them.

What sits beside the schema, because the schema has no place for it:

| Setting | Meaning |
| --- | --- |
| `acr_values` | `urn:acr.login.gov:auth-only` (anyone who signs in) or `urn:acr.login.gov:verified` |
| `prefill` | What the form takes from the account, if the person agrees: `given_name`, `family_name`, `birthdate`, `address`, `phone`, `social_security_number`, `email`. All but `email` need `verified` |
| `retention_days` | How long sealed answers wait for the agency, from 1 to `hosted_forms_max_retention_days` |
| `sign_in_again` | Everyone proves again that it is them, whatever they signed in to before |

A published version never changes. Publishing again makes the next version, and people who already
started the older one can still send it.

Where the schema doesn't fit yet:

- Only four of its facts are Login.gov's: `FullName`, `BirthDate`, `MailingAddress` and
  `SocialSecurityNumber`. A form that asks for another one can't be published.
- It describes `MailingAddress` as confirmed by mail. Login.gov's address usually wasn't.
- It has no fact for the verified email address or phone number, which Login.gov does have. A form
  can ask to share them, and they reach the agency beside the answers, but the form can't show them.
- A form with `signers`, or that finishes in ink, with a notary or in person, can't be sent this way.
- It allows 10 MB of documents. An envelope is limited to `hosted_forms_max_envelope_bytes` (2 MB)
  here, because it is kept in the database.

## A person's side

Every endpoint is JSON. All but the first need a signed-in session, and a write needs the
`X-CSRF-Token` from the last response.

| Request | What it does |
| --- | --- |
| `GET /api/forms/:id` | The published form and its settings. No sign-in |
| `POST /api/forms/:id/submissions` | Starts one. Body: `version`, and `consent`, the list of `prefill` the person agreed to |
| `PUT /api/form_submissions/:id` | Sends the answers. Body: `device` (a public JWK) and `envelopes`. Returns the receipt, with Login.gov's statement |
| `GET /api/form_submissions` | What this person has sent, with the statements and how many messages are waiting |
| `GET /api/form_submissions/:id/messages` | What the agency wrote, still sealed, and the agency's keys |
| `PUT /api/form_submissions/:id/messages/:message_id` | Writes back. Body: `envelopes` |
| `DELETE /api/form_submissions/:id/messages/:message_id` | The phone has it, so the copy here goes |

Starting answers with the submission's `id`, the agency's client ID as `issuer`, the `subject` the
agency knows the person by, the agency's `keys` and the `prefill` values to show. The Social Security
number isn't among those: it goes to the agency and never to the phone. A start is good for
`hosted_forms_started_hours`.

A refusal is `{ "error": "..." }`, with a `url` when there is a page that fixes it.

| Starting | Status | What to do |
| --- | --- | --- |
| `unauthorized` | 401 | Sign in |
| `sign_in_again` | 403 | Sign out and in again |
| `second_factor_needed`, `password_needed`, `identity_verification_needed` | 403 | Go to `url`, then start again |
| `account_suspended` | 403 | Go to `url` |
| `consent_needed` | 422 | Ask for exactly what is in `prefill` |
| `version_changed` | 409 | Get the form again |
| `retired` | 410 | The agency closed the form |
| `not_found` | 404 | No such form, or not for this person |
| `rate_limited` | 429 | Wait |

| Sending | Status | What to do |
| --- | --- | --- |
| `keys_changed`, `identity_changed`, `start_expired` | 409 | Start again and seal again. The phone still has the answers |
| `retired` | 409 | The agency closed the form |
| `already_sent` | 409 | Something else was sent for this one. The same envelopes again get the same receipt |
| `too_large` | 413 | Send less |
| `invalid_device`, `invalid_envelope`, `invalid_signature` | 422 | A fault in the client |

## An agency's side

An agency's own system uses a [machine client](machine-clients.md) with the scope `forms` and the
audience `https://<idp>/api/agency`. It reaches only the submissions of the client its token names,
which is the client the form was published under. The Partner Portal uses its own token and adds
`issuer`.

| Request | What it does |
| --- | --- |
| `GET /api/agency/form_submissions` | What came in, oldest first, 100 at a time. Filters: `form`, `status` (`submitted`, `acknowledged`, `expired`), `after` |
| `GET /api/agency/form_submissions/:id` | Picks one up: the statement and everything sealed |
| `PUT /api/agency/form_submissions/:id/acknowledgement` | The agency has it, so Login.gov deletes the sealed answers. This can't be undone, so it has to follow a pickup |
| `GET /api/agency/form_submissions/:id/messages` | `messages`, what the person wrote back, and `sent`, whether they have what the agency wrote, with its own `copies` |
| `PUT /api/agency/form_submissions/:id/messages/:message_id` | Writes to the person. Body: `signed_by` (a key ID), `envelopes` and optionally `copies` |
| `DELETE /api/agency/form_submissions/:id/messages/:message_id` | The agency has saved it: the person's message, or its own copies |
| `PUT /api/agency/forms/:id` | Partner Portal only. Publishes a version or retires the form |
| `PUT /api/agency/form_keys` | Partner Portal only. Replaces the agency's public keys |

A message ID is a UUID that the sender makes, so sending the same message twice is safe. What an
agency sends is sealed to one phone, so the agency couldn't read it back. `copies` are the same
message sealed to each of the agency's current keys, for its own records.

| Messages, either way | Status | Why |
| --- | --- | --- |
| `closed` | 410 | The answers expired before the agency picked them up |
| `id_taken` | 409 | Another message has this ID |
| `keys_changed` | 409 | It isn't sealed to exactly who it should be. Get the keys again |
| `unknown_key` | 422 | `signed_by` isn't a key the agency had when the person started |
| `invalid_id`, `invalid_envelope`, `invalid_signature` | 422 | A fault in the client |
| `too_large` | 413 | Write less |

To take what came in, a system lists `status=submitted`, picks each one up, checks it, stores it and
then confirms it. What it confirmed drops off the list. `after` gets the rest of a long list, with
what `next` said. Start from the beginning each time rather than where the last run ended, because
two submissions that arrive together can be recorded out of order.

### Checking a submission

1. Verify `statement` with the keys at `/api/openid_connect/certs`. Require `typ`
   `form-statement+jwt`, `iss` Login.gov and `aud` your client.
2. Work out the digest of each envelope and compare it with the one in the statement. The digest is
   the base64url SHA-256 of `epk`, `salt`, `iv`, `ct` and `sig`, one per line.
3. Open your envelope. The answers say which form they are for. Compare that with `form` in the
   statement.
4. Open the identity envelope, if there is one. Those values come from Login.gov. Anything in the
   answers is what the person's device said.

| Claim | Value |
| --- | --- |
| `iss`, `aud` | Login.gov, and the agency's client |
| `sub` | The person, by the same pairwise name as when they sign in to this agency |
| `iat`, `jti` | When the answers were received, and an ID for the statement. It doesn't expire |
| `acr` | The level the form asked for, which the person met |
| `verified_at` | When they verified their identity. Only for `verified` |
| `submission` | The submission's ID |
| `form` | `id`, `version` and `digest`, the base64url SHA-256 of the definition |
| `device` | The RFC 7638 thumbprint of the key that signed the answers |
| `shared` | What the person agreed to share |
| `envelopes`, `identity` | The digest of each envelope, by the key it is sealed to |

It says who sent these answers and how they were verified. It doesn't say the answers are true, and
it doesn't say that the person signed the form in the legal sense. The agency decides what counts.

## Sealing

One envelope seals one JSON body to one P-256 key: ECDH with a key pair made for that envelope,
HKDF-SHA256, AES-256-GCM, and an ECDSA signature by the sender. `SealedEnvelope` has the details. The
app uses the same format for notices.

Each envelope is bound to a few lines of text that both ends work out and nobody sends. Something
sealed as one thing doesn't open as another.

| Sealed | By | To | Lines |
| --- | --- | --- | --- |
| Answers | The phone | Each agency key | `login-notify/reply/1`, client, subject, `form/<form>/<version>/<submission>`, device |
| Identity | Login.gov | Each agency key | `login-notify/1`, client, subject, `status`, `form/<submission>/identity`, key ID |
| Message to the person | The agency | The phone | `login-notify/1`, client, subject, `status`, `form/<submission>/<message>`, device |
| Message to the agency | The phone | Each agency key | `login-notify/reply/1`, client, subject, `form/<submission>/<message>`, device |

`device` is the thumbprint of the phone's signing key. The key the agency seals its messages to
travels *inside* the answers, as `back`, so Login.gov can't put its own in its place. `envelopes` is
always an object keyed by who each one is sealed to: a key ID, or the device.

### What is inside

Login.gov can't check any of this, so whoever opens an envelope has to.

Answers:

```json
{
  "types": "<the digest of the definition they answer>",
  "record": { "worked": true, "name": "..." },
  "documents": [{ "path": "payStub", "type": "application/pdf", "data": "<base64url>" }],
  "signed": { "words": "Everything here is true.", "at": "2027-01-04T15:00:00.000Z", "on": "2027-01-04", "also": [] },
  "back": { "kty": "EC", "crv": "P-256", "x": "...", "y": "..." }
}
```

`record` has the shape of the form's fields. `signed` has the words the person agreed to, when they
did, the day it was where they were (which is what `today` means in the form's rules), and `language`
if it wasn't English. `back` is the key to seal messages to.

Identity: the shared attributes that the account had a value for, named and written as the
user-information endpoint does.

Messages from an agency are one of these. The app shows a kind it doesn't know as something it can't
show, and never guesses.

```json
{ "kind": "note", "text": "..." }
{ "kind": "question", "ask": "...", "replies": ["Yes", "No"] }
{ "kind": "decision", "allowed": true, "why": "..." }
```

`replies` is optional: without it the person writes their own answer. A message from the person is
`{ "kind": "reply", "about": "<message ID>", "text": "..." }`.

## Keys

An agency keeps a key as one file with two private halves, one that opens and one that signs.
Login.gov gets only the public halves, and refuses a file that has a private one in it. A key's ID is
the thumbprint of the half that opens.

- **Losing the key loses what was sealed to it.** Nobody can get it back, including Login.gov. So an
  agency should also set up a spare and keep it somewhere else. Everything is sealed to both, and
  either one opens it.
- **Changing keys** affects what is sealed from then on. Keep the old file until everything sealed to
  it has been opened. Someone halfway through a form seals it again without noticing.
- **Messages to a person** have to be signed with a key the agency had when they started the form.
  Their phone doesn't trust any other.
- **A person who loses their phone** can't read replies. The agency needs another way to reach them.

## How long things are kept

| What | Kept |
| --- | --- |
| A start that is never sent | `hosted_forms_started_hours` |
| Sealed answers | Until the agency confirms, or `retention_days` |
| Sealed messages | Until the other end has them, or `retention_days` |
| An agency's copies of its own messages | Until it has saved them, or `retention_days` |
| The record of who sent which form, and when | `hosted_forms_record_days` after it was sent |

An hourly job does this whether or not the feature is on. When answers run out of time, the agency
sees the submission as `expired` in its list and the person sees the same. Nobody is emailed about it.

Deleting a Login.gov account doesn't take back what was already sent.

## Limits

- Per person: `hosted_form_submission_max_attempts` starts and `hosted_form_message_max_attempts`
  messages.
- Per form and per agency: starts a minute, in a fixed window.
- Per agency: calls a minute to its endpoints.
- Per submission: one email a day about messages the person hasn't opened.
- Per envelope: `hosted_forms_max_envelope_bytes` for answers, and `hosted_forms_max_message_bytes` for
  a message.

## Turning it on for an agency

1. Turn on `hosted_forms_enabled`, and `feature_client_credentials_enabled` if the agency's own
   system will collect.
2. Add the agency's client to `hosted_forms_allowed_issuers`. Forms come from the Partner Portal and
   not from configuration, since a definition can be 400,000 characters and agencies change and
   retire their own. This list is what Login.gov keeps control of.
3. If its own system will collect, add `forms` and the audience to its entry in
   `client_credentials_clients`.

Taking an agency off the list stops new starts at once. It can still collect what it was already
sent.

## What is logged

`hosted_form_started`, `hosted_form_submitted`, `hosted_form_picked_up`, `hosted_form_acknowledged`,
`hosted_form_message_sent`, `hosted_form_published`, `hosted_form_keys_updated` and
`hosted_form_submissions_expired`. They have the agency's client, the form, the submission, sizes and
errors, and never an answer, a name or the subject.

## Before this is turned on

Not built: a web page for filling a form in, a phone notification for a reply (a person gets an email
that says only that there is a message), a form that two people sign, and documents over the size
limit.

Not decided:

- An addition to the agency's agreement: who owns the answers, how long they may be kept, what
  Login.gov can't help with, and billing. Nothing here is billed or counted.
- A privacy impact assessment and any change to the system of records notice.
- Whether the Social Security number may be shared this way, as it is at sign-in.
- Whether a form may ask for a facial match. It can't now.
- Whether someone can take a form back before the agency picks it up.
- How long the key that signed a statement stays published. An agency should check statements when it
  collects.
- Where sealed answers are held. They are in the main database, once for each of the agency's keys,
  which suits answers in words. Documents belong in object storage.
- An outside review of the cryptography.
