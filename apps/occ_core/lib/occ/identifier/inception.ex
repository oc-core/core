# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identifier.Inception do
  @moduledoc """
  The inception record of a community or a node (MADR 0004): the document whose digest is the
  identifier.

  A community record, as JSON before canonicalisation:

      {
        "type": "occ.community-inception",
        "created_at": "2026-12-09T10:00:00Z",
        "signing_keys": ["ed25519:<64 hex>"],
        "threshold": 1,
        "next_key_digests": ["<64 hex>"],
        "governance_policy_digest": "<64 hex>",
        "nonce": "<64 hex>"
      }

  A node record has `"type": "occ.node-inception"` and no `governance_policy_digest`.

  | Field | Rule |
  |---|---|
  | `type` | `occ.community-inception` or `occ.node-inception` |
  | `created_at` | UTC, whole seconds, written `YYYY-MM-DDTHH:MM:SSZ` |
  | `signing_keys` | at least one Ed25519 public key (`OCC.Identifier.Key`), no duplicates |
  | `threshold` | an integer from 1 to the number of signing keys |
  | `next_key_digests` | at least one digest of a next key (`OCC.Identifier.Key.digest/1`), no duplicates, none of them the digest of a signing key |
  | `governance_policy_digest` | community only: the digest of the policy adopted at creation (governance policy §3.1) |
  | `nonce` | 32 random bytes, so that two records with the same keys, policy and time differ |

  Hexadecimal is lowercase. The order of the two lists is significant and kept. No other field
  is allowed. A later format of the record gets a new
  `type`.

  In the struct, keys, digests and the nonce are raw binaries and `created_at` is a
  `DateTime`; `to_map/1` and `encode/1` give the JSON form.
  """

  alias OCC.Canonical
  alias OCC.Identifier.Key

  @types %{community: "occ.community-inception", node: "occ.node-inception"}
  @kinds Map.new(@types, fn {kind, type} -> {type, kind} end)

  @common_fields ~w(type created_at signing_keys threshold next_key_digests nonce)
  @fields %{
    community: Enum.sort(["governance_policy_digest" | @common_fields]),
    node: Enum.sort(@common_fields)
  }

  @type kind :: OCC.Identifier.kind()
  @type digest :: <<_::256>>

  @type t :: %__MODULE__{
          kind: kind(),
          created_at: DateTime.t(),
          signing_keys: [Key.public_key(), ...],
          threshold: pos_integer(),
          next_key_digests: [digest(), ...],
          governance_policy_digest: digest() | nil,
          nonce: <<_::256>>
        }

  @typedoc "Why a record is refused: the field at fault, or extra and missing fields."
  @type error :: {:invalid, String.t()} | :unexpected_fields | Canonical.Error.t()

  @enforce_keys [:kind, :created_at, :signing_keys, :threshold, :next_key_digests, :nonce]
  defstruct [
    :kind,
    :created_at,
    :signing_keys,
    :threshold,
    :next_key_digests,
    :governance_policy_digest,
    :nonce
  ]

  @doc """
  Builds and validates a community inception record.

  Options: `:signing_keys` (raw public keys), `:next_key_digests` (from
  `OCC.Identifier.Key.digest/1`) and `:governance_policy_digest` (32 bytes, from
  `OCC.Canonical.digest/1`) are required. `:threshold` defaults to 1, `:created_at` to now
  (truncated to the second) and `:nonce` to 32 random bytes.
  """
  @spec community(keyword()) :: {:ok, t()} | {:error, error()}
  def community(opts), do: build(:community, opts)

  @doc "Builds and validates a node inception record. Options as `community/1`, without a policy."
  @spec node(keyword()) :: {:ok, t()} | {:error, error()}
  def node(opts) do
    if Keyword.has_key?(opts, :governance_policy_digest),
      do: {:error, {:invalid, "governance_policy_digest"}},
      else: build(:node, opts)
  end

  defp build(kind, opts) do
    created_at = Keyword.get_lazy(opts, :created_at, &DateTime.utc_now/0)

    record = %__MODULE__{
      kind: kind,
      created_at: truncate(created_at),
      signing_keys: Keyword.get(opts, :signing_keys),
      threshold: Keyword.get(opts, :threshold, 1),
      next_key_digests: Keyword.get(opts, :next_key_digests),
      governance_policy_digest: Keyword.get(opts, :governance_policy_digest),
      nonce: Keyword.get_lazy(opts, :nonce, fn -> :crypto.strong_rand_bytes(32) end)
    }

    with :ok <- validate(record), do: {:ok, record}
  end

  defp truncate(%DateTime{} = datetime), do: DateTime.truncate(datetime, :second)
  defp truncate(other), do: other

  @doc """
  The JSON form of a record, as a map with string keys.

  Raises `ArgumentError`, naming the field only, if the struct is not a valid record (it was
  built or changed by hand rather than by `community/1`, `node/1` or `decode/1`).
  """
  @spec to_map(t()) :: %{String.t() => term()}
  def to_map(%__MODULE__{} = record) do
    case validate(record) do
      :ok -> unchecked_map(record)
      {:error, {:invalid, field}} -> raise ArgumentError, "invalid inception record: #{field}"
    end
  end

  defp unchecked_map(record) do
    map = %{
      "type" => Map.fetch!(@types, record.kind),
      "created_at" => DateTime.to_iso8601(record.created_at),
      "signing_keys" => Enum.map(record.signing_keys, &Key.encode/1),
      "threshold" => record.threshold,
      "next_key_digests" => Enum.map(record.next_key_digests, &hex/1),
      "nonce" => hex(record.nonce)
    }

    case record.kind do
      :community -> Map.put(map, "governance_policy_digest", hex(record.governance_policy_digest))
      :node -> map
    end
  end

  @doc """
  The canonical JSON of a record (`OCC.Canonical`): the bytes its identifier digests. Raises
  like `to_map/1` for an invalid struct.
  """
  @spec encode(t()) :: binary()
  def encode(%__MODULE__{} = record), do: record |> to_map() |> Canonical.encode!()

  @doc """
  Reads a record from its canonical JSON. Text that is not canonical is refused, so a record
  that is accepted has exactly one identifier.
  """
  @spec decode(binary()) :: {:ok, t()} | {:error, error()}
  def decode(json) when is_binary(json) do
    with {:ok, map} <- Canonical.decode(json), do: from_map(map)
  end

  @doc """
  Reads and validates a record from its JSON form (a map with string keys).

  This does not check how the record was spelled. A record received as text goes through
  `decode/1`, which accepts canonical text only.
  """
  @spec from_map(term()) :: {:ok, t()} | {:error, error()}
  def from_map(%{"type" => type} = map) when is_map_key(@kinds, type) do
    kind = Map.fetch!(@kinds, type)

    with :ok <- exact_fields(map, kind),
         {:ok, created_at} <- read_time(map["created_at"]),
         {:ok, signing_keys} <- read_list(map["signing_keys"], "signing_keys", &Key.decode/1),
         {:ok, next} <- read_list(map["next_key_digests"], "next_key_digests", &unhex/1),
         {:ok, policy} <- read_policy(kind, map["governance_policy_digest"]),
         {:ok, nonce} <- read_one(map["nonce"], "nonce", &unhex/1) do
      record = %__MODULE__{
        kind: kind,
        created_at: created_at,
        signing_keys: signing_keys,
        threshold: map["threshold"],
        next_key_digests: next,
        governance_policy_digest: policy,
        nonce: nonce
      }

      with :ok <- validate(record), do: {:ok, record}
    end
  end

  def from_map(_other), do: {:error, {:invalid, "type"}}

  defp exact_fields(map, kind) do
    if map |> Map.keys() |> Enum.sort() == Map.fetch!(@fields, kind),
      do: :ok,
      else: {:error, :unexpected_fields}
  end

  defp read_time(string) when is_binary(string) do
    with true <- Regex.match?(~r/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\z/, string),
         {:ok, datetime, 0} <- DateTime.from_iso8601(string),
         true <- DateTime.to_iso8601(datetime) == string do
      {:ok, datetime}
    else
      _ -> {:error, {:invalid, "created_at"}}
    end
  end

  defp read_time(_other), do: {:error, {:invalid, "created_at"}}

  # Walks the list by hand so that an improper list is refused rather than raising.
  defp read_list(list, field, read, acc \\ [])
  defp read_list([], _field, _read, acc), do: {:ok, Enum.reverse(acc)}

  defp read_list([item | rest], field, read, acc) do
    case read.(item) do
      {:ok, value} -> read_list(rest, field, read, [value | acc])
      :error -> {:error, {:invalid, field}}
    end
  end

  defp read_list(_other, field, _read, _acc), do: {:error, {:invalid, field}}

  defp read_one(value, field, read) do
    case read.(value) do
      {:ok, decoded} -> {:ok, decoded}
      :error -> {:error, {:invalid, field}}
    end
  end

  defp read_policy(:node, nil), do: {:ok, nil}
  defp read_policy(:community, hex), do: read_one(hex, "governance_policy_digest", &unhex/1)

  # Checked in this order; the first failing check names the field at fault.
  @checks [
    {"type", :kind},
    {"created_at", :created_at},
    {"signing_keys", :signing_keys},
    {"threshold", :threshold},
    {"next_key_digests", :next_key_digests},
    {"next_key_digests", :next_keys_new},
    {"governance_policy_digest", :governance_policy_digest},
    {"nonce", :nonce}
  ]

  @doc """
  Checks every rule of the record format on a struct. `community/1`, `node/1` and `decode/1`
  return only structs that pass; use this on a struct that was built or changed by hand.
  """
  @spec validate(term()) :: :ok | {:error, {:invalid, String.t()}}
  def validate(%__MODULE__{} = record) do
    Enum.find_value(@checks, :ok, fn {field, check} ->
      if valid?(check, record), do: nil, else: {:error, {:invalid, field}}
    end)
  end

  def validate(_other), do: {:error, {:invalid, "type"}}

  defp valid?(:kind, record), do: is_map_key(@types, record.kind)
  defp valid?(:created_at, record), do: utc_second?(record.created_at)
  defp valid?(:signing_keys, record), do: distinct_digests?(record.signing_keys)

  defp valid?(:threshold, %{threshold: threshold, signing_keys: keys}),
    do: is_integer(threshold) and threshold >= 1 and threshold <= length(keys)

  defp valid?(:next_key_digests, record), do: distinct_digests?(record.next_key_digests)

  # A next key must be a new key: committing to a current signing key would let whoever holds
  # it rotate to itself.
  defp valid?(:next_keys_new, record) do
    next = MapSet.new(record.next_key_digests)
    not Enum.any?(record.signing_keys, &MapSet.member?(next, Key.digest(&1)))
  end

  defp valid?(:governance_policy_digest, record),
    do: policy_ok?(record.kind, record.governance_policy_digest)

  defp valid?(:nonce, record), do: match?(<<_::binary-size(32)>>, record.nonce)

  # Exactly the DateTime that DateTime.from_iso8601/1 returns for "YYYY-MM-DDTHH:MM:SSZ", so
  # that to_map/1 writes the one accepted spelling.
  defp utc_second?(%DateTime{
         calendar: Calendar.ISO,
         time_zone: "Etc/UTC",
         zone_abbr: "UTC",
         utc_offset: 0,
         std_offset: 0,
         microsecond: {0, 0},
         year: year,
         month: month,
         day: day,
         hour: hour,
         minute: minute,
         second: second
       })
       when year in 0..9999 and is_integer(month) and is_integer(day) and is_integer(hour) and
              is_integer(minute) and second in 0..59,
       do:
         Calendar.ISO.valid_date?(year, month, day) and
           Calendar.ISO.valid_time?(hour, minute, second, {0, 0})

  defp utc_second?(_other), do: false

  # A non-empty list of distinct 32-byte binaries.
  defp distinct_digests?([_ | _] = list) do
    proper_list?(list) and Enum.all?(list, &match?(<<_::binary-size(32)>>, &1)) and
      Enum.uniq(list) == list
  end

  defp distinct_digests?(_other), do: false

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_improper), do: false

  defp policy_ok?(:community, digest), do: match?(<<_::binary-size(32)>>, digest)
  defp policy_ok?(:node, digest), do: is_nil(digest)

  defp hex(binary), do: Base.encode16(binary, case: :lower)

  defp unhex(string) when is_binary(string) and byte_size(string) == 64,
    do: Base.decode16(string, case: :lower)

  defp unhex(_other), do: :error
end
