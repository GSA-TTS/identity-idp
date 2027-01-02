# Test people for every agency

A short, public list of made-up people. Each one has a fixed name, date of birth, address and number, and a known result. It works like the test card numbers that payment companies publish: everyone knows them, and they never belong to anyone.

If each agency sets up the same people, a test can go from one agency to the next. Jordan is the same Jordan at the IRS, at Social Security and in a state's benefits system.

**No agency has agreed to this list yet.** It is a proposal. Login.gov hands these people only to partners that have agreed to take them. See [Test accounts in production](test-accounts.md).

## The people

| Person | Number | Date of birth | Who they are | What an agency should have on file |
| --- | --- | --- | --- | --- |
| Jordan Rivera (`jordan`) | SSN 555-00-1111 | 1988-04-12 | Parent and veteran | Everything is in order, and a refund is on its way |
| Casey Morgan (`casey`) | SSN 555-00-2222 | 1996-09-03 | Army sergeant | Owes money and can set up a payment plan |
| Maya Tran (`maya`) | SSN 555-00-3333 | 1994-03-22 | New to every agency | No record found |
| Rosa Delgado (`rosa`) | SSN 555-00-4444 | 1959-08-11 | Retired and raising a grandson | Gets monthly benefits |
| Ana Lima (`ana`) | ITIN 955-00-5555 | 1991-02-17 | Has an ITIN and no Social Security number | Everything is in order, and a refund is on its way |
| Mateus Okoro (`mateus`) | ITIN 955-00-6666 | 1979-11-05 | Has an ITIN and runs a small business | Owes money and can set up a payment plan |
| Taylor Brooks (`taylor`) | SSN 555-00-7777 | 1985-01-26 | Changed their name | The agency's record has the old last name, Whitfield |
| Devon Price (`devon`) | SSN 555-00-8888 | 1972-07-19 | Someone else may have used their information | The account is on hold for possible identity theft |

Addresses and phone numbers are in [`config/test_personas.yml`](../config/test_personas.yml), which software can read. The street names are made up and the phone numbers are set aside for fiction.

### Their households

These people are on the records above. They can't sign in.

| Person | Household | Number | Date of birth |
| --- | --- | --- | --- |
| Jordan | Alex Rivera, spouse | SSN 555-00-1112 | 1987-09-30 |
| Jordan | Sam Rivera, child | SSN 555-00-1113 | 2017-08-30 |
| Jordan | Mia Rivera, child | SSN 555-00-1114 | 2025-05-14 |
| Casey | Riley Morgan, spouse | SSN 555-00-2223 | 1995-12-08 |
| Rosa | Mateo Delgado, grandchild | SSN 555-00-4445 | 2018-10-02 |
| Ana | Rafa Lima, spouse | ITIN 955-00-5556 | 1990-06-21 |
| Ana | Luca Lima, child | SSN 555-00-5557 | 2024-06-04 |

## Why these numbers are safe

Every number has `00` as its fourth and fifth digits. Social Security [never assigns those](https://secure.ssa.gov/POMS.NSF/lnx/0110201035), and they are outside [the ITIN ranges the IRS publishes](https://www.irs.gov/pub/irs-access/p4757_accessible.pdf). Never issued isn't the same as reserved, so both agencies still need to set these aside.

An ITIN begins with 9, so the two ITINs here fit the form on Login.gov's own ITIN page.

## For an agency

1. Put the people you need in your production system, with the facts above. Change nothing that is listed here. Add anything else you need, such as an amount.
2. Give each person the result in the last column, in your own terms. "Owes money" can be a tax balance or an overpayment.
3. Accept these numbers only when Login.gov's signed token says it is a test, and refuse them from anyone else. The numbers are public, so knowing one must never open anything.
4. Stop real effects: no mail, payments, debits or reports about them.
5. Reset them on a schedule, because other people are using them too.

## Adding someone

Add them to `config/test_personas.yml` and to the tables here. A spec checks that the two match, and that every number is one that can't be issued. Don't change or reuse a person that agencies have already set up.

## In the sandbox

Login.gov's sandbox accepts the numbers of the eight people who can sign in, as well as its usual 900 and 666 numbers. The same person can go through identity verification there.
