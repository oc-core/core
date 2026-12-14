# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.Organisation do
  @moduledoc """
  An organisation that exists on the node and acts through the accounts it designates, its
  agents (`OCC.Identity.Agent`). An organisation is not verified (MADR 0012, I6).

  Its name is valid UTF-8 and, with surrounding white space removed, between 1 and 200
  characters, with at least one visible letter, digit, punctuation mark or symbol. Control
  characters, line and paragraph separators, unassigned code points and invisible format
  characters, such as bidirectional controls that can make a name display as another, are
  refused; the zero-width non-joiner and joiner are allowed, as some scripts need them. Use the
  functions of `OCC.Identity`.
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

  # Control characters, line and paragraph separators, and code points not yet assigned.
  @no_control_characters ~r/\A[^\p{Cc}\p{Zl}\p{Zp}\p{Cn}]*\z/u

  # Format characters (Unicode category Cf), such as bidirectional controls, zero-width spaces
  # and soft hyphens, except the zero-width non-joiner and joiner that some scripts need.
  @no_hidden_format_characters ~r/\A(?:(?![\x{200C}\x{200D}])[^\p{Cf}]|[\x{200C}\x{200D}])*\z/u

  # Letters and symbols that render as blank space: Hangul fillers and the blank braille cell.
  @blank_characters ~r/[\x{115F}\x{1160}\x{3164}\x{FFA0}\x{2800}]/u

  @visible_character ~r/[\p{L}\p{N}\p{P}\p{S}]/u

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
    |> validate_change(:name, &name_errors/2)
    |> check_constraint(:name, name: :name_length)
  end

  # Checked in order, so that no pattern runs on a name that is not valid UTF-8.
  defp name_errors(:name, name) do
    cond do
      not String.valid?(name) ->
        [name: "must be valid UTF-8"]

      not Regex.match?(@no_control_characters, name) ->
        [name: "must not contain control characters or line breaks"]

      not Regex.match?(@no_hidden_format_characters, name) ->
        [name: "must not contain invisible format characters"]

      not Regex.match?(@visible_character, String.replace(name, @blank_characters, "")) ->
        [name: "must contain a visible letter, digit, punctuation mark or symbol"]

      true ->
        []
    end
  end
end
