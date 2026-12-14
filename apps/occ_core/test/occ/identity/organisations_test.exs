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

    test "refuses an empty, too long or control-character name, and writes nothing" do
      person = person!()

      for name <- [
            "",
            "   ",
            String.duplicate("a", 201),
            "line\nbreak",
            "Example\u202Eesrever",
            "a\u2066b",
            nil
          ] do
        assert {:error, %Ecto.Changeset{}} = Identity.create_organisation(person, %{name: name})
      end

      assert Repo.aggregate(Organisation, :count) == 0
      assert Repo.aggregate(Agent, :count) == 0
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
end
