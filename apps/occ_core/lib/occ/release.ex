# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Release do
  @moduledoc """
  Tasks run inside a release, where Mix is not available: `bin/migrate` calls `migrate/0`.

  The node operator's account and token tasks are here too, for a node run as a release. They
  do what the `mix occ.*` tasks do, start only the repository, and are run with `eval`:

      bin/occ_core eval 'OCC.Release.create_account()'
      bin/occ_core eval 'OCC.Release.issue_token("ACCOUNT_ID")'
      bin/occ_core eval 'OCC.Release.list_tokens("ACCOUNT_ID")'
      bin/occ_core eval 'OCC.Release.revoke_token("TOKEN_ID")'

  An unknown identifier raises `ArgumentError`, so `eval` exits with a non-zero status; the
  message does not repeat the input.
  """

  alias OCC.Identity
  alias OCC.Identity.Operator

  @app :occ_core

  @doc "Runs all pending migrations of every repository."
  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  @doc "Rolls a repository back to the given migration version."
  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  @doc "Creates an account and prints its identifier (`mix occ.account.create`)."
  def create_account do
    with_identity(fn ->
      {:ok, account} = Identity.create_account(%Operator{})
      IO.puts(account.id)
    end)
  end

  @doc """
  Issues an API token for an account and prints it once on standard output; its identifier
  goes to standard error (`mix occ.token.issue`).
  """
  def issue_token(account_id) do
    with_identity(fn ->
      case Identity.issue_token(%Operator{}, account_id) do
        {:ok, token, record} ->
          IO.puts(
            :stderr,
            "Token #{record.id} issued. It is shown once and cannot be shown again."
          )

          IO.puts(token)

        {:error, :not_found} ->
          raise ArgumentError, "No such account."
      end
    end)
  end

  @doc "Lists an account's API tokens, without secrets (`mix occ.token.list`)."
  def list_tokens(account_id) do
    with_identity(fn ->
      case Identity.list_tokens(%Operator{}, account_id) do
        {:ok, tokens} -> Enum.each(tokens, &IO.puts(Identity.describe_token(&1)))
        {:error, :not_found} -> raise ArgumentError, "No such account."
      end
    end)
  end

  @doc "Revokes an API token by its identifier (`mix occ.token.revoke`)."
  def revoke_token(token_id) do
    with_identity(fn ->
      case Identity.revoke_token(%Operator{}, token_id) do
        {:ok, token} -> IO.puts(Identity.describe_token(token))
        {:error, :not_found} -> raise ArgumentError, "No such token."
      end
    end)
  end

  # Starts the repository, and nothing else of the application, for the time of `fun`.
  defp with_identity(fun) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(OCC.Repo, fn _repo -> fun.() end)
    :ok
  end

  defp repos, do: Application.fetch_env!(@app, :ecto_repos)

  defp load_app do
    Application.ensure_all_started(:ssl)
    Application.load(@app)
  end
end
