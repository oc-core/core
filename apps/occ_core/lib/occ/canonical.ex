# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Canonical do
  @moduledoc """
  Canonical JSON: the subset of RFC 8785 (JSON Canonicalization Scheme) that OCC records use.

  The canonical form of a value is the input of every digest in OCC: policy digests, governance
  log entry digests, setting and declaration digests, and the inception records behind community
  and node identifiers (MADR 0004).

  ## The subset

  - Objects are Elixir maps with string keys. Members are sorted by the UTF-16 code units of
    their keys, as RFC 8785 §3.2.3 requires (not by code point, not by locale).
  - Strings are valid UTF-8 and are escaped as RFC 8785 §3.2.2.2 requires: `"` and `\\` are
    escaped, U+0008, U+0009, U+000A, U+000C and U+000D use their short escapes, every other
    character below U+0020 is written as `\\u00xx` in lowercase hexadecimal, and everything else
    is written as it is.
  - Numbers are integers between -(2^53 - 1) and 2^53 - 1. Within that range every integer has
    one exact IEEE 754 representation, so the result is the same as RFC 8785 gives. Floats,
    including integral ones such as `56.0`, are refused: OCC records carry no fractional numbers,
    and refusing them removes the number serialisation of RFC 8785 §3.2.2.3 from the subset.
  - `true`, `false` and `nil` (as `null`), and lists.
  - No whitespace between tokens.

  Anything else (atom keys, atoms other than the three literals, tuples, structs, invalid
  UTF-8) is refused with an `OCC.Canonical.Error` that names the reason and the path to the
  offending value. Errors never contain the value itself, nor a member name that is not valid
  UTF-8; the path does contain the names of the members on the way to the value, but the error
  message does not.
  """

  alias OCC.Canonical.Error

  @max_safe_integer 9_007_199_254_740_991

  @typedoc "A value that has a canonical form."
  @type value ::
          %{optional(String.t()) => value}
          | [value]
          | String.t()
          | integer()
          | boolean()
          | nil

  @doc """
  Returns the canonical form of `value` as a binary.

      iex> OCC.Canonical.encode(%{"b" => [true, nil], "a" => "x"})
      {:ok, ~s({"a":"x","b":[true,null]})}

      iex> {:error, error} = OCC.Canonical.encode(%{"n" => 1.5})
      iex> {error.reason, error.path}
      {:non_integer_number, ["n"]}
  """
  @spec encode(term()) :: {:ok, binary()} | {:error, Error.t()}
  def encode(value) do
    {:ok, IO.iodata_to_binary(do_encode(value, []))}
  catch
    {:canonical_error, reason, path} -> {:error, %Error{reason: reason, path: Enum.reverse(path)}}
  end

  @doc "Like `encode/1`, but raises `OCC.Canonical.Error`."
  @spec encode!(term()) :: binary()
  def encode!(value) do
    case encode(value) do
      {:ok, binary} -> binary
      {:error, error} -> raise error
    end
  end

  @doc """
  Parses `json` and returns the value only if `json` is already in canonical form.

  Use it to accept a record whose digest is its identity (an inception record): any other
  spelling of the same data (whitespace, member order, escapes, `-0`) is refused with reason
  `:not_canonical`, and a duplicate member name with `:duplicate_member`. Data outside the subset is refused with the reason
  `encode/1` gives: `1.0` and `1e2`, for example, with `:non_integer_number`.
  """
  @spec decode(binary()) :: {:ok, value()} | {:error, Error.t()}
  def decode(json) when is_binary(json) do
    with {:ok, value} <- parse(json),
         {:ok, canonical} <- encode(value) do
      if canonical == json,
        do: {:ok, value},
        else: {:error, %Error{reason: :not_canonical, path: []}}
    end
  end

  @doc """
  Parses JSON text in any spelling into a value that has a canonical form.

  Use it for a document whose digest is computed after parsing, such as a policy in a community
  archive. A duplicate member name is refused with reason `:duplicate_member` (RFC 8785 takes
  I-JSON, RFC 7493, as input, which forbids them; parsers disagree on which value to keep).
  Data outside the subset is refused with the reason `encode/1` gives.
  """
  @spec parse(binary()) :: {:ok, value()} | {:error, Error.t()}
  def parse(json) when is_binary(json) do
    with {:ok, ordered} <- parse_ordered(json),
         {:ok, value} <- unorder(ordered),
         {:ok, _canonical} <- encode(value),
         do: {:ok, value}
  end

  @doc "Returns the SHA-256 digest (32 bytes) of the canonical form of `value`."
  @spec digest(term()) :: {:ok, <<_::256>>} | {:error, Error.t()}
  def digest(value) do
    with {:ok, canonical} <- encode(value), do: {:ok, :crypto.hash(:sha256, canonical)}
  end

  @doc """
  Returns the SHA-256 digest of the canonical form of `value` in lowercase hexadecimal: the
  digest format of the OCC specifications (governance policy §3.1, community archive §8).
  """
  @spec hex_digest(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def hex_digest(value) do
    with {:ok, digest} <- digest(value), do: {:ok, Base.encode16(digest, case: :lower)}
  end

  defp parse_ordered(json) do
    case Jason.decode(json, objects: :ordered_objects) do
      {:ok, value} -> {:ok, value}
      {:error, _} -> {:error, %Error{reason: :invalid_json, path: []}}
    end
  end

  # Turns Jason's ordered objects into maps, refusing a member name that occurs twice.
  defp unorder(value) do
    {:ok, do_unorder(value, [])}
  catch
    {:canonical_error, reason, path} -> {:error, %Error{reason: reason, path: Enum.reverse(path)}}
  end

  defp do_unorder(%Jason.OrderedObject{values: members}, path) do
    Enum.reduce(members, %{}, fn {key, value}, acc ->
      if Map.has_key?(acc, key), do: fail(:duplicate_member, path)
      Map.put(acc, key, do_unorder(value, [key | path]))
    end)
  end

  defp do_unorder(list, path) when is_list(list) do
    list |> Enum.with_index() |> Enum.map(fn {item, i} -> do_unorder(item, [i | path]) end)
  end

  defp do_unorder(other, _path), do: other

  defp do_encode(nil, _path), do: "null"
  defp do_encode(true, _path), do: "true"
  defp do_encode(false, _path), do: "false"

  defp do_encode(int, _path)
       when is_integer(int) and int >= -@max_safe_integer and int <= @max_safe_integer,
       do: Integer.to_string(int)

  defp do_encode(int, path) when is_integer(int), do: fail(:integer_out_of_range, path)
  defp do_encode(float, path) when is_float(float), do: fail(:non_integer_number, path)
  defp do_encode(string, path) when is_binary(string), do: encode_string(string, path)

  defp do_encode(list, path) when is_list(list), do: ["[", encode_items(list, 0, path), "]"]

  defp do_encode(%_{}, path), do: fail(:unsupported_value, path)

  defp do_encode(map, path) when is_map(map) do
    members =
      map
      |> Enum.map(fn {key, value} -> {sort_key(key, path), key, value} end)
      |> Enum.sort_by(fn {sort_key, _key, _value} -> sort_key end)
      |> Enum.map(fn {_sort_key, key, value} ->
        [encode_string(key, path), ":", do_encode(value, [key | path])]
      end)
      |> Enum.intersperse(",")

    ["{", members, "}"]
  end

  defp do_encode(_other, path), do: fail(:unsupported_value, path)

  # Walks the list by hand so that an improper list is refused rather than raising.
  defp encode_items([], _index, _path), do: []
  defp encode_items([item], index, path), do: [do_encode(item, [index | path])]

  defp encode_items([item | [_ | _] = rest], index, path),
    do: [do_encode(item, [index | path]), "," | encode_items(rest, index + 1, path)]

  defp encode_items(_improper, _index, path), do: fail(:unsupported_value, path)

  # RFC 8785 §3.2.3: compare keys as arrays of UTF-16 code units. Big-endian UTF-16 bytes
  # compare in the same order as their code units.
  defp sort_key(key, path) when is_binary(key) do
    case :unicode.characters_to_binary(key, :utf8, {:utf16, :big}) do
      utf16 when is_binary(utf16) -> utf16
      # The key itself is not put in the path: it is part of the input.
      _invalid -> fail(:invalid_utf8, path)
    end
  end

  defp sort_key(_key, path), do: fail(:invalid_key, path)

  defp encode_string(string, path) do
    if String.valid?(string),
      do: [?", escape(string), ?"],
      else: fail(:invalid_utf8, path)
  end

  # Bytes of multi-byte UTF-8 sequences are all >= 0x80, so escaping byte by byte is safe once
  # the string is known to be valid UTF-8.
  defp escape(string), do: escape(string, string, 0, 0, [])

  defp escape(<<>>, original, start, len, acc), do: [acc | binary_part(original, start, len)]

  defp escape(<<byte, rest::binary>>, original, start, len, acc)
       when byte < 0x20 or byte == ?" or byte == ?\\ do
    acc = [acc, binary_part(original, start, len) | escape_byte(byte)]
    escape(rest, original, start + len + 1, 0, acc)
  end

  defp escape(<<_byte, rest::binary>>, original, start, len, acc),
    do: escape(rest, original, start, len + 1, acc)

  defp escape_byte(?"), do: "\\\""
  defp escape_byte(?\\), do: "\\\\"
  defp escape_byte(?\b), do: "\\b"
  defp escape_byte(?\t), do: "\\t"
  defp escape_byte(?\n), do: "\\n"
  defp escape_byte(?\f), do: "\\f"
  defp escape_byte(?\r), do: "\\r"

  defp escape_byte(byte),
    do: ["\\u00" | Base.encode16(<<byte>>, case: :lower)]

  defp fail(reason, path), do: throw({:canonical_error, reason, path})
end
