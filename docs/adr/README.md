<!--
SPDX-FileCopyrightText: 2026 Open Communities Core contributors
SPDX-License-Identifier: CC-BY-4.0
-->

# Architecture Decision Records

Decisions that affect how OCC is built, in [MADR](https://adr.github.io/madr/) format. An ADR is
immutable once accepted; a change is a new ADR that supersedes it.

| ADR | Title | Status |
|---|---|---|
| [0001](0001-technology-stack.md) | Technology stack and architectural boundaries | Accepted |
| [0004](0004-community-identifier.md) | Community and node identifiers | Accepted |
| [0006](0006-payments-module.md) | Payments as an optional module | Accepted |
| [0008](0008-participant-profiles-and-grants.md) | Participant profiles and grants | Accepted |
| [0009](0009-modules-and-templates.md) | Optional modules and community templates | Accepted |
| [0012](0012-communities-membership-and-invitations.md) | Communities, membership and invitations | Accepted |
| [0013](0013-accounts-and-api-tokens.md) | Accounts and API tokens | Proposed |

Numbers are not consecutive: a number is reserved when a decision is opened, and its record is
published here when it is ready for discussion in a pull request or once it is accepted. Numbers
0002, 0003, 0005, 0007, 0010 and 0011 are reserved for decisions whose records are not
published yet.

## Lifecycle

`Proposed` → `Accepted` (by a maintainer, after discussion in the pull request) → optionally
`Superseded by ADR-NNNN` or `Deprecated`.

## Template

```markdown
# NNNN — Title

- Status: Proposed | Accepted | Superseded by ADR-NNNN | Deprecated
- Date: YYYY-MM-DD
- Deciders: names

## Context and problem statement
## Decision drivers
## Considered options
## Decision outcome
### Consequences
## Pros and cons of the options
## More information
```
