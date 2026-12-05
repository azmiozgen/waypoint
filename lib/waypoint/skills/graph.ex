defmodule Waypoint.Skills.Graph do
  @moduledoc """
  An in-memory view of every skill (graph and custom) with the lookups the gap analysis
  and the planner need.

  Pure data: build one per request with `Waypoint.Skills.graph/0` and pass it around.
  """

  alias Waypoint.Skills.{Catalog, Skill}

  defstruct skills: %{}, ids_by_name: %{}

  @type skill_id :: pos_integer()
  @type t :: %__MODULE__{
          skills: %{skill_id() => Skill.t()},
          ids_by_name: %{String.t() => skill_id()}
        }

  @typedoc "Why a skill will be quicker to learn, given one the developer already knows."
  @type transfer :: %{discount: float(), from: String.t(), reason: String.t()}

  # A known skill only speeds up related learning once it is at practitioner level.
  @transfer_min_level 3

  @spec new([Skill.t()]) :: t()
  def new(skills) do
    %__MODULE__{
      skills: Map.new(skills, &{&1.id, &1}),
      ids_by_name: Map.new(skills, &{String.downcase(&1.name), &1.id})
    }
  end

  @spec skill!(t(), skill_id()) :: Skill.t()
  def skill!(%__MODULE__{skills: skills}, id), do: Map.fetch!(skills, id)

  @spec name(t(), skill_id()) :: String.t()
  def name(graph, id), do: skill!(graph, id).name

  @doc """
  Finds a skill by name, case-insensitively, falling back to the catalog's aliases
  (so "k8s" finds Kubernetes and "go" finds Golang).
  """
  @spec lookup(t(), String.t()) :: {:ok, skill_id()} | :error
  def lookup(%__MODULE__{ids_by_name: ids}, name) do
    normalized = name |> String.trim() |> String.downcase()

    case Map.fetch(ids, normalized) do
      {:ok, id} ->
        {:ok, id}

      :error ->
        case Catalog.resolve_alias(normalized) do
          nil -> :error
          canonical -> Map.fetch(ids, String.downcase(canonical))
        end
    end
  end

  @doc """
  The skills a piece of prose names, by name or catalog alias, in the order they first
  appear. Matches whole words only ("Go" is not found in "good"), and skips aliases
  shorter than three characters, which are ordinary words in prose ("go", "ts").
  """
  @spec mentioned(t(), String.t() | nil) :: [skill_id()]
  def mentioned(_graph, nil), do: []

  def mentioned(%__MODULE__{ids_by_name: ids} = graph, text) do
    text = String.downcase(text)

    aliases =
      for {term, name} <- Catalog.aliases(),
          String.length(term) >= 3,
          {:ok, id} <- [lookup(graph, name)],
          do: {term, id}

    (Enum.to_list(ids) ++ aliases)
    |> Enum.flat_map(fn {term, id} ->
      case Regex.run(~r/(?<![\w.#+])#{Regex.escape(term)}(?![\w#+])/u, text, return: :index) do
        [{position, _length}] -> [{position, id}]
        nil -> []
      end
    end)
    |> Enum.sort()
    |> Enum.map(&elem(&1, 1))
    |> Enum.uniq()
  end

  @doc "IDs of the skills that should be learned before `id`, per the catalog."
  @spec prerequisites(t(), skill_id()) :: [skill_id()]
  def prerequisites(graph, id) do
    graph
    |> name(id)
    |> Catalog.prerequisites()
    |> Enum.flat_map(fn prerequisite ->
      case lookup(graph, prerequisite) do
        {:ok, prerequisite_id} -> [prerequisite_id]
        :error -> []
      end
    end)
  end

  @doc """
  The strongest effort discount the developer gets on `id` from a skill they already
  know at practitioner level or higher, or `nil` when nothing transfers.

  Relations, strongest first: they know a child of the skill (knowing React.js means
  using JavaScript daily), the skill shares a curated family with one they know (MySQL
  and PostgreSQL), or they know the skill's parent in the graph.
  """
  @spec transfer(t(), skill_id(), %{skill_id() => 1..5}) :: transfer() | nil
  def transfer(graph, id, known_levels) do
    target = skill!(graph, id)

    known_levels
    |> Enum.filter(fn {known_id, level} -> known_id != id and level >= @transfer_min_level end)
    |> Enum.flat_map(fn {known_id, _level} -> relations(target, skill!(graph, known_id)) end)
    |> Enum.max_by(& &1.discount, fn -> nil end)
  end

  defp relations(target, known) do
    shared_family =
      target.name
      |> Catalog.families_of()
      |> Enum.find(&(&1 in Catalog.families_of(known.name)))

    [
      known.parent_id == target.id &&
        %{discount: 0.4, from: known.name, reason: "you already use it through #{known.name}"},
      shared_family &&
        %{
          discount: 0.3,
          from: known.name,
          reason: "it is in the same family (#{shared_family}) as #{known.name}"
        },
      target.parent_id == known.id &&
        %{discount: 0.2, from: known.name, reason: "it builds on #{known.name}"}
    ]
    |> Enum.filter(& &1)
  end
end
