# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule Mix.Tasks.Occ.Token.Issue do
  @shortdoc "Issues an API token for an account and prints it once"

  @moduledoc """
  Issues an API token for an account and prints it once.

      mix occ.token.issue ACCOUNT_ID

  The token is printed on standard output, alone on its line, and cannot be shown again: only
  its digest is stored. The token's identifier, for `mix occ.token.revoke`, is printed on
  standard error.

  In a release, where Mix is not available, run instead:

      bin/occ_core eval 'OCC.Release.issue_token("ACCOUNT_ID")'
  """

  use Mix.Task

  alias OCC.Identity
  alias OCC.Identity.Operator

  @requirements ["app.start"]

  @impl Mix.Task
  def run([account_id]) do
    case Identity.issue_token(%Operator{}, account_id) do
      {:ok, token, record} ->
        Mix.shell().error(
          "Token #{record.id} issued. It is shown once and cannot be shown again."
        )

        Mix.shell().info(token)

      {:error, :not_found} ->
        Mix.raise("No such account.")
    end
  end

  def run(_args), do: Mix.raise("Usage: mix occ.token.issue ACCOUNT_ID")
end
