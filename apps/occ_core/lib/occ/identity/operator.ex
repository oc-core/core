# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.Operator do
  @moduledoc """
  The node operator as an acting party, used by the `mix occ.*` tasks.

  The operator creates accounts and issues, lists and revokes their API tokens. It is not an
  account, cannot be authenticated with a token and holds no right in any community: the
  rights in a community come only from its governance policy (governance policy §5.1).
  """

  defstruct []

  @type t :: %__MODULE__{}
end
