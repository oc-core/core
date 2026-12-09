# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identifier do
  @moduledoc """
  Self-certifying identifiers of communities and nodes (MADR 0004).

      CommunityID = "occ:c:" <> base32(sha256(canonical(community inception record)))
      NodeID      = "occ:n:" <> base32(sha256(canonical(node inception record)))

  `base32` is the RFC 4648 alphabet in lowercase without padding, so an identifier is the
  six-character prefix and 52 characters. `canonical` is `OCC.Canonical`, and the inception
  record is `OCC.Identifier.Inception`.

  The identifier is a digest of the record, so anyone holding the record can check the
  identifier with `verify/2`, and no node, registry or domain name is needed to do so. Where a
  community is hosted, and how keys are rotated, are not part of the identifier.
  """

  alias OCC.Identifier.Inception

  @type kind :: :community | :node
  @type t :: String.t()

  @community "occ:c:"
  @node "occ:n:"

  @doc """
  Derives the identifier of an inception record.

  Raises `ArgumentError` if the struct is not a valid record; see
  `OCC.Identifier.Inception.validate/1`.
  """
  @spec derive(Inception.t()) :: t()
  def derive(%Inception{kind: kind} = record) do
    from_digest(kind, :crypto.hash(:sha256, Inception.encode(record)))
  end

  @doc """
  Checks that `id` is the identifier of `record`.

  Returns `{:error, :invalid_id}` if `id` is not an identifier, `{:error, :kind_mismatch}` if a
  community identifier is checked against a node record or the other way round, and
  `{:error, :mismatch}` if the record is not the one the identifier was derived from. A struct
  that is not a valid record is refused with `{:error, {:invalid, field}}`.
  """
  @spec verify(term(), Inception.t()) ::
          :ok | {:error, :invalid_id | :kind_mismatch | :mismatch | {:invalid, String.t()}}
  def verify(id, %Inception{kind: record_kind} = record) do
    with :ok <- Inception.validate(record),
         {:ok, {kind, _digest}} <- parse(id),
         :ok <- if(kind == record_kind, do: :ok, else: {:error, :kind_mismatch}) do
      if derive(record) == id, do: :ok, else: {:error, :mismatch}
    end
  end

  @doc """
  Parses an identifier into its kind and its 32-byte digest.

  Only the exact form `derive/1` produces is accepted: the prefix, then 52 lowercase base32
  characters whose unused final bits are zero. Any other spelling of the same digest is
  refused, so two different strings never name the same community.
  """
  @spec parse(term()) :: {:ok, {kind(), <<_::256>>}} | {:error, :invalid_id}
  def parse(@community <> encoded), do: parse_digest(:community, encoded)
  def parse(@node <> encoded), do: parse_digest(:node, encoded)
  def parse(_other), do: {:error, :invalid_id}

  @doc "True if `id` is a well-formed identifier of the given kind, or of either kind."
  @spec valid?(term(), kind() | :any) :: boolean()
  def valid?(id, kind \\ :any) do
    case parse(id) do
      {:ok, {^kind, _digest}} -> true
      {:ok, _} -> kind == :any
      {:error, _} -> false
    end
  end

  @doc false
  @spec from_digest(kind(), <<_::256>>) :: t()
  def from_digest(kind, <<_::binary-size(32)>> = digest) do
    prefix(kind) <> Base.encode32(digest, case: :lower, padding: false)
  end

  defp prefix(:community), do: @community
  defp prefix(:node), do: @node

  defp parse_digest(kind, encoded) when byte_size(encoded) == 52 do
    with {:ok, <<_::binary-size(32)>> = digest} <-
           Base.decode32(encoded, case: :lower, padding: false),
         true <- Base.encode32(digest, case: :lower, padding: false) == encoded do
      {:ok, {kind, digest}}
    else
      _ -> {:error, :invalid_id}
    end
  end

  defp parse_digest(_kind, _encoded), do: {:error, :invalid_id}
end
