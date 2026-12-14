<!--
SPDX-FileCopyrightText: 2026 Open Communities Core contributors
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Phoenix umbrella skeleton with the `occ_core` domain application and the `occ_core_web`
  JSON API application.
- Empty domain contexts documenting the boundaries: Identity, Communities, Membership,
  Governance, Policies, Portability, Federation.
- ADR-001: technology stack.
- ADR-0008: participant profiles and grants. ADR-0009: optional modules and community templates.
- ADR-0006: payments as an optional module.
- ADR-0012: communities, membership and invitations, the first implementation slice
  (accepted; nothing implemented yet).
- ADR-0004 (accepted): community and node identifiers. `occ:c:` and `occ:n:` identifiers are
  the base32 SHA-256 of a canonical inception record that commits to the signing keys, a
  threshold, the digests of the next keys and, for a community, the policy adopted at creation.
- `OCC.Canonical`: canonical JSON, the subset of RFC 8785 that OCC uses (integers only), with
  the RFC 8785 test vectors and property tests. The digests of the published specification
  examples match a separate implementation.
- `OCC.Identifier`, `OCC.Identifier.Inception` and `OCC.Identifier.Key`: build an inception
  record, derive its identifier, verify an identifier against a record, and parse identifiers.
  Nothing is stored or signed yet.
- `OCC.Identity`: accounts, API tokens, organisations and their agents (MADR 0012, I5 to I8).
  An account has no name, e-mail address or password. A token is `occ_` and 32 random bytes,
  stored only as its SHA-256 digest and shown once; an unknown, revoked or malformed token is
  refused with the same answer by the same query. Every function takes the acting party:
  `OCC.Identity.Actor` (an account, possibly acting for an organisation as its agent, recorded
  with both identities) or `OCC.Identity.Operator`. The time of each account's last
  authenticated action is kept, to the minute.
- Mix tasks for the node operator: `mix occ.account.create`, `mix occ.token.issue` (prints the
  token once), `mix occ.token.list` and `mix occ.token.revoke`; in a release, where Mix is not
  available, the same through `bin/occ_core eval` and `OCC.Release`.
- ADR-0013 (proposed): accounts and API tokens, the token format and why the digest is plain
  SHA-256.
- Test dependency: `stream_data` (Apache-2.0).
- Interoperability test plan, draft 0.1: scenario tests with identifiers and acceptance
  criteria, and a conformance group for each specification.
- Research: ActivityPub and portability, state of the field (desk research, nothing run).
- Test plan: T1 run per candidate actor type, T2 sent as `Note`, T9 covers both signature schemes.
- Governance policy specification, draft 0.1, with a JSON Schema and three example policies.
- Community archive specification, draft 0.1, with JSON Schemas and a sample archive.
- Privacy modes specification, draft 0.1, with a JSON Schema and one example setting per mode.
- Adapter capabilities specification, draft 0.1, with JSON Schemas for the capability
  declaration and the pre-flight report, three example declarations and one example report.
- Project files: licences (AGPL-3.0-or-later, CC-BY-4.0, CC0-1.0, Apache-2.0 for specification schemas), REUSE compliance,
  contributing guide with DCO and AI policy, code of conduct, security policy, governance.
- Continuous integration: format, Credo, compile with warnings as errors, tests, Sobelow,
  dependency audit, REUSE lint, DCO check.
- Automated review: CodeRabbit comments on pull requests (`.coderabbit.yaml`), pointed at the
  accepted ADRs and the specifications, with a security focus. Its comments are advisory, and
  it is configured not to approve, push commits or merge.

### Changed

- ADR-0001 accepted. The ActivityPub library stays open for a later ADR; the federation
  adapter is its own umbrella application and the core runs without it.
- Contributing: a contributor agreement is announced beside the DCO sign-off; outside code is
  not merged until it is published. Governance names the project steward, the steward's other
  role and how to ask for other licence terms.
- Security policy, code of conduct and maintainers list say how to reach a maintainer while
  the project has no address of its own.

### Fixed

- The container starts: `rel/overlays` provides `bin/server` (starts the HTTP server) and
  `bin/migrate`, the release reads `PHX_HOST`, and the Docker base images exist.
- Jobs left running by a crashed node are rescued (`Oban.Plugins.Lifeline`); the Oban migration
  is pinned to version 14.
- Request parameters holding tokens, keys and secrets are filtered from logs.
- CI runs Sobelow on both umbrella applications.
- Module documentation of Governance and Communities matches the governance policy
  specification 0.1.

[Unreleased]: https://github.com/oc-core/core/commits/main
