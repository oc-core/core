<!--
SPDX-FileCopyrightText: 2026 Open Communities Core contributors
SPDX-License-Identifier: CC-BY-4.0
-->

# 0013 — Accounts and API tokens

- Status: Proposed
- Date: 2026-12-14
- Deciders: Adrian Boros

## Context and problem statement

[MADR 0012](0012-communities-membership-and-invitations.md) decides that an account is what
signs in, that the node operator creates accounts and issues, lists and revokes bearer tokens
with mix tasks, that tokens are random and stored as hashes (I5), that organisations act
through the accounts they designate (I6), that every domain function takes the acting party
(I7), and that the time of each account's last authenticated action is kept (I8). It leaves
open what a token looks like, how it is hashed and looked up, who the operator is as an acting
party, and how often the last action is written.

What is the format of an API token, how is it stored and checked, and how are the acting
parties of the identity context represented?

## Decision drivers

- A copy of the database must not give anyone a usable token.
- An unknown, revoked and malformed token cannot be told apart: same answer, same code path
  (privacy modes §5.1).
- A token is checked on every request, so the check must be cheap and must not let a caller
  make the node do expensive work.
- No new dependency, and no new configuration a node can get wrong.
- A leaked token should be easy to recognise, for the operator and for secret scanners.
- The node operator holds no right in a community (governance policy §5.1), so the operator must
  never be mistaken for an account.

## Considered options

For the hash and the lookup:

1. SHA-256 of the whole token, looked up by its digest through a unique index.
2. HMAC-SHA-256 of the token with a secret key from the node's configuration.
3. A password hash (Argon2id or bcrypt), with the token carrying a record identifier so that
   the record can be found before the slow comparison.
4. A token made of a record identifier and a secret; the record is found by identifier and the
   SHA-256 of the secret compared in constant time.

## Decision outcome

**Option 1.**

### Tokens

| # | Area | Decision |
|---|---|---|
| T1 | Format | `occ_` followed by 32 bytes from `:crypto.strong_rand_bytes/1` in unpadded base64url: 47 characters. The prefix carries no entropy; it lets people and secret scanners recognise a token |
| T2 | Stored | Only `SHA-256(token)`, over the whole string including the prefix, in a column checked to be 32 bytes. A unique index holds the digests of tokens in force only, so a revoked token is no more in the index than an unknown one. The token is returned once, when it is issued, and cannot be read back. Records returned to callers never carry the digest, and `inspect/1` leaves it out |
| T3 | Check | Whatever the caller presents is hashed, and one query looks for an unrevoked token with that digest. The digest found is compared again with `:crypto.hash_equals/2`. A token that is unknown, revoked, malformed or not a string takes this same path and gets `{:error, :unauthorized}` |
| T4 | Revocation | A revoked token is kept, with the time it was revoked, so that an account's list of tokens shows it. Revoking twice keeps the first time. There is no expiry in this version: a token works until it is revoked |
| T5 | Who | The operator issues tokens, and lists and revokes any account's tokens: `mix occ.token.issue`, `mix occ.token.list`, `mix occ.token.revoke`, or the same functions of `OCC.Release` through `bin/occ_core eval` on a node run as a release. An account may list and revoke its own tokens, not while acting for an organisation. A token that exists but is not the caller's gets the same answer as one that does not exist |

### Acting parties

| # | Area | Decision |
|---|---|---|
| P1 | Account | An account holds no name, e-mail address or password in this version: a random UUID and the time of its last authenticated action. `mix occ.account.create` prints the identifier |
| P2 | Actor | An authenticated account is an `OCC.Identity.Actor`, acting for itself or, as an agent, for one organisation. It comes from a token (`authenticate/1`), from an application compiled with OCC that signs the person in itself (`authenticate_account/1`), or from `act_for/2`. The actor records both identities of an agent's action |
| P3 | Operator | The operator is a separate party, `OCC.Identity.Operator`, used by the mix tasks. It is not an account and cannot be authenticated with a token, so a community function can refuse it by its type. A party that may not perform an action gets the same answer as for something that does not exist, `{:error, :not_found}`, never an exception that would carry the arguments into a crash report |
| P4 | Re-check | A function that acts for an organisation checks again that the account is still one of its agents; one that changes the organisation does so with the organisation row locked. Holding an actor grants nothing by itself |
| P5 | Last action | Written by `authenticate/1` and `authenticate_account/1` with a conditional update, at most once a minute per account. Recovery counts inactivity in days (governance policy §9.1), so a resolution of one minute is enough and a burst of requests does not write the same row each time |

### Organisations

| # | Area | Decision |
|---|---|---|
| O1 | Creation | An account acting for itself creates an organisation and becomes its first agent. The name is valid UTF-8 and, with surrounding white space removed, 1 to 200 characters, counted as code points. It has at least one visible letter, digit, punctuation mark or symbol (fillers that render blank do not count), and no control characters, line or paragraph separators, unassigned code points or invisible format characters (Unicode category Cf, which includes bidirectional controls), except the zero-width non-joiner and joiner that some scripts need |
| O2 | Agents | An agent designates and removes agents. Each designation records the account that made it, and the database refuses to delete an account that is an agent or that a designation names, until deleting accounts is designed. An organisation always keeps one agent: removing the last one is refused, under a lock, so two removals at the same time cannot both succeed |
| O3 | Answers | An organisation that does not exist and one the account is not an agent of give the same answer |

### Consequences

- Good: the database holds nothing that authenticates; a copy of it, or a debug log of its
  queries, gives no usable token.
- Good: one indexed read per request and no work that depends on what the caller sends beyond
  one SHA-256; no dependency and no secret configuration.
- Good: an unknown, a revoked and a malformed token are refused by the same query, so neither
  the answer nor the path tells them apart.
- Good: an application compiled with OCC gets the same actors and checks as the API.
- Bad: a lost token cannot be recovered; the operator issues a new one.
- Bad: no expiry; a leaked token works until it is revoked. Expiry, and tokens that an account
  issues for itself, are left for the slice that adds sign-in for people.
- Bad: the operator can issue a token for any account and act as that account, which also
  counts as the account's authenticated action for recovery. If that account is an agent, the
  operator can also designate another agent and remove the existing ones, and revoking the
  token does not undo those changes. The account sees every token issued for it in its list.
  Whether the governance policy should limit this, given that the
  operator holds no right in a community (§5.1) and recovery must not involve the operator
  (§9), is a question for the next version of the specification.
- Bad: anyone who can write to the database can add a token. Such a person controls the node
  anyway; this design protects against reading, not writing.

## Pros and cons of the options

**Option 2, HMAC with a node key.** Pro: a database copy without the key cannot even be checked
against a guessed token. Con: with 256 random bits there is nothing to guess, so the key adds no
protection, and it adds a secret every node must keep and rotate, and a way to lock every account
out by losing it.

**Option 3, a password hash.** Pro: the usual choice for secrets people choose. Con: it slows
down guessing of low-entropy secrets, and a 256-bit random token has no low entropy to protect.
It costs real CPU on every request, which a caller can use to load the node, it needs a
dependency, and the record identifier in the token adds a lookup by identifier, a branch that
differs for a well-formed and a malformed token.

**Option 4, identifier and secret.** Pro: a familiar format; the identifier makes a token easy to
revoke by its text. Con: the record is found before the secret is checked, so an existing
identifier with a wrong secret and an unknown identifier take different paths, which the
not-found rule forbids. In option 1 the digest is the key, so there is only one path; the
comparison after the read is a second check, not the one the decision rests on.

## More information

- Governance policy §5.1 (rights), §5.2 (organisations act through persons, recorded with both
  identities), §9.1 (inactivity); privacy modes §5.1.
- Passwords, e-mail, sessions, token expiry and self-service tokens are not in this version.
- The mix tasks run on the node, as the operator, and print the token on standard output only.
