# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule Mix.Tasks.Occ.Token.Revoke do
  @shortdoc "Revokes an API token by its identifier"

  @moduledoc """
  Revokes an API token by its identifier.

      mix occ.token.revoke TOKEN_ID

  From then on the token is refused exactly as an unknown token is. Revoking a token that is
  already revoked succeeds and keeps the first time of revocation. `mix occ.token.list` shows
  an account's token identifiers.

  In a release, where Mix is not available, run instead:

      bin/occ_core eval 'OCC.Release.revoke_token("TOKEN_ID")'
  """

  use Mix.Task

  alias OCC.Identity
  alias OCC.Identity.Operator

  @requirements ["app.start"]

  @impl Mix.Task
  def run([token_id]) do
    case Identity.revoke_token(%Operator{}, token_id) do
      {:ok, token} -> Mix.shell().info(Identity.describe_token(token))
      {:error, :not_found} -> Mix.raise("No such token.")
    end
  end

  def run(_args), do: Mix.raise("Usage: mix occ.token.revoke TOKEN_ID")
end
