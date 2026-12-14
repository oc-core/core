# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity.OrganisationsTest do
  use OCC.DataCase, async: true

  alias OCC.Identity
  alias OCC.Identity.{Actor, Agent, Operator, Organisation}

  defp person! do
    {:ok, account} = Identity.create_account(%Operator{})
    {:ok, actor} = Identity.authenticate_account(account.id)
    actor
  end

  defp organisation!(person, name \\ "Example Association") do
    {:ok, organisation} = Identity.create_organisation(person, %{name: name})
    organisation
  end

  describe "creating an organisation" do
    test "makes the creator its first agent, designated by itself" do
      person = person!()
      organisation = organisation!(person, "  Example Association  ")

      assert organisation.name == "Example Association"

      assert [%Agent{} = agent] = Repo.all(Agent)
      assert agent.organisation_id == organisation.id
      assert agent.account_id == person.account.id
      assert agent.designated_by_account_id == person.account.id
    end

    test "refuses an empty or too long name, or one with control or bidi characters" do
      person = person!()

      bidi_controls =
        [0x061C, 0x200E, 0x200F] ++ Enum.to_list(0x202A..0x202E) ++ Enum.to_list(0x2066..0x2069)

      names =
        ["", "   ", String.duplicate("a", 201), "line\nbreak", nil] ++
          Enum.map(bidi_controls, &("Example" <> <<&1::utf8>> <> "name"))

      for name <- names do
        assert {:error, %Ecto.Changeset{}} = Identity.create_organisation(person, %{name: name})
      end

      assert Repo.aggregate(Organisation, :count) == 0
      assert Repo.aggregate(Agent, :count) == 0
    end

    test "refuses a name that is not valid UTF-8 with a changeset" do
      for name <- [<<"Example", 0xFF>>, <<0xC3>>, <<"A", 0xED, 0xA0, 0x80>>] do
        assert {:error, %Ecto.Changeset{} = changeset} =
                 Identity.create_organisation(person!(), %{name: name})

        assert %{name: ["must be valid UTF-8"]} = errors_on(changeset)
      end

      assert Repo.aggregate(Organisation, :count) == 0
    end

    test "refuses line separators and unassigned code points inside a name" do
      for name <- ["Example\u2028Name", "Example\u2029Name", "Example" <> <<0x0378::utf8>>] do
        assert {:error, %Ecto.Changeset{}} =
                 Identity.create_organisation(person!(), %{name: name})
      end
    end

    test "refuses a name made only of invisible or blank characters" do
      for cp <-
            [0x200B, 0xFEFF, 0x2060, 0x00AD, 0xE0041, 0x0301] ++
              [0x115F, 0x1160, 0x3164, 0xFFA0, 0x2800] do
        assert {:error, %Ecto.Changeset{}} =
                 Identity.create_organisation(person!(), %{name: <<cp::utf8>>})
      end
    end

    test "is refused to an actor acting for an organisation and to the operator" do
      person = person!()
      {:ok, acting} = Identity.act_for(person, organisation!(person).id)

      assert {:error, :not_found} = Identity.create_organisation(acting, %{name: "Another"})
      assert {:error, :not_found} = Identity.create_organisation(%Operator{}, %{name: "Another"})
      assert Repo.aggregate(Organisation, :count) == 1
    end

    test "accepts joiners and non-joiners, which some scripts need" do
      assert {:ok, _} = Identity.create_organisation(person!(), %{name: "می\u200Cخواهم"})
    end

    test "accepts 200 characters and counts code points, not bytes" do
      assert {:ok, _} =
               Identity.create_organisation(person!(), %{name: String.duplicate("é", 200)})
    end
  end

  describe "acting for an organisation" do
    test "an agent acts for its organisation, and both identities are recorded" do
      first = person!()
      organisation = organisation!(first)
      second = person!()

      assert {:ok, %Actor{} = acting} = Identity.act_for(first, organisation.id)
      assert acting.account.id == first.account.id
      assert acting.organisation.id == organisation.id

      assert Actor.attribution(acting) == %{
               account_id: first.account.id,
               organisation_id: organisation.id
             }

      # The agent's action for the organisation is kept with the organisation and the
      # account that performed it.
      assert {:ok, %Agent{} = designated} = Identity.designate_agent(acting, second.account.id)
      stored = Repo.get_by!(Agent, account_id: second.account.id)
      assert stored == designated
      assert stored.organisation_id == organisation.id
      assert stored.designated_by_account_id == first.account.id

      # The new agent acts for the organisation too, as itself.
      assert {:ok, second_acting} = Identity.act_for(second, organisation.id)

      assert Actor.attribution(second_acting) == %{
               account_id: second.account.id,
               organisation_id: organisation.id
             }
    end

    test "a person acting for itself is attributed to the account alone" do
      person = person!()
      assert Actor.attribution(person) == %{account_id: person.account.id, organisation_id: nil}
    end

    test "an organisation one is not an agent of and one that does not exist look the same" do
      owner = person!()
      organisation = organisation!(owner)
      stranger = person!()

      assert Identity.act_for(stranger, organisation.id) == {:error, :not_found}
      assert Identity.act_for(stranger, Ecto.UUID.generate()) == {:error, :not_found}
      assert Identity.act_for(stranger, "not-an-id") == {:error, :not_found}
      assert Identity.act_for(%Operator{}, organisation.id) == {:error, :not_found}
    end

    test "a forged actor for an organisation the account is not an agent of acts for nothing" do
      organisation = organisation!(person!())
      stranger = person!()
      forged = %Actor{stranger | organisation: organisation}

      assert {:error, :not_found} = Identity.list_agents(forged)
      assert {:error, :not_found} = Identity.designate_agent(forged, stranger.account.id)
      assert {:error, :not_found} = Identity.remove_agent(forged, stranger.account.id)
      assert Repo.aggregate(Agent, :count) == 1
    end

    test "an agent that has been removed can no longer act with an actor it still holds" do
      first = person!()
      organisation = organisation!(first)
      second = person!()
      {:ok, first_acting} = Identity.act_for(first, organisation.id)
      {:ok, _} = Identity.designate_agent(first_acting, second.account.id)
      {:ok, second_acting} = Identity.act_for(second, organisation.id)

      assert :ok = Identity.remove_agent(first_acting, second.account.id)

      assert {:error, :not_found} = Identity.list_agents(second_acting)
      assert {:error, :not_found} = Identity.designate_agent(second_acting, second.account.id)
      assert {:error, :not_found} = Identity.act_for(second, organisation.id)
    end
  end

  describe "agents" do
    setup do
      first = person!()
      organisation = organisation!(first)
      {:ok, acting} = Identity.act_for(first, organisation.id)
      %{first: first, organisation: organisation, acting: acting}
    end

    test "are listed for the organisation acted for", %{acting: acting, first: first} do
      second = person!()
      {:ok, _} = Identity.designate_agent(acting, second.account.id)

      assert {:ok, agents} = Identity.list_agents(acting)

      assert MapSet.new(agents, & &1.account_id) ==
               MapSet.new([first.account.id, second.account.id])
    end

    test "the check and the list are one query, so they see the same state", %{acting: acting} do
      handler = "agents-#{System.unique_integer([:positive])}"
      test = self()

      :telemetry.attach(
        handler,
        [:occ, :repo, :query],
        fn _event, _measures, meta, _config ->
          if self() == test, do: send(test, {:query, meta.query})
        end,
        nil
      )

      try do
        assert {:ok, [_]} = Identity.list_agents(acting)
      after
        :telemetry.detach(handler)
      end

      assert_received {:query, sql}
      assert sql =~ ~r/\bexists\(/i
      refute_received {:query, _}
    end

    test "designating an agent twice is refused", %{acting: acting} do
      second = person!()
      assert {:ok, _} = Identity.designate_agent(acting, second.account.id)
      assert {:error, :already_agent} = Identity.designate_agent(acting, second.account.id)
    end

    test "designating an account that does not exist is refused", %{acting: acting} do
      assert {:error, :not_found} = Identity.designate_agent(acting, Ecto.UUID.generate())
      assert {:error, :not_found} = Identity.designate_agent(acting, "not-an-id")
    end

    test "the last agent cannot be removed, also not by itself", %{acting: acting, first: first} do
      assert {:error, :last_agent} = Identity.remove_agent(acting, first.account.id)
      assert {:ok, [_]} = Identity.list_agents(acting)
    end

    test "an agent may remove itself while another remains", %{acting: acting, first: first} do
      second = person!()
      {:ok, _} = Identity.designate_agent(acting, second.account.id)

      assert :ok = Identity.remove_agent(acting, first.account.id)
      assert {:error, :not_found} = Identity.list_agents(acting)
    end

    test "removing an account that is not an agent is refused", %{acting: acting} do
      assert {:error, :not_found} = Identity.remove_agent(acting, person!().account.id)
      assert {:error, :not_found} = Identity.remove_agent(acting, "not-an-id")
    end

    test "an agent of one organisation cannot act on another", %{acting: acting} do
      other_owner = person!()
      other = organisation!(other_owner, "Other Association")

      assert {:error, :not_found} = Identity.act_for(acting, other.id)
      assert {:error, :not_found} = Identity.remove_agent(acting, other_owner.account.id)
    end
  end

  describe "database rules" do
    test "an account that designated an agent cannot be deleted while the record stands" do
      first = person!()
      {:ok, acting} = Identity.act_for(first, organisation!(first).id)
      second = person!()
      {:ok, _} = Identity.designate_agent(acting, second.account.id)

      assert_raise Ecto.ConstraintError, fn -> Repo.delete!(first.account) end
    end

    test "an account that is an agent cannot be deleted, so an organisation keeps one" do
      person = person!()
      organisation!(person)

      assert_raise Ecto.ConstraintError, fn -> Repo.delete!(person.account) end
      assert Repo.aggregate(Agent, :count) == 1
    end

    test "the account of the only agent left after a removal cannot be deleted" do
      first = person!()
      {:ok, acting} = Identity.act_for(first, organisation!(first).id)
      second = person!()
      {:ok, _} = Identity.designate_agent(acting, second.account.id)
      :ok = Identity.remove_agent(acting, first.account.id)

      assert_raise Ecto.ConstraintError, fn -> Repo.delete!(second.account) end
      assert Repo.aggregate(Agent, :count) == 1
    end

    test "the database refuses a name over 200 characters without the changeset" do
      assert_raise Postgrex.Error, ~r/name_length/, fn ->
        Repo.query!(
          "INSERT INTO organisations (id, name, inserted_at, updated_at) " <>
            "VALUES (gen_random_uuid(), $1, now(), now())",
          [String.duplicate("a", 201)]
        )
      end
    end
  end
end
