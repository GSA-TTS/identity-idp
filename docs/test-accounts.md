# Test accounts in production

A test account signs in to the real Login.gov and hands a partner a made-up person, so a partner can try a whole task in production, such as setting up an IRS payment plan, without a real person's information.

It is off by default. With the default configuration no partner accepts a test identity, and nobody can be enrolled.

## How it works

1. Someone makes a new account at Login.gov, with their own email address and authentication methods.
2. An operator enrolls it with `bin/test-account`, naming an owner, an end date and a reason, and gives it one of the test identities: a person from [the public list](test-personas.md), or one added in configuration.
3. They go to a partner that accepts test accounts and sign in. In place of identity verification they see who they are about to be, marked as a test, and continue.
4. The partner gets the made-up person in the usual claims, plus signed claims that say this is a test.

There is no typing in a test number. The identity belongs to the enrollment, so knowing a test number gets nobody anything.

## Which numbers

`TestIdentity::NEVER_ISSUED_NUMBER` accepts only numbers with `00` as the fourth and fifth digits.

- **SSN:** the Social Security Administration never assigns one with `00` there ([POMS RM 10201.035](https://secure.ssa.gov/POMS.NSF/lnx/0110201035), [randomization FAQ](https://www.ssa.gov/employer/randomizationfaqs.html)).
- **ITIN:** every ITIN begins with 9, and the IRS publishes the ranges for those two digits as 50 to 65, 70 to 88, 90 to 92 and 94 to 99 ([Publication 4757](https://www.irs.gov/pub/irs-access/p4757_accessible.pdf)). `9xx-00-xxxx` is outside them.
- The IRS's own test returns use the same rule for SSNs: `00` in the fourth and fifth digits ([Publication 1436](https://www.irs.gov/pub/irs-access/p1436_accessible.pdf)). That rule is for its e-file test system, not for production.

We found no published set of SSNs or ITINs that either agency has reserved for testing in production. "Never issued" is a weaker promise than "reserved": an agency could start using a range. Before turning this on, ask the IRS to set aside the exact numbers to be used. If it chooses numbers that don't fit the rule, changing the rule takes a code change and a review, on purpose.

The sandbox's `900` and `666` numbers are not enough here, because `900-70-1234` could be a real person's ITIN.

Phone numbers must be 555-0100 through 555-0199, or left out.

## What the partner gets

For a request that asks for identity verification:

```json
{
  "acr": "urn:acr.login.gov:test-account",
  "ial": "urn:acr.login.gov:test-account",
  "test_account": true,
  "test_identity": { "id": "payment_plan", "number_type": "ssn" },
  "given_name": "Testy",
  "family_name": "Payer",
  "social_security_number": "123-00-4567"
}
```

- `acr` and `ial` never hold a verified value for a test account. A partner that checks for the level it asked for, and has not been changed to expect this, refuses it.
- The claims are in the signed ID token, and in the userinfo response.
- An ITIN is never put in `social_security_number`. It is in `test_identity.itin`, and only if the `social_security_number` scope was granted. Login.gov has no claim for a real ITIN yet.
- Once an account has ended, a session that is still open keeps `test_account` and loses the person.

## What keeps it apart

| Risk | What stops it |
| --- | --- |
| A test number used to get around verification | Nothing accepts a typed test number. An operator has to enroll the account |
| A test passing as a verified person | A test account never has a `Profile`. `Profile` refuses to save one for it, so `identity_verified?` stays false everywhere |
| A test reaching a partner that didn't agree | Only issuers in `test_accounts_allowed_issuers` are served. All others are refused, including for sign-in only |
| A real person's account turned into a test | Enrollment refuses an account with any profile or connected agency. It can't be undone, so a test account can't become a real one |
| Made-up people sent to proofing vendors | Identity verification and the proofing agent API refuse test accounts before any vendor is called |
| Forgotten accounts | Every one has an end date, at most `test_accounts_max_valid_days` away |
| Bad configuration | An identity with a number that could be issued, a real phone number or a missing field is treated as absent |
| Trouble of any kind | `test_accounts_enabled: false` refuses every test account at once. It doesn't turn them back into ordinary accounts |

Not counted, billed or reported as a signal:

- No `SpReturnLog` or `SpCost` rows are written for the handoff, and `SP redirect initiated` is not logged.
- Test accounts are left out of `SpUserCounts`, and don't set the times `SpActiveUserCounts` reads.
- Nothing is sent to the Attempts API or the fraud operations tracker about them.
- Every analytics event for them carries `test_account: true`.

Still counted: reports built from CloudWatch queries over sign-in events don't filter on that property yet, so a test account's password and authentication steps are in those totals. A sign-in attempt that fails is not known to belong to a test account when it is reported.

## Running it

Configuration:

```yaml
test_accounts_enabled: true
test_accounts_allowed_issuers: '["urn:gov:gsa:openidconnect:example"]'
# Only for people who aren't on the public list
test_accounts_identities: '{"payment_plan": {"first_name": "Testy", "last_name": "Payer", "dob": "1980-01-01", "address1": "1 Test Way", "city": "Exampleton", "state": "UT", "zipcode": "84000", "phone": "801-555-0100", "ssn": "123-00-4567"}}'
```

Commands:

```
bin/test-account identities
bin/test-account enroll UUID --identity casey --owner agency.tester --by login.operator --days 30 --reason LG-1
bin/test-account renew UUID --by login.operator --days 30 --reason LG-2
bin/test-account revoke UUID --by login.operator --reason LG-3
bin/test-account list
```

The owner can't be the one who enrolls or renews. `--by` is what the operator typed: the proof of who ran the command is the log of access to the server. Enrolling, renewing, revoking, each handoff and each refusal is an analytics event, and the row outlives the account.

## What the partner has to build

Login.gov can say who is signing in and that it is a test. It can't make anything behind the partner's sign-in safe to touch. For an IRS payment plan, the IRS would have to:

- **Reserve the numbers**, and have a test taxpayer under each one, with a balance due to make a plan for.
- **Accept the test claims**: take `urn:acr.login.gov:test-account` only for those numbers, and refuse one of those numbers from anyone who isn't marked as a test.
- **Stop real effects**: no real debits, mail, notices, postings, credit reporting or collections, and a way to reset the taxpayer between tests.
- **Keep it out of its own fraud models, statistics and financial reports.**
- **Decide what a test may see**, so that a test taxpayer can't look up anyone else.

Until that exists, a test account reaches the partner's first page and finds no matching taxpayer.

## Not covered

- SAML. A test account is refused at SAML partners.
- Identity verification itself. A test account skips it. To test that, use the [sandbox](https://developers.login.gov/testing/).
- Partners choosing or enrolling their own testers.

## Questions to settle before turning it on

- Will the IRS and the Social Security Administration set aside numbers for this, in writing?
- Who at Login.gov may enroll an account, and who reviews the list?
- What does each partner's agreement need to say?
- Do security and privacy reviews accept a made-up identity in the production system?
