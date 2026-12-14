# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.Organisation do
  @moduledoc """
  An organisation that exists on the node and acts through the accounts it designates, its
  agents (`OCC.Identity.Agent`). An organisation is not verified (MADR 0012, I6).

  Its name is between 1 and 200 characters, without control characters or bidirectional
  controls (which can make a name display as another), and is stored with surrounding white
  space removed. Joiners and non-joiners are allowed: some scripts need them. Use the functions
  of `OCC.Identity`.
  """

  use Ecto.Schema

  import Ecto.Changeset

  alias OCC.Identity.Agent

  @type t :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          name: String.t() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "organisations" do
    field :name, :string
    has_many :agents, Agent

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(organisation, attrs) do
    organisation
    |> cast(attrs, [:name])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name])
    |> validate_length(:name, min: 1, max: 200, count: :codepoints)
    |> validate_format(
      :name,
      ~r/\A[^\p{Cc}\x{061C}\x{200E}\x{200F}\x{202A}-\x{202E}\x{2066}-\x{2069}]*\z/u,
      message: "must not contain control characters or bidirectional controls"
    )
    |> check_constraint(:name, name: :name_length)
  end
end
