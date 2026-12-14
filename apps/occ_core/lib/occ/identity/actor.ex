# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.Actor do
  @moduledoc """
  The party that performs an action: an authenticated account, acting for itself or, as an
  agent, for an organisation (MADR 0012, I7).

  Every domain function takes the acting party as its first argument. An actor comes from
  `OCC.Identity.authenticate/1` (an API token), `OCC.Identity.authenticate_account/1` (an
  application that signs the person in itself) or `OCC.Identity.act_for/2`. Domain functions
  check the actor's rights themselves, at the time of the action; holding an actor struct
  grants nothing by itself, and a function that acts for an organisation checks again that the
  account is still one of its agents.

  The node operator is a different party, `OCC.Identity.Operator`, and has no right in any
  community.
  """

  alias OCC.Identity.{Account, Organisation}

  @enforce_keys [:account]
  defstruct [:account, organisation: nil]

  @type t :: %__MODULE__{account: Account.t(), organisation: Organisation.t() | nil}

  @doc """
  The identities an action by this actor is recorded with: the account, and the organisation
  it acts for, or `nil`. Both are kept for an agent's action (governance policy §5.2).
  """
  @spec attribution(t()) :: %{account_id: Ecto.UUID.t(), organisation_id: Ecto.UUID.t() | nil}
  def attribution(%__MODULE__{account: %Account{id: account_id}, organisation: organisation}) do
    %{account_id: account_id, organisation_id: organisation && organisation.id}
  end
end
