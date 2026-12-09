# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCCWeb.LogFilterTest do
  use ExUnit.Case, async: true

  test "secrets in request parameters are not logged" do
    params = %{
      "password" => "p",
      "token" => "t",
      "invitation_token" => "i",
      "recovery_key" => "r",
      "operational_key" => "o",
      "client_secret" => "s",
      "name" => "Garden club"
    }

    filtered = Phoenix.Logger.filter_values(params)

    assert filtered["name"] == "Garden club"

    for key <- Map.keys(params) -- ["name"] do
      assert filtered[key] == "[FILTERED]", "#{key} was logged"
    end
  end
end
