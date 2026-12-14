# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.ConcurrencyTest do
  # Row locks cannot be shown inside the sandbox, where every process shares one transaction.
  # These tests commit on real connections and delete what they wrote afterwards, so they do
  # not run concurrently with other tests.
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias OCC.Identity
  alias OCC.Identity.{Account, Agent, Operator, Organisation}
  alias OCC.Repo

  import Ecto.Query

  setup do
    Sandbox.mode(Repo, :auto)
    test = self()

    on_exit(fn ->
      Sandbox.mode(Repo, :auto)

      for {kind, id} <- created(test) do
        case kind do
          :organisation -> Repo.delete_all(from o in Organisation, where: o.id == ^id)
          :account -> :ok
        end
      end

      for {:account, id} <- created(test) do
        Repo.delete_all(from a in Account, where: a.id == ^id)
      end

      :persistent_term.erase({__MODULE__, test})
      Sandbox.mode(Repo, :manual)
    end)

    :ok
  end

  # Remembers what a test created, so that on_exit deletes exactly that.
  defp record(kind, id) do
    :persistent_term.put({__MODULE__, self()}, [{kind, id} | created(self())])
  end

  defp created(pid), do: :persistent_term.get({__MODULE__, pid}, [])

  defp person! do
    {:ok, account} = Identity.create_account(%Operator{})
    record(:account, account.id)
    {:ok, actor} = Identity.authenticate_account(account.id)
    actor
  end

  defp organisation!(person) do
    {:ok, organisation} = Identity.create_organisation(person, %{name: "Example Association"})
    record(:organisation, organisation.id)
    {:ok, acting} = Identity.act_for(person, organisation.id)
    {organisation, acting}
  end

  defp agents(organisation) do
    Repo.aggregate(from(g in Agent, where: g.organisation_id == ^organisation.id), :count)
  end

  test "two agents removing each other at once leave the organisation one agent" do
    for _ <- 1..10 do
      first = person!()
      {organisation, first_acting} = organisation!(first)
      second = person!()
      {:ok, _} = Identity.designate_agent(first_acting, second.account.id)
      {:ok, second_acting} = Identity.act_for(second, organisation.id)

      results =
        Task.await_many([
          Task.async(fn -> Identity.remove_agent(first_acting, second.account.id) end),
          Task.async(fn -> Identity.remove_agent(second_acting, first.account.id) end)
        ])

      assert agents(organisation) == 1
      assert Enum.count(results, &(&1 == :ok)) == 1
      assert Enum.count(results, &(&1 == {:error, :not_found})) == 1
    end
  end

  test "an account designated several times at once becomes an agent once" do
    first = person!()
    {organisation, acting} = organisation!(first)
    second = person!()

    results =
      1..4
      |> Enum.map(fn _ ->
        Task.async(fn -> Identity.designate_agent(acting, second.account.id) end)
      end)
      |> Task.await_many()

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :already_agent})) == 3
    assert agents(organisation) == 2
  end
end
