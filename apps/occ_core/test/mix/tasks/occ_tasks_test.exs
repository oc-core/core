# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule Mix.Tasks.OccTasksTest do
  # Mix.shell/1 is global, so these tests do not run concurrently.
  use OCC.DataCase, async: false

  alias Mix.Tasks.Occ.Account.Create, as: AccountCreate
  alias Mix.Tasks.Occ.Token.Issue, as: TokenIssue
  alias Mix.Tasks.Occ.Token.List, as: TokenList
  alias Mix.Tasks.Occ.Token.Revoke, as: TokenRevoke
  alias OCC.Identity
  alias OCC.Identity.{Account, Token}

  setup do
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(Mix.Shell.IO) end)
  end

  defp info do
    assert_received {:mix_shell, :info, [line]}
    line
  end

  test "an account is created, a token issued once, listed, revoked and then refused" do
    AccountCreate.run([])
    account_id = info()
    assert %Account{} = Repo.get(Account, account_id)

    TokenIssue.run([account_id])
    assert_received {:mix_shell, :error, [notice]}
    token = info()
    assert "occ_" <> _ = token
    refute notice =~ token

    assert {:ok, actor} = Identity.authenticate(token)
    assert actor.account.id == account_id

    [%Token{id: token_id}] = Repo.all(Token)
    assert notice =~ token_id

    TokenList.run([account_id])
    listed = info()
    assert listed =~ token_id
    refute listed =~ "revoked"

    TokenRevoke.run([token_id])
    assert info() =~ "revoked"
    assert {:error, :unauthorized} = Identity.authenticate(token)

    TokenList.run([account_id])
    assert info() =~ "revoked"
  end

  test "unknown identifiers are refused without echoing the input" do
    for task <- [TokenIssue, TokenList, TokenRevoke],
        input <- [Ecto.UUID.generate(), "occ_not-a-token"] do
      error = assert_raise Mix.Error, fn -> task.run([input]) end
      refute error.message =~ input
    end
  end

  test "wrong arguments print the usage" do
    assert_raise Mix.Error, ~r/Usage/, fn -> AccountCreate.run(["extra"]) end
    assert_raise Mix.Error, ~r/Usage/, fn -> TokenIssue.run([]) end
    assert_raise Mix.Error, ~r/Usage/, fn -> TokenRevoke.run(["a", "b"]) end
    assert_raise Mix.Error, ~r/Usage/, fn -> TokenList.run([]) end
  end
end
