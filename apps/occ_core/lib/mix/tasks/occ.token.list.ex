# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule Mix.Tasks.Occ.Token.List do
  @shortdoc "Lists an account's API tokens"

  @moduledoc """
  Lists an account's API tokens, oldest first, one per line: the identifier, the time it was
  issued and, for a revoked token, the time it was revoked.

      mix occ.token.list ACCOUNT_ID

  No secret is shown: tokens are stored only as digests.
  """

  use Mix.Task

  alias OCC.Identity
  alias OCC.Identity.Operator

  @requirements ["app.start"]

  @impl Mix.Task
  def run([account_id]) do
    case Identity.list_tokens(%Operator{}, account_id) do
      {:ok, tokens} -> Enum.each(tokens, &Mix.shell().info(line(&1)))
      {:error, :not_found} -> Mix.raise("No such account.")
    end
  end

  def run(_args), do: Mix.raise("Usage: mix occ.token.list ACCOUNT_ID")

  defp line(%{id: id, inserted_at: issued, revoked_at: nil}), do: "#{id} issued #{issued}"

  defp line(%{id: id, inserted_at: issued, revoked_at: revoked}),
    do: "#{id} issued #{issued} revoked #{revoked}"
end
