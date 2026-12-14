# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Identity do
  @moduledoc """
  Identity: accounts, API tokens, organisations and their agents (MADR 0012, I5 to I8; MADR
  0013).

  - An **account** is what signs in. It has no name, e-mail address or password in this
    version. The node operator creates accounts with `mix occ.account.create`.
  - An **API token** authenticates one account. The operator issues one with
    `mix occ.token.issue`, which shows it once; only its SHA-256 digest is stored. A token can
    be revoked by the operator or by its own account, and a revoked token is refused exactly as
    an unknown one is.
  - An **organisation** exists on the node and acts through the accounts it designates, its
    **agents**. An account creates an organisation and becomes its first agent; an agent can
    designate and remove other agents. An organisation always keeps at least one agent.
  - The time of each account's **last authenticated action** is kept, to the minute, for the
    recovery rule of governance policy §9.1.

  Every function takes the acting party first: an `OCC.Identity.Actor` (an account, possibly
  acting for an organisation) or the `OCC.Identity.Operator`. Rights are checked here, at the
  time of the action. Authentication is the caller's: `authenticate/1` for an API token,
  `authenticate_account/1` for an application compiled with OCC that signs people in itself.

  Something that does not exist and something the actor may not see get the same answer,
  `{:error, :not_found}`; every way a token can be unusable gets `{:error, :unauthorized}`.

  Accounts and organisations have no federated actor: a member is never one (privacy modes
  §5.1, P2). This context knows nothing about communities, and other contexts call its public
  functions and never touch its schemas.
  """

  import Ecto.Query

  alias OCC.Identity.{Account, Actor, Agent, Operator, Organisation, Token}
  alias OCC.Repo

  # The last authenticated action is written at most once per this many seconds per account,
  # so that a burst of requests does not write the same row each time.
  @activity_resolution_seconds 60

  ## Accounts

  @doc """
  Creates an account. Only the operator creates accounts in this version; any other party gets
  `{:error, :not_found}`.
  """
  @spec create_account(Operator.t() | Actor.t()) :: {:ok, Account.t()} | {:error, :not_found}
  def create_account(%Operator{}) do
    {:ok, Repo.insert!(%Account{})}
  end

  def create_account(_actor), do: {:error, :not_found}

  ## Tokens

  @doc """
  Issues an API token for an account.

  Returns the token, which is shown to the caller this once and cannot be read back, and the
  stored record. Only the operator issues tokens in this version. An account that does not
  exist, and any party other than the operator, gives `{:error, :not_found}`.
  """
  @spec issue_token(Operator.t() | Actor.t(), term()) ::
          {:ok, String.t(), Token.t()} | {:error, :not_found}
  def issue_token(%Operator{}, account_id) do
    with {:ok, id} <- cast_id(account_id),
         %Account{} <- Repo.get(Account, id) do
      {token, digest} = Token.generate()
      record = Repo.insert!(%Token{account_id: id, digest: digest})
      {:ok, token, %{record | digest: nil}}
    else
      _ -> {:error, :not_found}
    end
  end

  def issue_token(_actor, _account_id), do: {:error, :not_found}

  @doc """
  Lists an account's tokens, revoked ones included, oldest first. The records hold no secret.

  The operator may list any account's tokens; an account only its own. Anything else, and an
  account that does not exist, gives `{:error, :not_found}`.
  """
  @spec list_tokens(Operator.t() | Actor.t(), term()) :: {:ok, [Token.t()]} | {:error, :not_found}
  def list_tokens(actor, account_id) do
    with {:ok, id} <- cast_id(account_id),
         {:ok, tokens} <- tokens_visible_to(actor),
         true <- Repo.exists?(from a in accounts_visible_to(actor), where: a.id == ^id) do
      {:ok,
       Repo.all(
         without_digest(
           from t in tokens, where: t.account_id == ^id, order_by: [t.inserted_at, t.id]
         )
       )}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  Revokes a token by its identifier. From then on the token is refused exactly as an unknown
  token is.

  The operator may revoke any token; an account only its own. Revoking a token that is already
  revoked keeps the first time of revocation and succeeds. A token that does not exist, or that
  the actor may not revoke, gives `{:error, :not_found}`.
  """
  @spec revoke_token(Operator.t() | Actor.t(), term()) :: {:ok, Token.t()} | {:error, :not_found}
  def revoke_token(actor, token_id) do
    # The actor's own scope is part of the one query, so another account's token and a token
    # that does not exist are both simply not found.
    with {:ok, id} <- cast_id(token_id),
         {:ok, tokens} <- tokens_visible_to(actor),
         {1, _} <-
           Repo.update_all(
             from(t in tokens,
               where: t.id == ^id,
               update: [set: [revoked_at: coalesce(t.revoked_at, type(^now(), :utc_datetime))]]
             ),
             []
           ) do
      {:ok, Repo.one!(without_digest(from t in Token, where: t.id == ^id))}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  One line describing a token for the operator: its identifier, when it was issued and, if
  revoked, when. It holds no secret.
  """
  @spec describe_token(Token.t()) :: String.t()
  def describe_token(%Token{id: id, inserted_at: issued, revoked_at: nil}),
    do: "#{id} issued #{issued}"

  def describe_token(%Token{id: id, inserted_at: issued, revoked_at: revoked}),
    do: "#{id} issued #{issued} revoked #{revoked}"

  # Token records handed out never carry the digest; only `authenticate/1` reads it.
  defp without_digest(query),
    do: from(t in query, select: struct(t, [:id, :account_id, :revoked_at, :inserted_at]))

  # The tokens an acting party may list and revoke: the operator all, an account acting for
  # itself its own, anyone else none.
  defp tokens_visible_to(%Operator{}), do: {:ok, from(t in Token)}

  defp tokens_visible_to(%Actor{account: %Account{id: id}, organisation: nil}),
    do: {:ok, from(t in Token, where: t.account_id == ^id)}

  defp tokens_visible_to(_actor), do: :error

  # The accounts whose tokens an acting party may list.
  defp accounts_visible_to(%Operator{}), do: Account

  defp accounts_visible_to(%Actor{account: %Account{id: id}}),
    do: from(a in Account, where: a.id == ^id)

  ## Authentication

  @doc """
  Authenticates an API token and records the account's authenticated action.

  Returns the account as an actor acting for itself. A token that is unknown, revoked,
  malformed or not a string gives `{:error, :unauthorized}`, the same answer by the same path:
  every input is hashed and looked up once.
  """
  @spec authenticate(term()) :: {:ok, Actor.t()} | {:error, :unauthorized}
  def authenticate(token) do
    digest = Token.digest(token)

    query =
      from t in Token,
        join: a in assoc(t, :account),
        where: t.digest == ^digest and is_nil(t.revoked_at),
        select: {t.digest, a}

    case Repo.one(query) do
      {stored, %Account{} = account} ->
        if :crypto.hash_equals(stored, digest) do
          {:ok, %Actor{account: record_authenticated_action(account)}}
        else
          {:error, :unauthorized}
        end

      nil ->
        {:error, :unauthorized}
    end
  end

  @doc """
  Returns the actor for an account that the caller has authenticated by its own means, and
  records the account's authenticated action.

  For an application compiled with OCC that signs people in itself (MADR 0012, I7); it is never
  reachable over the API. An account that does not exist gives `{:error, :unauthorized}`, as an
  unknown token does.
  """
  @spec authenticate_account(term()) :: {:ok, Actor.t()} | {:error, :unauthorized}
  def authenticate_account(account_id) do
    with {:ok, id} <- cast_id(account_id),
         %Account{} = account <- Repo.get(Account, id) do
      {:ok, %Actor{account: record_authenticated_action(account)}}
    else
      _ -> {:error, :unauthorized}
    end
  end

  defp record_authenticated_action(%Account{id: id} = account) do
    now = now()
    since = DateTime.add(now, -@activity_resolution_seconds, :second)

    query =
      from a in Account,
        where: a.id == ^id,
        where: is_nil(a.last_authenticated_at) or a.last_authenticated_at <= ^since

    case Repo.update_all(query, set: [last_authenticated_at: now]) do
      {1, _} ->
        %{account | last_authenticated_at: now}

      # Written less than a minute ago, possibly by a concurrent authentication since the
      # account was read: return the stored time, not the one read.
      {0, _} ->
        stored = Repo.one!(from a in Account, where: a.id == ^id, select: a.last_authenticated_at)
        %{account | last_authenticated_at: stored}
    end
  end

  ## Organisations and agents

  @doc """
  Creates an organisation. The acting account becomes its first agent, designated by itself.

  The actor must act for itself: an actor acting for an organisation, and the operator, get
  `{:error, :not_found}`. Returns `{:error, changeset}` for an invalid name.
  """
  @spec create_organisation(Actor.t() | Operator.t(), map()) ::
          {:ok, Organisation.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def create_organisation(%Actor{account: %Account{id: account_id}, organisation: nil}, attrs) do
    Repo.transact(fn ->
      with {:ok, organisation} <-
             %Organisation{} |> Organisation.changeset(attrs) |> Repo.insert() do
        Repo.insert!(%Agent{
          organisation_id: organisation.id,
          account_id: account_id,
          designated_by_account_id: account_id
        })

        {:ok, organisation}
      end
    end)
  end

  def create_organisation(_actor, _attrs), do: {:error, :not_found}

  @doc """
  Returns the actor acting for an organisation of which its account is an agent.

  An organisation that does not exist and one the account does not act for give the same
  answer, `{:error, :not_found}`.
  """
  @spec act_for(Actor.t(), term()) :: {:ok, Actor.t()} | {:error, :not_found}
  def act_for(%Actor{account: %Account{id: account_id} = account}, organisation_id) do
    with {:ok, id} <- cast_id(organisation_id),
         %Organisation{} = organisation <- agent_organisation(account_id, id, lock: false) do
      {:ok, %Actor{account: account, organisation: organisation}}
    else
      _ -> {:error, :not_found}
    end
  end

  def act_for(_actor, _organisation_id), do: {:error, :not_found}

  @doc """
  Lists the agents of the organisation the actor acts for, oldest first.

  Whether the account is still an agent is checked in the same query that reads the list, so
  both see the same state: an account removed meanwhile never sees the list as it is after its
  removal. An organisation always has an agent, so an empty result means the account is not
  one of them, and gives `{:error, :not_found}`.
  """
  @spec list_agents(Actor.t()) :: {:ok, [Agent.t()]} | {:error, :not_found}
  def list_agents(%Actor{
        account: %Account{id: account_id},
        organisation: %Organisation{id: organisation_id}
      }) do
    caller =
      from me in Agent,
        where: me.organisation_id == ^organisation_id and me.account_id == ^account_id

    query =
      from g in Agent,
        where: g.organisation_id == ^organisation_id and exists(caller),
        order_by: [g.inserted_at, g.account_id]

    case Repo.all(query) do
      [] -> {:error, :not_found}
      agents -> {:ok, agents}
    end
  end

  def list_agents(_actor), do: {:error, :not_found}

  @doc """
  Designates an account as an agent of the organisation the actor acts for. The new agent
  records the acting account as the one that designated it.

  Gives `{:error, :not_found}` if the actor no longer acts for the organisation or the account
  does not exist, and `{:error, :already_agent}` if it is an agent already.
  """
  @spec designate_agent(Actor.t(), term()) ::
          {:ok, Agent.t()} | {:error, :not_found | :already_agent}
  def designate_agent(actor, account_id) do
    Repo.transact(fn ->
      # The organisation row stays locked until the end of the transaction, so a concurrent
      # designation of the same account waits and then sees this one.
      with {:ok, organisation} <- current_organisation(actor, lock: true),
           {:ok, id} <- cast_id(account_id),
           true <- Repo.exists?(from a in Account, where: a.id == ^id),
           false <-
             Repo.exists?(
               from g in Agent,
                 where: g.organisation_id == ^organisation.id and g.account_id == ^id
             ) do
        {:ok,
         Repo.insert!(%Agent{
           organisation_id: organisation.id,
           account_id: id,
           designated_by_account_id: actor.account.id
         })}
      else
        true -> {:error, :already_agent}
        _ -> {:error, :not_found}
      end
    end)
  end

  @doc """
  Ends an account's designation as an agent of the organisation the actor acts for. An agent
  may remove itself.

  Gives `{:error, :not_found}` if the actor no longer acts for the organisation or the account
  is not one of its agents, and `{:error, :last_agent}` if it is the only one: an organisation
  always keeps an agent. The organisation is locked while its agents are counted, so two
  removals at the same time cannot leave it with none.
  """
  @spec remove_agent(Actor.t(), term()) :: :ok | {:error, :not_found | :last_agent}
  def remove_agent(actor, account_id) do
    result =
      Repo.transact(fn ->
        with {:ok, organisation} <- current_organisation(actor, lock: true),
             {:ok, id} <- cast_id(account_id) do
          delete_agent(organisation, id)
        else
          _ -> {:error, :not_found}
        end
      end)

    case result do
      {:ok, :removed} -> :ok
      error -> error
    end
  end

  # Runs with the organisation row locked by `current_organisation/2`.
  defp delete_agent(%Organisation{id: organisation_id}, account_id) do
    agents = from g in Agent, where: g.organisation_id == ^organisation_id

    cond do
      not Repo.exists?(from g in agents, where: g.account_id == ^account_id) ->
        {:error, :not_found}

      Repo.aggregate(agents, :count) == 1 ->
        {:error, :last_agent}

      true ->
        {1, _} = Repo.delete_all(from g in agents, where: g.account_id == ^account_id)
        {:ok, :removed}
    end
  end

  # The organisation the actor acts for, re-read now, if the account is still one of its
  # agents. With `lock: true` the organisation row is locked until the transaction ends.
  defp current_organisation(
         %Actor{account: %Account{id: account_id}, organisation: %Organisation{id: id}},
         lock: lock
       ) do
    case agent_organisation(account_id, id, lock: lock) do
      %Organisation{} = organisation -> {:ok, organisation}
      nil -> {:error, :not_found}
    end
  end

  defp current_organisation(_actor, _opts), do: {:error, :not_found}

  defp agent_organisation(account_id, organisation_id, lock: lock) do
    query =
      from o in Organisation,
        join: g in Agent,
        on: g.organisation_id == o.id,
        where: o.id == ^organisation_id and g.account_id == ^account_id

    query = if lock, do: lock(query, "FOR UPDATE"), else: query
    Repo.one(query)
  end

  ## Helpers

  defp cast_id(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> :error
    end
  end

  defp now, do: DateTime.utc_now(:second)
end
