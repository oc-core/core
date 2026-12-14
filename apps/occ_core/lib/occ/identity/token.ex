# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.Token do
  @moduledoc """
  An API token: a bearer secret that authenticates one account (MADR 0013).

  A token is `"occ_"` followed by 32 bytes from `:crypto.strong_rand_bytes/1` in unpadded
  base64url, 47 characters in all. Only the SHA-256 digest of the whole token is stored; the
  token itself is returned once, when it is issued, and cannot be read back. A token is found
  by its digest, and a revoked token stays stored, with the time it was revoked, so that the
  list of an account's tokens shows it.

  The digest is left out of `inspect/1` output. Use the functions of `OCC.Identity`.
  """

  use Ecto.Schema

  alias OCC.Identity.Account

  @prefix "occ_"
  @secret_bytes 32

  @type t :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          account_id: Ecto.UUID.t() | nil,
          digest: binary() | nil,
          revoked_at: DateTime.t() | nil,
          inserted_at: DateTime.t() | nil
        }

  @derive {Inspect, except: [:digest]}
  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "api_tokens" do
    belongs_to :account, Account
    field :digest, :binary, redact: true
    field :revoked_at, :utc_datetime

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc """
  Generates a new token and its digest. The token is returned to the caller once; only the
  digest is stored.
  """
  @spec generate() :: {token :: String.t(), digest :: binary()}
  def generate do
    token = @prefix <> Base.url_encode64(:crypto.strong_rand_bytes(@secret_bytes), padding: false)
    {token, digest(token)}
  end

  @doc """
  The SHA-256 digest under which a presented token is looked up.

  Any binary is hashed as it is, whether or not it has the form of a token, so that a malformed
  token takes the same path as an unknown one. Any other term is hashed as the empty string.
  """
  @spec digest(term()) :: binary()
  def digest(token) when is_binary(token), do: :crypto.hash(:sha256, token)
  def digest(_other), do: :crypto.hash(:sha256, "")
end
