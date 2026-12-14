# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.Agent do
  @moduledoc """
  The designation of an account to act for an organisation.

  `designated_by_account_id` is the account that made the designation: the creator of the
  organisation for its first agent, otherwise an agent acting for the organisation. Together
  with `organisation_id` it records both identities of that action (governance policy §5.2).
  Use the functions of `OCC.Identity`.
  """

  use Ecto.Schema

  alias OCC.Identity.{Account, Organisation}

  @type t :: %__MODULE__{
          organisation_id: Ecto.UUID.t() | nil,
          account_id: Ecto.UUID.t() | nil,
          designated_by_account_id: Ecto.UUID.t() | nil,
          inserted_at: DateTime.t() | nil
        }

  @primary_key false
  @foreign_key_type :binary_id

  schema "organisation_agents" do
    belongs_to :organisation, Organisation, primary_key: true
    belongs_to :account, Account, primary_key: true
    belongs_to :designated_by_account, Account

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
