# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identifier.Key do
  @moduledoc """
  Ed25519 keys as inception records name them (MADR 0004), using `:crypto` only.

  A public key is written `ed25519:` followed by its 32 bytes in lowercase hexadecimal. The
  digest of a public key, which an inception record commits to for the next keys, is the
  SHA-256 of that written form, so that the digest also fixes the algorithm.

  Any 32 bytes are accepted as a public key: whether they encode a point of the curve is checked
  when a signature is verified, which no code does yet (MADR 0004).

  `generate/0` returns a key pair whose private half is hidden from `inspect/1`. Nothing signs
  with these keys yet.
  """

  @prefix "ed25519:"

  @typedoc "A raw Ed25519 public key."
  @type public_key :: <<_::256>>

  @typedoc "An Ed25519 key pair. `private` is the 32-byte seed; never log it."
  @type t :: %__MODULE__{public: public_key(), private: <<_::256>>}

  @derive {Inspect, only: [:public]}
  @enforce_keys [:public, :private]
  defstruct [:public, :private]

  @doc "Generates a new Ed25519 key pair from the system's strong random source."
  @spec generate() :: t()
  def generate do
    {public, private} = :crypto.generate_key(:eddsa, :ed25519)
    %__MODULE__{public: public, private: private}
  end

  @doc """
  Writes a public key in the form inception records use.

      iex> OCC.Identifier.Key.encode(<<0::256>>)
      "ed25519:0000000000000000000000000000000000000000000000000000000000000000"
  """
  @spec encode(public_key()) :: String.t()
  def encode(<<public::binary-size(32)>>), do: @prefix <> Base.encode16(public, case: :lower)

  @doc "Reads a public key written by `encode/1`. Only the exact lowercase form is accepted."
  @spec decode(term()) :: {:ok, public_key()} | :error
  def decode(@prefix <> hex) when byte_size(hex) == 64 do
    case Base.decode16(hex, case: :lower) do
      {:ok, public} -> {:ok, public}
      :error -> :error
    end
  end

  def decode(_other), do: :error

  @doc "The digest a record commits to for a next key: SHA-256 of `encode/1`, 32 bytes."
  @spec digest(public_key()) :: <<_::256>>
  def digest(<<_::binary-size(32)>> = public), do: :crypto.hash(:sha256, encode(public))
end
