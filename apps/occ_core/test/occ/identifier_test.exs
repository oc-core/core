# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.IdentifierTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OCC.Identifier
  alias OCC.Identifier.{Inception, Key}

  doctest OCC.Identifier.Key

  # RFC 8032 §7.1, tests 1 and 2: Ed25519 secret keys and their public keys.
  @secret_1 Base.decode16!("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
              case: :lower
            )
  @public_1 Base.decode16!("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
              case: :lower
            )
  @secret_2 Base.decode16!("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb",
              case: :lower
            )
  @public_2 Base.decode16!("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
              case: :lower
            )

  # The digest of the published individual-mode policy example (governance policy §3.1).
  @policy_digest Base.decode16!(
                   "187aff10d7237bfc72fce65e99f70371725dad4e41ba514ad2d111b65f12f57f",
                   case: :lower
                 )

  # The worked example of MADR 0004. The canonical text and the identifiers were computed
  # separately, with Python's json, hashlib and base64 modules.
  @example_community ~s({"created_at":"2026-12-09T10:00:00Z",) <>
                       ~s("governance_policy_digest":"187aff10d7237bfc72fce65e99f70371725dad4e41ba514ad2d111b65f12f57f",) <>
                       ~s("next_key_digests":["94da4aca27e9c73f9d9005a92aa3d787c19b4a389e47a5bce77ee388638d3174"],) <>
                       ~s("nonce":"000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",) <>
                       ~s("signing_keys":["ed25519:d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"],) <>
                       ~s("threshold":1,"type":"occ.community-inception"})
  @example_community_id "occ:c:kmovqhxwhvczl4tpkv6hbo5h4mauguxylfqouu6jit36hwbxtara"
  @example_node_id "occ:n:6f62t76debodzynbztbr4jpbuxeucufgb5bearbnnzmdjzo7xypa"

  defp example_opts do
    [
      created_at: ~U[2026-12-09 10:00:00Z],
      signing_keys: [@public_1],
      next_key_digests: [Key.digest(@public_2)],
      governance_policy_digest: @policy_digest,
      nonce: :binary.list_to_bin(Enum.to_list(0..31))
    ]
  end

  describe "worked example" do
    test "the RFC 8032 secret keys give their public keys through :crypto" do
      assert {@public_1, @secret_1} == :crypto.generate_key(:eddsa, :ed25519, @secret_1)
      assert {@public_2, @secret_2} == :crypto.generate_key(:eddsa, :ed25519, @secret_2)
    end

    test "community: canonical record and identifier" do
      assert {:ok, record} = Inception.community(example_opts())
      assert Inception.encode(record) == @example_community
      assert Identifier.derive(record) == @example_community_id
      assert Identifier.verify(@example_community_id, record) == :ok
    end

    test "node: canonical record and identifier" do
      opts = Keyword.delete(example_opts(), :governance_policy_digest)
      assert {:ok, record} = Inception.node(opts)
      assert Identifier.derive(record) == @example_node_id
      assert Identifier.verify(@example_node_id, record) == :ok
    end

    test "the policy digest used is the one of the published individual-mode example" do
      path =
        Path.expand("../../../../docs/specs/examples/governance-policy-individual.json", __DIR__)

      assert {:ok, @policy_digest} =
               path |> File.read!() |> Jason.decode!() |> OCC.Canonical.digest()
    end

    test "the next key digest is the SHA-256 of the written key" do
      assert Base.encode16(Key.digest(@public_2), case: :lower) ==
               "94da4aca27e9c73f9d9005a92aa3d787c19b4a389e47a5bce77ee388638d3174"
    end

    test "a received canonical record is read back and verified" do
      assert {:ok, record} = Inception.decode(@example_community)
      assert Identifier.verify(@example_community_id, record) == :ok
    end
  end

  describe "the same record gives the same identifier" do
    property "derivation is deterministic and survives encoding" do
      check all(record <- record()) do
        id = Identifier.derive(record)
        assert Identifier.derive(record) == id
        assert {:ok, decoded} = record |> Inception.encode() |> Inception.decode()
        assert Identifier.derive(decoded) == id
      end
    end

    test "the record names no node or address, so a change of host cannot change the identifier" do
      {:ok, record} = Inception.community(example_opts())
      fields = record |> Inception.to_map() |> Map.keys()
      refute Enum.any?(fields, &(&1 =~ ~r/node|host|url|endpoint|address|domain/))
    end

    test "two records built from the same inputs without a nonce differ" do
      opts = Keyword.delete(example_opts(), :nonce)
      {:ok, a} = Inception.community(opts)
      {:ok, b} = Inception.community(opts)
      refute Identifier.derive(a) == Identifier.derive(b)
    end
  end

  describe "any changed field gives a different identifier" do
    property "each field, changed alone" do
      check all(
              record <- record(),
              field <-
                member_of(~w(kind created_at signing_keys threshold next_key_digests
                               governance_policy_digest nonce)a),
              fresh <- binary(length: 32)
            ) do
        changed = change(record, field, fresh)
        assert {:ok, ^changed} = changed |> Inception.to_map() |> Inception.from_map()
        refute Identifier.derive(changed) == Identifier.derive(record)

        assert Identifier.verify(Identifier.derive(record), changed) in [
                 {:error, :mismatch},
                 {:error, :kind_mismatch}
               ]
      end
    end
  end

  describe "encoding round-trips" do
    property "struct to canonical JSON and back" do
      check all(record <- record()) do
        json = Inception.encode(record)
        assert Inception.decode(json) == {:ok, record}
        assert Inception.from_map(Inception.to_map(record)) == {:ok, record}
        assert OCC.Canonical.decode(json) == {:ok, Inception.to_map(record)}
      end
    end
  end

  describe "parse/1 and valid?/2" do
    property "every digest gives an identifier that parses back to it" do
      check all(digest <- binary(length: 32), kind <- member_of([:community, :node])) do
        prefix = if kind == :community, do: "occ:c:", else: "occ:n:"
        id = prefix <> Base.encode32(digest, case: :lower, padding: false)
        assert byte_size(id) == 58
        assert Identifier.parse(id) == {:ok, {kind, digest}}
        assert Identifier.valid?(id)
        assert Identifier.valid?(id, kind)
        refute Identifier.valid?(id, if(kind == :community, do: :node, else: :community))
      end
    end

    test "refuses every other form" do
      "occ:c:" <> body = @example_community_id

      for bad <- [
            "occ:C:" <> body,
            "OCC:c:" <> body,
            "occ:x:" <> body,
            "occ:c:" <> String.upcase(body),
            "occ:c:" <> body <> "====",
            "occ:c:" <> String.slice(body, 0, 51),
            "occ:c:" <> body <> "a",
            "occ:c:" <> String.replace(body, "k", "1", global: false),
            # same 256 bits, but the four unused trailing bits are not zero
            "occ:c:" <> String.slice(body, 0, 51) <> "b",
            "occ:c: " <> String.slice(body, 1, 51),
            "",
            nil,
            42,
            ~c"occ:c:" ++ String.to_charlist(body)
          ] do
        assert Identifier.parse(bad) == {:error, :invalid_id}, "accepted #{inspect(bad)}"
        refute Identifier.valid?(bad)
      end
    end
  end

  describe "verify/2" do
    setup do
      {:ok, community} = Inception.community(example_opts())
      {:ok, node} = Inception.node(Keyword.delete(example_opts(), :governance_policy_digest))
      %{community: community, node: node}
    end

    test "refuses the wrong kind, another record and a malformed identifier", ctx do
      assert Identifier.verify(@example_node_id, ctx.community) == {:error, :kind_mismatch}
      assert Identifier.verify(@example_community_id, ctx.node) == {:error, :kind_mismatch}

      {:ok, other} = Inception.community(Keyword.put(example_opts(), :threshold, 1))
      other = %{other | nonce: <<0::256>>}
      assert Identifier.verify(@example_community_id, other) == {:error, :mismatch}

      assert Identifier.verify("occ:c:nope", ctx.community) == {:error, :invalid_id}
    end
  end

  describe "a struct changed by hand" do
    setup do
      {:ok, record} = Inception.community(example_opts())
      %{record: record}
    end

    test "is refused by verify/2 and has no identifier", %{record: record} do
      id = Identifier.derive(record)

      for {bad, field} <- [
            {%{record | next_key_digests: Enum.map(record.signing_keys, &Key.digest/1)},
             "next_key_digests"},
            {%{record | threshold: 0}, "threshold"},
            {%{record | signing_keys: []}, "signing_keys"},
            {%{record | governance_policy_digest: nil}, "governance_policy_digest"},
            {%{record | kind: :node}, "governance_policy_digest"},
            {%{record | kind: :space}, "type"},
            {%{record | created_at: %{record.created_at | utc_offset: 3600}}, "created_at"},
            {%{record | created_at: %{record.created_at | month: 2, day: 31}}, "created_at"},
            {%{record | created_at: %{record.created_at | hour: 25}}, "created_at"},
            {%{record | signing_keys: [@public_1 | @public_2]}, "signing_keys"},
            {%{record | next_key_digests: [Key.digest(@public_2) | :x]}, "next_key_digests"}
          ] do
        assert Identifier.verify(id, bad) == {:error, {:invalid, field}}
        assert Inception.validate(bad) == {:error, {:invalid, field}}

        error = assert_raise ArgumentError, fn -> Identifier.derive(bad) end
        assert error.message == "invalid inception record: #{field}"
        assert_raise ArgumentError, fn -> Inception.encode(bad) end
      end
    end
  end

  describe "building refuses invalid records" do
    test "keys, threshold, digests, policy and nonce" do
      {:ok, _} = Inception.community(example_opts())

      cases = [
        {[signing_keys: []], "signing_keys"},
        {[signing_keys: nil], "signing_keys"},
        {[signing_keys: [@public_1, @public_1]], "signing_keys"},
        {[signing_keys: ["ed25519:" <> Base.encode16(@public_1, case: :lower)]], "signing_keys"},
        {[signing_keys: [<<1, 2, 3>>]], "signing_keys"},
        {[signing_keys: [@public_1 | @public_2]], "signing_keys"},
        {[threshold: 0], "threshold"},
        {[threshold: 2], "threshold"},
        {[threshold: 1.0], "threshold"},
        {[next_key_digests: []], "next_key_digests"},
        {[next_key_digests: [Key.digest(@public_2), Key.digest(@public_2)]], "next_key_digests"},
        {[next_key_digests: [Key.digest(@public_1)]], "next_key_digests"},
        {[governance_policy_digest: nil], "governance_policy_digest"},
        {[governance_policy_digest: Base.encode16(@policy_digest)], "governance_policy_digest"},
        {[nonce: <<0::128>>], "nonce"},
        {[created_at: "2026-12-09T10:00:00Z"], "created_at"},
        {[created_at: ~N[2026-12-09 10:00:00]], "created_at"},
        {[created_at: %{~U[2026-12-09 10:00:00Z] | utc_offset: 3600}], "created_at"},
        {[created_at: %{~U[2026-12-09 10:00:00Z] | std_offset: 3600}], "created_at"},
        {[created_at: %{~U[2026-02-28 10:00:00Z] | day: 31}], "created_at"},
        {[created_at: %{~U[2025-02-28 10:00:00Z] | day: 29}], "created_at"},
        {[created_at: %{~U[2026-12-09 10:00:00Z] | month: 13}], "created_at"},
        {[created_at: %{~U[2026-12-09 10:00:00Z] | day: 0}], "created_at"},
        {[created_at: %{~U[2026-12-09 10:00:00Z] | hour: 25}], "created_at"},
        {[created_at: %{~U[2026-12-09 10:00:00Z] | minute: -5}], "created_at"},
        {[created_at: %{~U[2026-12-09 23:59:59Z] | second: 60}], "created_at"},
        {[created_at: %{~U[2026-12-09 10:00:00Z] | month: nil}], "created_at"},
        {[created_at: %{~U[2026-12-09 10:00:00Z] | year: 2026.0}], "created_at"}
      ]

      for {change, field} <- cases do
        assert Inception.community(Keyword.merge(example_opts(), change)) ==
                 {:error, {:invalid, field}},
               "accepted #{inspect(change)}"
      end
    end

    test "a node record has no policy digest" do
      assert Inception.node(example_opts()) == {:error, {:invalid, "governance_policy_digest"}}
    end

    test "created_at is truncated to the second" do
      opts = Keyword.put(example_opts(), :created_at, ~U[2026-12-09 10:00:00.123456Z])
      assert {:ok, record} = Inception.community(opts)
      assert Inception.to_map(record)["created_at"] == "2026-12-09T10:00:00Z"
    end
  end

  describe "reading refuses invalid records" do
    setup do
      {:ok, record} = Inception.community(example_opts())
      %{map: Inception.to_map(record)}
    end

    test "fields in a form other than the one encode/1 writes", %{map: map} do
      cases = [
        {"type", "occ.space-inception"},
        {"created_at", "2026-12-09T10:00:00.000Z"},
        {"created_at", "2026-12-09T10:00:00+00:00"},
        {"created_at", "2026-12-09t10:00:00z"},
        {"created_at", "2026-02-30T10:00:00Z"},
        {"created_at", 1_765_274_400},
        {"signing_keys", ["ED25519:" <> Base.encode16(@public_1, case: :lower)]},
        {"signing_keys", ["ed25519:" <> Base.encode16(@public_1)]},
        {"signing_keys", "ed25519:" <> Base.encode16(@public_1, case: :lower)},
        {"threshold", "1"},
        {"next_key_digests", [Base.encode16(Key.digest(@public_2))]},
        {"governance_policy_digest", Base.encode16(@policy_digest)},
        {"nonce", String.duplicate("AB", 32)},
        {"nonce", nil},
        {"signing_keys", [Key.encode(@public_1) | "x"]},
        {"next_key_digests", [Base.encode16(Key.digest(@public_2), case: :lower) | "x"]}
      ]

      for {field, value} <- cases do
        assert {:error, {:invalid, _}} = Inception.from_map(Map.put(map, field, value)),
               "accepted #{field}: #{inspect(value)}"
      end
    end

    test "extra and missing fields", %{map: map} do
      assert Inception.from_map(Map.put(map, "node", "a.example")) == {:error, :unexpected_fields}
      assert Inception.from_map(Map.delete(map, "nonce")) == {:error, :unexpected_fields}

      node_map = %{map | "type" => "occ.node-inception"}
      assert Inception.from_map(node_map) == {:error, :unexpected_fields}
      assert Inception.from_map(Map.delete(map, "type")) == {:error, {:invalid, "type"}}
      assert Inception.from_map([]) == {:error, {:invalid, "type"}}
    end

    test "non-canonical text" do
      json = Inception.encode(elem(Inception.community(example_opts()), 1))
      spaced = String.replace(json, ~s(","), ~s(", "))
      assert {:error, %OCC.Canonical.Error{reason: :not_canonical}} = Inception.decode(spaced)
    end
  end

  describe "keys" do
    test "a generated key pair hides its private half from inspect" do
      key = Key.generate()
      assert byte_size(key.public) == 32 and byte_size(key.private) == 32
      refute inspect(key) =~ "private"
      refute inspect(key, limit: :infinity, binaries: :as_binaries) =~ inspect(key.private)
    end

    test "decode/1 accepts only what encode/1 writes" do
      assert Key.decode(Key.encode(@public_1)) == {:ok, @public_1}
      assert Key.decode("ed25519:" <> Base.encode16(@public_1)) == :error
      assert Key.decode("x25519:" <> Base.encode16(@public_1, case: :lower)) == :error
      assert Key.decode(nil) == :error
    end
  end

  # Generators and helpers

  defp record do
    gen all(
          kind <- member_of([:community, :node]),
          n_keys <- integer(1..4),
          keys <- uniq_list_of(binary(length: 32), length: n_keys),
          threshold <- integer(1..n_keys),
          next <- uniq_list_of(binary(length: 32), min_length: 1, max_length: 4),
          policy <- binary(length: 32),
          nonce <- binary(length: 32),
          seconds <- integer(0..4_102_444_799)
        ) do
      opts = [
        created_at: DateTime.from_unix!(seconds),
        signing_keys: keys,
        threshold: threshold,
        next_key_digests: next,
        nonce: nonce
      ]

      {:ok, record} =
        case kind do
          :community -> Inception.community([governance_policy_digest: policy] ++ opts)
          :node -> Inception.node(opts)
        end

      record
    end
  end

  defp change(record, :kind, fresh) do
    case record.kind do
      :community -> %{record | kind: :node, governance_policy_digest: nil}
      :node -> %{record | kind: :community, governance_policy_digest: fresh}
    end
  end

  defp change(record, :created_at, _fresh),
    do: %{record | created_at: DateTime.add(record.created_at, 1)}

  defp change(record, :signing_keys, fresh),
    do: %{record | signing_keys: [differ(fresh, record.signing_keys) | record.signing_keys]}

  defp change(%{threshold: t, signing_keys: keys} = record, :threshold, fresh) do
    if t < length(keys),
      do: %{record | threshold: t + 1},
      else: %{record | threshold: t + 1, signing_keys: [differ(fresh, keys) | keys]}
  end

  defp change(record, :next_key_digests, fresh),
    do: %{record | next_key_digests: [differ(fresh, record.next_key_digests)]}

  defp change(%{kind: :node} = record, :governance_policy_digest, fresh),
    do: change(record, :nonce, fresh)

  defp change(record, :governance_policy_digest, fresh),
    do: %{record | governance_policy_digest: differ(fresh, [record.governance_policy_digest])}

  defp change(record, :nonce, fresh), do: %{record | nonce: differ(fresh, [record.nonce])}

  defp differ(candidate, existing) do
    if candidate in existing, do: :crypto.hash(:sha256, candidate), else: candidate
  end
end
