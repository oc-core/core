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

    # Only tokens in force are in the digest index, so looking up a revoked token finds nothing
    # in the index, exactly as for an unknown one.
    create unique_index(:api_tokens, [:digest],
             where: "revoked_at IS NULL",
             name: :api_tokens_digest_in_force_index
           )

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

      # An account that is or designated an agent cannot be deleted: an organisation always
      # keeps an agent, and the record of who designated it stays (MADR 0013, O2).
      add :account_id, references(:accounts, type: :binary_id, on_delete: :restrict),
        primary_key: true

      add :designated_by_account_id,
          references(:accounts, type: :binary_id, on_delete: :restrict)

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:organisation_agents, [:account_id])
  end
end
