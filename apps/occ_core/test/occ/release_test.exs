# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.ReleaseTest do
  # Standard error is captured globally, so these tests do not run concurrently.
  use OCC.DataCase, async: false

  import ExUnit.CaptureIO

  alias OCC.Identity
  alias OCC.Release

  test "the operator's tasks work without Mix, as in a release" do
    account_id = capture_io(fn -> Release.create_account() end) |> String.trim()
    assert {:ok, _} = Ecto.UUID.cast(account_id)

    {token, notice} =
      with_io(:stderr, fn -> capture_io(fn -> Release.issue_token(account_id) end) end)

    token = String.trim(token)
    assert "occ_" <> _ = token
    refute notice =~ token
    assert {:ok, actor} = Identity.authenticate(token)
    assert actor.account.id == account_id

    [listed] =
      capture_io(fn -> Release.list_tokens(account_id) end) |> String.split("\n", trim: true)

    [token_id | _] = String.split(listed)
    assert notice =~ token_id

    assert capture_io(fn -> Release.revoke_token(token_id) end) =~ "revoked"
    assert {:error, :unauthorized} = Identity.authenticate(token)
  end

  test "unknown identifiers raise without repeating the input" do
    unknown = Ecto.UUID.generate()

    for fun <- [&Release.issue_token/1, &Release.list_tokens/1, &Release.revoke_token/1] do
      error = assert_raise ArgumentError, fn -> fun.(unknown) end
      refute error.message =~ unknown
    end
  end
end
