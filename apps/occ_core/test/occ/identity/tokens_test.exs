# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.TokensTest do
  use OCC.DataCase, async: true

  alias OCC.Identity
  alias OCC.Identity.{Account, Actor, Operator, Token}

  @operator %Operator{}

  defp account! do
    {:ok, account} = Identity.create_account(@operator)
    account
  end

  defp token!(account) do
    {:ok, token, record} = Identity.issue_token(@operator, account.id)
    {token, record}
  end

  # Collects the queries the repository runs while `fun` runs, as {source, command}.
  defp queries(fun) do
    handler = "queries-#{System.unique_integer([:positive])}"
    test = self()

    :telemetry.attach(
      handler,
      [:occ, :repo, :query],
      fn _event, _measures, meta, _config ->
        # Handlers run in the process that queries: keep only this test's queries.
        if self() == test do
          send(test, {:query, meta.source, meta.query |> String.split(" ", parts: 2) |> hd()})
        end
      end,
      nil
    )

    try do
      result = fun.()
      {result, collect([])}
    after
      :telemetry.detach(handler)
    end
  end

  defp collect(acc) do
    receive do
      {:query, source, command} -> collect([{source, command} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp set_last_authenticated_at(account, time) do
    Repo.update_all(from(a in Account, where: a.id == ^account.id),
      set: [last_authenticated_at: time]
    )
  end

  describe "parties" do
    test "only the operator creates accounts and issues tokens; anyone else is not found" do
      account = account!()
      {:ok, actor} = Identity.authenticate_account(account.id)

      assert {:error, :not_found} = Identity.create_account(actor)
      assert {:error, :not_found} = Identity.issue_token(actor, account.id)
      assert {:error, :not_found} = Identity.list_tokens(:anyone, account.id)
      assert {:error, :not_found} = Identity.revoke_token(nil, Ecto.UUID.generate())
      assert Repo.aggregate(Token, :count) == 0
    end
  end

  describe "issuing" do
    test "a token is occ_ and 32 random bytes in base64url, and only its SHA-256 is stored" do
      account = account!()
      {token, record} = token!(account)

      assert "occ_" <> secret = token
      assert {:ok, bytes} = Base.url_decode64(secret, padding: false)
      assert byte_size(bytes) == 32
      assert byte_size(token) == 47

      assert record.digest == nil
      stored = Repo.get!(Token, record.id)
      assert stored.digest == :crypto.hash(:sha256, token)
      assert stored.account_id == account.id
      assert stored.revoked_at == nil
    end

    test "two tokens are never the same" do
      account = account!()
      {first, _} = token!(account)
      {second, _} = token!(account)
      assert first != second
    end

    test "neither the token nor its digest appears in inspect output" do
      {token, record} = token!(account!())
      output = inspect(Repo.get!(Token, record.id))

      refute output =~ token
      refute output =~ "digest:"
    end

    test "for an account that does not exist, or a malformed identifier, nothing is issued" do
      assert {:error, :not_found} = Identity.issue_token(@operator, Ecto.UUID.generate())
      assert {:error, :not_found} = Identity.issue_token(@operator, "not-an-id")
      assert {:error, :not_found} = Identity.issue_token(@operator, nil)
      assert Repo.aggregate(Token, :count) == 0
    end
  end

  describe "authenticating" do
    test "a valid token gives the account as an actor acting for itself" do
      account = account!()
      {token, _} = token!(account)

      assert {:ok, %Actor{account: %Account{id: id}, organisation: nil}} =
               Identity.authenticate(token)

      assert id == account.id
    end

    test "a revoked token is refused exactly as an unknown token is" do
      account = account!()
      {revoked, record} = token!(account)
      assert {:ok, _} = Identity.authenticate(revoked)
      assert {:ok, _} = Identity.revoke_token(@operator, record.id)

      {unknown, _digest} = Token.generate()

      {revoked_result, revoked_queries} = queries(fn -> Identity.authenticate(revoked) end)
      {unknown_result, unknown_queries} = queries(fn -> Identity.authenticate(unknown) end)

      assert revoked_result == {:error, :unauthorized}
      assert unknown_result == revoked_result
      # The same single read, and nothing written, in both cases.
      assert revoked_queries == [{"api_tokens", "SELECT"}]
      assert unknown_queries == revoked_queries
    end

    test "malformed tokens and other terms get the same refusal by the same path" do
      {_, expected} =
        queries(fn -> Identity.authenticate("occ_" <> String.duplicate("A", 43)) end)

      for input <- ["", "occ_", "Bearer x", String.duplicate("z", 4096), nil, 42, %{}] do
        assert {{:error, :unauthorized}, ^expected} =
                 queries(fn -> Identity.authenticate(input) end)
      end
    end

    test "a token with any one character changed is refused" do
      {token, _} = token!(account!())

      for i <- [4, 5, 20, 45, 46] do
        <<head::binary-size(^i), c, tail::binary>> = token
        changed = head <> <<if(c == ?A, do: ?B, else: ?A)>> <> tail
        assert {:error, :unauthorized} = Identity.authenticate(changed)
      end
    end

    test "authenticate_account/1 gives the actor, and refuses an unknown account like a token" do
      account = account!()

      assert {:ok, %Actor{account: %Account{id: id}}} = Identity.authenticate_account(account.id)
      assert id == account.id
      assert {:error, :unauthorized} = Identity.authenticate_account(Ecto.UUID.generate())
      assert {:error, :unauthorized} = Identity.authenticate_account("nope")
    end
  end

  describe "last authenticated action" do
    test "is recorded when a token is authenticated" do
      account = account!()
      assert account.last_authenticated_at == nil
      {token, _} = token!(account)

      before = DateTime.utc_now(:second)
      {:ok, actor} = Identity.authenticate(token)

      stored = Repo.get!(Account, account.id).last_authenticated_at
      assert DateTime.compare(stored, before) != :lt
      assert actor.account.last_authenticated_at == stored
    end

    test "is recorded by authenticate_account/1" do
      account = account!()
      {:ok, _} = Identity.authenticate_account(account.id)
      assert Repo.get!(Account, account.id).last_authenticated_at
    end

    test "is written at most once a minute" do
      account = account!()
      {token, _} = token!(account)

      recent = DateTime.add(DateTime.utc_now(:second), -30, :second)
      set_last_authenticated_at(account, recent)
      {:ok, _} = Identity.authenticate(token)
      assert Repo.get!(Account, account.id).last_authenticated_at == recent

      older = DateTime.add(DateTime.utc_now(:second), -61, :second)
      set_last_authenticated_at(account, older)
      {:ok, _} = Identity.authenticate(token)
      assert DateTime.compare(Repo.get!(Account, account.id).last_authenticated_at, older) == :gt
    end

    test "is not recorded for a refused token" do
      account = account!()
      {token, record} = token!(account)
      {:ok, _} = Identity.revoke_token(@operator, record.id)

      {:error, :unauthorized} = Identity.authenticate(token)
      assert Repo.get!(Account, account.id).last_authenticated_at == nil
    end

    # Time only moves forward, so a value exactly a minute old is always due by the time the
    # token is authenticated. The younger side is checked with a margin ("at most once a
    # minute"), so that a second ticking over cannot make it flaky.
    test "is replaced when exactly a minute old" do
      account = account!()
      {token, _} = token!(account)

      at_60 = DateTime.add(DateTime.utc_now(:second), -60, :second)
      set_last_authenticated_at(account, at_60)
      {:ok, _} = Identity.authenticate(token)
      assert DateTime.compare(Repo.get!(Account, account.id).last_authenticated_at, at_60) == :gt
    end

    test "the returned actor carries the stored time when it was not rewritten" do
      account = account!()
      {token, _} = token!(account)
      recent = DateTime.add(DateTime.utc_now(:second), -30, :second)
      set_last_authenticated_at(account, recent)

      {:ok, actor} = Identity.authenticate(token)
      assert actor.account.last_authenticated_at == recent
    end
  end

  describe "revoking and listing" do
    test "the operator revokes any token; revoking again keeps the first time" do
      account = account!()
      {_, record} = token!(account)

      assert {:ok, %Token{revoked_at: %DateTime{} = first}} =
               Identity.revoke_token(@operator, record.id)

      assert {:ok, %Token{revoked_at: ^first, digest: nil}} =
               Identity.revoke_token(@operator, record.id)
    end

    test "an account revokes and lists its own tokens only" do
      owner = account!()
      other = account!()
      {owner_token, owner_record} = token!(owner)
      {_, other_record} = token!(other)
      {:ok, actor} = Identity.authenticate(owner_token)

      assert {:error, :not_found} = Identity.revoke_token(actor, other_record.id)
      assert {:error, :not_found} = Identity.list_tokens(actor, other.id)
      assert Repo.get!(Token, other_record.id).revoked_at == nil

      assert {:ok, [listed]} = Identity.list_tokens(actor, owner.id)
      assert listed.id == owner_record.id

      assert {:ok, _} = Identity.revoke_token(actor, owner_record.id)
      assert {:error, :unauthorized} = Identity.authenticate(owner_token)
    end

    test "another account's token and an unknown token give the same answer" do
      {_, other_record} = token!(account!())
      {token, _} = token!(account!())
      {:ok, actor} = Identity.authenticate(token)

      assert Identity.revoke_token(actor, other_record.id) ==
               Identity.revoke_token(actor, Ecto.UUID.generate())

      assert Identity.revoke_token(actor, "malformed") == {:error, :not_found}
    end

    test "an agent acting for an organisation cannot manage its account's tokens" do
      account = account!()
      {token, record} = token!(account)
      {:ok, actor} = Identity.authenticate(token)
      {:ok, organisation} = Identity.create_organisation(actor, %{name: "Example Association"})
      {:ok, agent} = Identity.act_for(actor, organisation.id)

      assert {:error, :not_found} = Identity.revoke_token(agent, record.id)
      assert {:error, :not_found} = Identity.list_tokens(agent, account.id)
    end

    test "the list shows revoked tokens, oldest first, without secrets" do
      account = account!()
      {_, first} = token!(account)
      {_, second} = token!(account)
      {:ok, _} = Identity.revoke_token(@operator, first.id)

      assert {:ok, [a, b]} = Identity.list_tokens(@operator, account.id)
      assert MapSet.new([a.id, b.id]) == MapSet.new([first.id, second.id])
      assert Enum.count([a, b], & &1.revoked_at) == 1
      assert a.digest == nil and b.digest == nil
      assert {:error, :not_found} = Identity.list_tokens(@operator, Ecto.UUID.generate())
    end
  end

  describe "database rules" do
    test "a digest that is not 32 bytes is refused by the database" do
      account = account!()

      assert_raise Postgrex.Error, ~r/digest_is_sha256/, fn ->
        Repo.query!(
          "INSERT INTO api_tokens (id, account_id, digest, inserted_at) " <>
            "VALUES (gen_random_uuid(), $1, $2, now())",
          [Ecto.UUID.dump!(account.id), <<1, 2, 3>>]
        )
      end
    end

    test "a token is looked up in an index that holds only tokens in force" do
      digest = :crypto.hash(:sha256, "lookup")

      {sql, params} =
        Repo.to_sql(
          :all,
          from(t in Token, where: t.digest == ^digest and is_nil(t.revoked_at), select: t.id)
        )

      Repo.query!("SET LOCAL enable_seqscan = off")
      %{rows: plan} = Repo.query!("EXPLAIN " <> sql, params)

      assert Enum.join(List.flatten(plan), "\n") =~ "api_tokens_digest_in_force_index"
    end

    test "two tokens in force cannot have the same digest" do
      account = account!()
      digest = :crypto.hash(:sha256, "same")
      Repo.insert!(%Token{account_id: account.id, digest: digest})

      assert_raise Ecto.ConstraintError, fn ->
        Repo.insert!(%Token{account_id: account.id, digest: digest})
      end
    end

    test "deleting an account removes its tokens, which are then refused" do
      account = account!()
      {token, _} = token!(account)
      Repo.delete!(account)

      assert Repo.aggregate(Token, :count) == 0
      assert {:error, :unauthorized} = Identity.authenticate(token)
    end
  end
end
