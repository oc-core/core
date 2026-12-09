<!--
SPDX-FileCopyrightText: 2026 Open Communities Core contributors
SPDX-License-Identifier: CC-BY-4.0
-->

# 0004 — Community and node identifiers

- Status: Proposed
- Date: 2026-12-09
- Deciders: Adrian Boros

## Context and problem statement

A community on OCC is meant to outlive the node that hosts it: it can move to another node with
its policy, its governance log and its members ([community archive](../specs/community-archive.md)
§10), and test N02 of the [test plan](../test-plan.md) requires that its identifier does not
change when it does. The first database table that stores a community stores its identifier, so
the format has to be fixed before that table exists.

If a node simply issues an identifier, the node is the authority over it: nobody can tell a
genuine continuation of the community on another node from a copy, and nothing is left to
prove continuity once the original node is gone.

What is a community's identifier, who has authority over it, and how is it checked without a
central service? Nodes need an identifier too, and the same answer should serve both.

## Decision drivers

- The identifier survives a change of host and the loss of the node that created it.
- Anyone holding the right document can check an identifier, offline, with no registry,
  directory, domain name or particular node.
- Authority over the identifier rests with keys that the community controls, not with the node
  that created it.
- Keys can be replaced later. The keys that will replace the first ones are committed to at
  creation, so that holding the current key is not enough to choose its successor.
- One digest scheme across OCC: the specifications already define the digest of a policy, a
  privacy setting, an adapter declaration and a governance log entry as the SHA-256 of its
  RFC 8785 canonical form.
- Standard cryptography from the platform (`:crypto` in Erlang/OTP), and a format a second
  implementation can reproduce from this record alone.
- Short, and usable in a URL path without escaping.

## Considered options

1. A random opaque identifier (for example a UUIDv7) issued by the node.
2. A self-certifying identifier: the digest of an inception record that commits to the
   community's keys and to the digests of its next keys.
3. A `did:web` identifier on a domain the community owns.
4. An identifier registered with a directory service, in the style of `did:plc`.
5. A bare public key as the identifier.

## Decision outcome

**Option 2**, with the following parts. They are implemented in `OCC.Canonical`,
`OCC.Identifier`, `OCC.Identifier.Inception` and `OCC.Identifier.Key`.

### Canonical JSON

OCC uses a subset of the JSON Canonicalization Scheme,
[RFC 8785](https://www.rfc-editor.org/rfc/rfc8785):

- object members are sorted by the UTF-16 code units of their names (RFC 8785 §3.2.3);
- strings are escaped as RFC 8785 §3.2.2.2 requires: `"` and `\` are escaped, the five control
  characters with a short form use it (`\b`, `\t`, `\n`, `\f`, `\r`), the other characters
  below U+0020 are written `\u00xx` with lowercase hexadecimal digits, and every other
  character is written as it is. Unicode noncharacters (such as U+FFFF) are accepted and
  written as they are, as other RFC 8785 implementations do; surrogates cannot occur in valid
  text and are refused;
- no whitespace between tokens;
- **numbers are integers from -(2^53 - 1) to 2^53 - 1 only.** A number with a fraction or an
  exponent is refused, even when its value is whole (`56.0`), and so is an integer outside that
  range.

Every integer in that range has exactly one IEEE 754 double, so for documents in the subset the
result is byte for byte what a full RFC 8785 implementation produces. Refusing other numbers
removes the one hard part of RFC 8785, the serialisation of doubles, and no OCC document needs a
fraction. The published examples of the specifications contain integers only, and their digests
match a separate implementation (conformance groups, part d).

A document with a number outside the subset has no OCC digest: computing it fails, and the
document is refused where its digest is needed. The specifications define their digests with
the whole of RFC 8785 and their schemas allow such numbers (for example `2.0` for an integer, or
any number in an extension); their next versions should require integers in this range, so
that a document valid under a schema always has a digest.

An inception record, whose digest is an identifier, is accepted only if its text is already
canonical. Any other spelling of the same data (whitespace, member order, another escape, a
duplicate member, `-0`) is refused, so that an accepted record has exactly one identifier.
Other documents, such as a policy in a community archive, are parsed and then canonicalised.
Wherever a document is parsed for a digest, a member name that occurs twice in one object is
refused: RFC 8785 takes I-JSON ([RFC 7493](https://www.rfc-editor.org/rfc/rfc7493)) as input,
which forbids it, and parsers disagree on which of the two values to keep.

### The inception record

The inception record of a community is a JSON object with exactly these members:

| Member | Content |
|---|---|
| `type` | `occ.community-inception` |
| `created_at` | the time of creation in UTC, whole seconds, written `YYYY-MM-DDTHH:MM:SSZ` |
| `signing_keys` | the keys that may act for the community now: one or more Ed25519 public keys ([RFC 8032](https://www.rfc-editor.org/rfc/rfc8032)), each written `ed25519:` and 64 lowercase hexadecimal digits; no duplicates |
| `threshold` | how many of `signing_keys` must sign: an integer from 1 to their number |
| `next_key_digests` | the pre-rotation commitment: one or more digests of the keys that will replace `signing_keys`; no duplicates, and none of them the digest of a current signing key |
| `governance_policy_digest` | the digest of the [governance policy](../specs/governance-policy.md) adopted at creation (§3.1) |
| `nonce` | 32 random bytes, so that two communities created with the same keys and policy in the same second still differ |

Digests and the nonce are written as 64 lowercase hexadecimal digits, as the specifications write
digests. The digest of a key is the SHA-256 of its written form (`ed25519:…`), so it also fixes
the algorithm. No other member is allowed, and each member has exactly one accepted spelling.
A later format of the record gets a new `type` value; a record of an unknown type is refused.

The order of `signing_keys` and of `next_key_digests` is significant: it is the order the
creator gave, and the identifier covers it, so the same keys in another order make another
record. A signing key is any 32 bytes in the written form; the record does not check that
they encode a point of the curve. A key that does not can never produce a valid signature, so
the check belongs to signature verification, which a later decision specifies; a record that
is valid now stays valid.

`created_at` records what the creator stated; it is not a proof of time. It is a real date
and time of the proleptic Gregorian calendar between the years 0000 and 9999; a leap second
(`:60`) is not accepted. The policy digest is
the policy at creation: amending the policy later does not change the identifier.

### The identifier

```text
CommunityID = "occ:c:" + base32(sha256(canonical(community inception record)))
NodeID      = "occ:n:" + base32(sha256(canonical(node inception record)))
```

`base32` is the alphabet of [RFC 4648](https://www.rfc-editor.org/rfc/rfc4648) §6 in lowercase,
without padding. An identifier is therefore 58 characters: the prefix and 52 characters for the
256-bit digest. Only that exact form is accepted: uppercase, padding, another length and a final
character whose four unused bits are not zero are refused, so two different strings never name
the same community.

To check an identifier, take the record, refuse it unless it is canonical and valid, compute
the identifier and compare. No identifier is derived from a record that is not valid. The
record's `type` must match the prefix: a node record never verifies a community identifier.

### Node identifiers

A node has an identifier by the same scheme, created once per installation. Its record has
`type` `occ.node-inception` and the same members as a community record, except
`governance_policy_digest`, which a node record does not have.

### Key custody in this version

The inception record of a community created by this version commits to one operational key
and to the digest of one recovery key, with a threshold of 1:

- **The hosting node holds the operational key** (the signing key), encrypted at rest, and acts
  with it for the community. **The node is trusted.** Nothing in this version stops the operator
  of the hosting node from using that key to act for the community without its agreement.
- **The creator holds the recovery key**, whose digest is the only entry of `next_key_digests`.
  The node shows it to the creator once and does not store it. It is the key that will let the
  community replace the operational key and leave a node that has disappeared or misbehaves,
  once key rotation is specified. A community whose recovery key is lost cannot do that.
- Nothing is signed with either key in this version. The identifier exists so that the format
  is final before anything stores it.

Moving the operational key to the community's own administrators, with several keys and a
higher threshold, is possible with the same record format and is left to a later decision.

### Worked example

With the public keys of RFC 8032 §7.1, test 1 as the operational key and test 2 as the
recovery key, the digest of the individual-mode example policy, the nonce `00 01 … 1f` and
the time `2026-12-09T10:00:00Z`, the canonical community record is (one line, broken here):

```text
{"created_at":"2026-12-09T10:00:00Z",
"governance_policy_digest":"187aff10d7237bfc72fce65e99f70371725dad4e41ba514ad2d111b65f12f57f",
"next_key_digests":["94da4aca27e9c73f9d9005a92aa3d787c19b4a389e47a5bce77ee388638d3174"],
"nonce":"000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",
"signing_keys":["ed25519:d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"],
"threshold":1,"type":"occ.community-inception"}
```

and its identifier is `occ:c:kmovqhxwhvczl4tpkv6hbo5h4mauguxylfqouu6jit36hwbxtara`. The node
record with the same keys, nonce and time has the identifier
`occ:n:6f62t76debodzynbztbr4jpbuxeucufgb5bearbnnzmdjzo7xypa`. The test suite checks both
against values computed with a separate implementation.

### Later decisions

These are needed before a community can move with its identifier and are not decided here:

- **Key rotation**: the key event log that reveals a committed next key, names the keys after
  it and chains to the inception record; how a rotation recovers from a stolen operational key;
  whether the threshold of the next keys is committed in advance.
- **Hosting assignments**: how a community states, with its keys, which node hosts it, so
  that two nodes cannot both act for it.
- **Resolution**: how a client or a node finds the current host of an identifier, without a
  mandatory directory.
- Whether to express the identifiers as a DID method, once the format has been stable for a
  while.

### Consequences

- Good: the identity of a community does not depend on its host, and the same identifier can
  be checked on any node, offline. Nodes are identified by the same code.
- Good: one canonical JSON module computes every digest in OCC.
- Good: the next keys are committed from the first record, so rotation can be added without
  changing any identifier already issued.
- Bad: an identifier is checked only with its inception record, so the record has to travel
  with it. The community archive (0.1) carries the identifier as an opaque string; a later
  version should carry the inception record too.
- Bad: identifiers are not readable by people. Names and handles are separate and can change.
- Bad: in this version the hosting node holds the operational key and is trusted; the
  cryptography protects against third parties and, once rotation exists, against losing the
  node, but not against a dishonest operator.
- Bad: the recovery key is one more thing for a community's creator to keep. Losing it is
  accepted in this version.
- Neutral: OCC documents cannot carry fractional numbers. None of the current specifications
  needs them.

## Pros and cons of the options

### 1. Random opaque identifier issued by the node

- Good: simplest; no keys.
- Bad: the node is the authority. After a move nothing proves that the community on the new
  node is the same one, and if the original node is gone nothing can.

### 2. Self-certifying identifier with pre-rotation (chosen)

The identifier is the digest of a record that commits to the current keys and to the digests of
the next ones, the pattern of self-addressing identifiers and pre-rotation in KERI. Only the
pattern is used, not the rest of that system (witnesses, watchers).

- Good: checkable by anyone with the record; survives the loss of its node; rotation is
  possible and its keys are fixed in advance; no infrastructure.
- Bad: needs an exact canonical form, a record to travel with the identifier, and keys to
  explain to the people who create communities.

### 3. `did:web` on a community domain

- Good: a known standard; readable.
- Bad: authority belongs to whoever controls the domain and its DNS; most communities have no
  domain. Possible later as an alias that points to the identifier.

### 4. Identifier registered with a directory service (`did:plc` style)

- Good: rotation and recovery are worked out; resolution is easy.
- Bad: needs one directory operator that every node depends on, which OCC avoids.

### 5. A bare public key

- Good: simplest self-certifying form.
- Bad: no rotation: losing the key, or having it stolen, ends the identity.

## More information

- RFC 8785, JSON Canonicalization Scheme: <https://www.rfc-editor.org/rfc/rfc8785>. Its
  published test vectors are part of the test suite.
- RFC 4648, base32: <https://www.rfc-editor.org/rfc/rfc4648>
- RFC 8032, Ed25519: <https://www.rfc-editor.org/rfc/rfc8032>
- KERI, self-addressing identifiers and pre-rotation:
  <https://trustoverip.github.io/tswg-keri-specification/>
- W3C DID Core: <https://www.w3.org/TR/did-core/>; `did:web`:
  <https://w3c-ccg.github.io/did-method-web/>; `did:plc`: <https://web.plc.directory/spec/v0.1/did-plc>
- [0012](0012-communities-membership-and-invitations.md), decisions I1 to I4: where communities
  and nodes get their identifiers and keys.
