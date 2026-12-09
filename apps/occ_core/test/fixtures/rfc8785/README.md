<!--
SPDX-FileCopyrightText: 2026 Open Communities Core contributors
SPDX-License-Identifier: CC-BY-4.0
-->

# RFC 8785 test vectors

The `input/` and `outhex/` files are the test data of the JSON Canonicalization Scheme
reference implementations, copied unchanged from
[cyberphone/json-canonicalization](https://github.com/cyberphone/json-canonicalization),
`testdata/`, at commit `32a48195b9b20fe67b1795e39e4509f14d860b45`. Copyright 2018 Anders
Rundgren, Apache License 2.0 (`LICENSES/Apache-2.0.txt`). `outhex/` holds the expected
canonical output of each input as hexadecimal bytes; upstream also has it as JSON in `output/`,
which is not copied because the hexadecimal form keeps every byte visible.

`OCC.CanonicalTest` checks every pair. `OCC.Canonical` supports integers only, so the inputs
with fractional or exponent numbers (`structures.json`, `values.json`) and the expected output
that contains them (`values.json`) are asserted as refused, not skipped.

The files are compared byte for byte: do not reformat them.
