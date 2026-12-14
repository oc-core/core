# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Repo.Migrations.CreateAccountsAndTokens do
  use Ecto.Migration

  def change do
    create table(:accounts, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :last_authenticated_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create table(:api_tokens, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :account_id, references(:accounts, type: :binary_id, on_delete: :delete_all),
        null: false

      add :digest, :binary, null: false
      add :revoked_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:api_tokens, [:digest])
    create index(:api_tokens, [:account_id])
    create constraint(:api_tokens, :digest_is_sha256, check: "octet_length(digest) = 32")

    create table(:organisations, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :text, null: false

      timestamps(type: :utc_datetime)
    end

    create constraint(:organisations, :name_length, check: "char_length(name) BETWEEN 1 AND 200")

    create table(:organisation_agents, primary_key: false) do
      add :organisation_id,
          references(:organisations, type: :binary_id, on_delete: :delete_all),
          primary_key: true

      add :account_id, references(:accounts, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :designated_by_account_id,
          references(:accounts, type: :binary_id, on_delete: :nilify_all)

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:organisation_agents, [:account_id])
  end
end
