# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule Mix.Tasks.Occ.Account.Create do
  @shortdoc "Creates an account and prints its identifier"

  @moduledoc """
  Creates an account and prints its identifier.

      mix occ.account.create

  An account has no name, e-mail address or password. Issue it a token with
  `mix occ.token.issue`.

  In a release, where Mix is not available, run instead:

      bin/occ_core eval 'OCC.Release.create_account()'
  """

  use Mix.Task

  alias OCC.Identity
  alias OCC.Identity.Operator

  @requirements ["app.start"]

  @impl Mix.Task
  def run([]) do
    {:ok, account} = Identity.create_account(%Operator{})
    Mix.shell().info(account.id)
  end

  def run(_args), do: Mix.raise("Usage: mix occ.account.create")
end
