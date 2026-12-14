# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.Account do
  @moduledoc """
  An account: what signs in, and the only kind of party that acts on the node.

  An account holds no name, e-mail address or password in this version. It is identified by a
  random UUID and keeps the time of its last authenticated action (`last_authenticated_at`),
  which a community's recovery rule reads to decide whether a controller is inactive.

  Use the functions of `OCC.Identity`; other contexts never read this schema directly.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          last_authenticated_at: DateTime.t() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "accounts" do
    field :last_authenticated_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end
end
