defmodule Waypoint.Skills do
  @moduledoc """
  The skill catalogue: the Proxify skill graph plus custom skills users or the agent add.
  """

  import Ecto.Query, warn: false

  alias Waypoint.Repo
  alias Waypoint.Skills.{Catalog, Graph, Skill}

  @graph_file "data/skills.json"

  @spec list_skills() :: [Skill.t()]
  def list_skills do
    Repo.all(from s in Skill, order_by: fragment("lower(?)", s.name))
  end

  @spec get_skill!(pos_integer()) :: Skill.t()
  def get_skill!(id), do: Repo.get!(Skill, id)

  @doc "A fresh in-memory graph of every skill, for gap analysis and planning."
  @spec graph() :: Graph.t()
  def graph, do: Graph.new(Repo.all(Skill))

  @doc """
  Finds a skill by name or alias, or creates it as a custom skill.

  This is how skills outside the Proxify graph (Elixir, Rust, ...) enter the system,
  whether a user types them or the agent proposes them.
  """
  @spec find_or_create_skill(String.t()) :: {:ok, Skill.t()} | {:error, Ecto.Changeset.t()}
  def find_or_create_skill(name) do
    case Graph.lookup(graph(), name) do
      {:ok, id} -> {:ok, get_skill!(id)}
      :error -> %Skill{} |> Skill.custom_changeset(%{name: name}) |> Repo.insert()
    end
  end

  @doc """
  Loads `priv/data/skills.json` into the database, keeping the graph's own IDs, plus
  the catalog's extra skills as custom skills. Idempotent: existing skills are left alone.
  """
  @spec seed_graph!() :: non_neg_integer()
  def seed_graph! do
    now = DateTime.utc_now(:second)

    rows =
      :waypoint
      |> Application.app_dir(Path.join("priv", @graph_file))
      |> File.read!()
      |> JSON.decode!()
      |> Enum.map(fn skill ->
        %{
          id: skill["id"],
          name: skill["name"],
          parent_id: skill["parent_id"],
          custom: false,
          inserted_at: now,
          updated_at: now
        }
      end)

    # Insert without parents first, then link them: the file lists some children before
    # their parents, and foreign keys are checked per statement.
    {:ok, inserted} =
      Repo.transaction(fn ->
        {inserted, _} =
          Repo.insert_all(Skill, Enum.map(rows, &%{&1 | parent_id: nil}), on_conflict: :nothing)

        for %{id: id, parent_id: parent_id} <- rows, parent_id != nil do
          Repo.update_all(from(s in Skill, where: s.id == ^id), set: [parent_id: parent_id])
        end

        inserted
      end)

    for name <- Catalog.extra_skills(), do: {:ok, _} = find_or_create_skill(name)

    inserted
  end
end
