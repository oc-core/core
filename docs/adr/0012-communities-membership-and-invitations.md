<!--
SPDX-FileCopyrightText: 2026 Open Communities Core contributors
SPDX-License-Identifier: CC-BY-4.0
-->

# 0012 — Communities, membership and invitations

- Status: Accepted
- Date: 2026-12-09 (proposed 2026-12-08)
- Deciders: Adrian Boros

Nothing in this record is implemented yet. It describes the first implementation slice of the
core and is open for discussion in its pull request.

## Context and problem statement

The [governance policy](../specs/governance-policy.md), [privacy modes](../specs/privacy-modes.md)
and [community archive](../specs/community-archive.md) specifications say what a community is,
who may decide for it and what must never leave it. None of it is implemented. The first code
has to make a community exist, let people and organisations join and leave it, and let roles be
granted and revoked, in a way that the later parts (proposals, transfer of control, recovery,
export and moves) can build on without a rewrite.

How are communities, accounts, organisations, memberships, invitations and roles represented and
checked in the first slice, and what does the slice leave out?

## Decision drivers

- Rights come only from the community's policy (GP §5.1). The node operator holds none.
- The governance log is the authority on who holds which role, and it is append-only (GP §10).
- No read, write or enumeration crosses from one community to another, by construction.
- A private community, an expired invitation and a community the caller is not in cannot be
  told apart from something that does not exist (PM §5.1, P1 and P8).
- An application built on OCC and compiled with it calls the same functions as the JSON API,
  with its own sign-in.
- The community identifier stored by the first migration is the one that survives a move.
- Small enough for one maintainer to finish, review and test.

## Considered options

1. A domain layer with an explicit acting party, rights checked against the policy, the
   governance log written in the same transaction as each change, and a self-certifying
   community identifier from the start.
2. The same, with random identifiers now and the self-certifying identifier added before the
   first move.
3. Authorisation in the web layer (plugs and controller checks), with the domain layer trusting
   its caller.

## Decision outcome

**Option 1.**

### Identity

| # | Area | Decision |
|---|---|---|
| I1 | Community identifier | `occ:c:` followed by the lowercase base32 of the SHA-256 of the canonical inception record, as proposed in ADR 0004 (published with or before this record). The inception record commits to the policy digest at creation, an operational key and the digest of a recovery key |
| I2 | Canonical JSON | One module implements the subset of RFC 8785 that OCC's records use. It computes the inception record, policy digests (GP §3.1) and governance log entry digests (CA §8) |
| I3 | Node identifier | `occ:n:…`, by the same scheme, created once per installation |
| I4 | Keys at creation | The node holds the operational key, encrypted at rest with a key from its configuration. The recovery key is returned once to the creator and not stored. Nothing is signed with either key in this slice |
| I5 | Accounts | An account is what signs in. In this slice the operator creates accounts and issues, lists and revokes bearer tokens with mix tasks. Tokens are random and stored as hashes. Passwords, e-mail and sessions are a later slice |
| I6 | Organisations | An organisation exists on the node and names the accounts that act for it (its agents). An agent acting for it is recorded with both identities (GP §5.2). Verification is out of scope (GP §13) |
| I7 | Acting party | Every domain function takes the acting party explicitly: an account, or an account acting for an organisation. Authentication belongs to the caller: the JSON API, or an application compiled with OCC |
| I8 | Inactivity | The time of each account's last authenticated action is kept, so that recovery (GP §9.1) has history when it is built |

### Communities and policy

| # | Area | Decision |
|---|---|---|
| C1 | Creation | A community is created from a policy in `individual` mode (by a person, who holds the controlling role) or `institutional` mode (by an agent for an organisation, which holds it). `shared` and `transitional` arise only from a transfer of control (GP §7), which is a later slice |
| C2 | Policy | Validated against the schema and every rule of GP §12 before anything is written. The core ships two minimal policies, one per mode, until the template mechanism of [ADR 0009](0009-modules-and-templates.md) exists |
| C3 | Privacy | Every community is created with the default setting, `private` (PM §4.4). Changing it is a later slice |
| C4 | Lifecycle | `community.update` changes the name and description; `community.close` closes the community. Nothing else changes its state |
| C5 | Governance log | Entry 1 is `policy.adopted`. Every entry carries `seq`, `prev` and the policy digest, is written in the same database transaction as the change it records, and names members only by reference (CA §8). The database refuses updates and deletes on the log |

### Membership, invitations and roles

| # | Area | Decision |
|---|---|---|
| M1 | Members | A member is a person (an account) or an organisation. The node assigns each membership a member reference (CA §4), random and never reused |
| M2 | Invitations | Issued with `membership.invite`. An invitation names the roles to grant on acceptance; naming any role also needs `role.grant`. Single use unless the issuer sets a number of uses; an expiry is required, 7 days by default and at most 30 |
| M3 | Tokens | 32 random bytes, stored as a hash, delivered by the caller (OCC sends no e-mail). Before acceptance an invitation shows nothing about the community |
| M4 | Acceptance | Re-checks at that moment that the issuer still holds the rights the invitation needs and that the 50-member rule allows it (GP §9.2). An unknown, expired, revoked, used or void invitation gets one identical answer |
| M5 | Roles | `role.grant` and `role.revoke`, refused when a role would fall below `min_holders` or rise above `max_holders`, and recorded as `role.granted` and `role.revoked`. A holding is stored so that it can later be limited to parts of a community (spaces, a later decision) without a migration of existing holdings; in this slice every holding covers the whole community |
| M6 | Leaving and removal | A member may leave at any time, except the sole holder of a controlling role with `min_holders` 1, who must transfer control first (see "More information"). `membership.remove` ends another membership. Either way the member's roles are revoked in the log, the membership is ended, and the row that maps the reference to the account is deleted; the reference stays |
| M7 | Approval rules | An action whose rule has approval type `count` or `all` is refused with `proposal_required` until proposals are implemented. Rules of type `none` apply in full |

### Isolation and the API

| # | Area | Decision |
|---|---|---|
| S1 | Scope | Every schema that belongs to a community is read and written only through a scope that carries the community identifier. A Credo check refuses `Repo` calls on those schemas outside the scoped module |
| S2 | Not found | A community that does not exist and one the caller is not a member of get the same status and body. The API lists only the caller's own communities |
| S3 | JSON API | Communities, invitations, memberships and roles over HTTP with bearer tokens, documented in `docs/api.md` |

### Consequences

- Good: the identifier never changes, so the archive, the log and any later move refer to the
  same community from the first row.
- Good: an application compiled with OCC gets the same checks as the API, because the checks are
  in the domain functions.
- Good: who holds which role can be replayed from the log alone, as the specification requires.
- Bad: the creator must keep a recovery key shown once. Losing it is accepted for now and stated
  in the API reference.
- Bad: no sign-in a person can use; a client needs a later slice.
- Bad: a community with an approval rule on a membership action can't use that action until
  proposals exist.

## Pros and cons of the options

**Option 2, random identifiers first.** Pro: starts sooner and leaves the identifier design
open. Con: every stored reference changes when the identifier is introduced, and archives
written before it cannot be continued.

**Option 3, checks in the web layer.** Pro: the familiar Phoenix pattern. Con: an application
calling the domain directly, or a later adapter, would bypass every check, which the privacy
modes specification forbids (PM §5.1: checked in the domain model).

## More information

Two points for version 0.2 of the governance policy specification, found while writing this
record:

1. GP §4.1 makes leaving a right that no policy can remove; GP §5 refuses any action that leaves
   a role below `min_holders`. For the sole holder of a controlling role the two conflict. This
   record refuses the leaving until control is transferred; the specification should say which
   rule wins.
2. The governance log has no entry for a membership starting or ending, so the member count of
   GP §9.2 cannot be replayed from the log. Proposed: `membership.started` and
   `membership.ended`, with the member reference only.

Not in this slice: proposals and approval rules (GP §6), delegation (GP §5.3), transfer of
control and transitional mode (GP §7.4, §8), recovery (GP §9), requests to join
(`membership.admit`), privacy changes, federation, export and import, participant profiles
([ADR 0008](0008-participant-profiles-and-grants.md)), modules and templates
([ADR 0009](0009-modules-and-templates.md)), spaces and role holdings limited to them, and key rotation and hosting assignments.

Tests that will accompany the implementation, from the [test plan](../test-plan.md):

- N01 through the API: two communities on one node, no read, write or enumeration across them,
  including with a crafted identifier; a query without a scope fails the checks.
- N03 for this slice: create, invite, accept, leave on a node with no outbound network, with no
  outbound request recorded.
- An expired, revoked, used or void invitation reveals nothing about the community or its
  members, and gets the same answer as an unknown one.
- One account holds a different role in each of two communities, and neither community can list
  the other or learn that the account is a member there.
- Every rule of GP §12 has a failing example; the same inception record always gives the same
  identifier and any change gives another (property tests); `min_holders`, `max_holders` and the
  50-member rule are enforced; the log refuses update and delete.
