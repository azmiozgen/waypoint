defmodule Waypoint.Skills.Catalog do
  @moduledoc """
  Curated knowledge layered on top of the Proxify skill graph.

  The graph is a tree of categories, not a prerequisite graph, so this catalog adds what
  the planner needs: prerequisites, skill families (for effort transfer), effort per
  level, aliases for free-text matching, and goal templates. Everything is keyed by skill
  name and read from `priv/data/catalog.json` at compile time; tests check every name
  against the graph.
  """

  alias Waypoint.Skills.GoalTemplate

  @path Path.expand("../../../priv/data/catalog.json", __DIR__)
  @external_resource @path

  @catalog @path |> File.read!() |> JSON.decode!()

  @hours_per_level Map.new(@catalog["effort"]["hours_per_level"], fn {level, hours} ->
                     {String.to_integer(level), hours}
                   end)
  @multipliers @catalog["effort"]["multipliers"]
  @aliases @catalog["aliases"]
  @prerequisites @catalog["prerequisites"]
  @families @catalog["families"]
  @extra_skills @catalog["extra_skills"]

  @goals Enum.map(@catalog["goals"], fn goal ->
           %GoalTemplate{
             slug: goal["slug"],
             title: goal["title"],
             kind: goal["kind"],
             keywords: goal["keywords"],
             requirements: Enum.sort_by(goal["requirements"], fn {_name, level} -> -level end)
           }
         end)

  @levels %{1 => "aware", 2 => "beginner", 3 => "practitioner", 4 => "proficient", 5 => "expert"}

  @doc "Level labels, from 1 (aware) to 5 (expert)."
  @spec levels() :: %{(1..5) => String.t()}
  def levels, do: @levels

  @spec level_label(1..5) :: String.t()
  def level_label(level), do: Map.fetch!(@levels, level)

  @doc "Hours a typical developer needs to go from `level - 1` to `level` on a skill."
  @spec hours_for(String.t(), 1..5) :: float()
  def hours_for(skill_name, level) do
    Map.fetch!(@hours_per_level, level) * Map.get(@multipliers, skill_name, 1.0)
  end

  @doc "Names of the skills that should come before `skill_name`."
  @spec prerequisites(String.t()) :: [String.t()]
  def prerequisites(skill_name), do: Map.get(@prerequisites, skill_name, [])

  @doc "The whole prerequisite map, keyed by skill name."
  @spec prerequisite_map() :: %{String.t() => [String.t()]}
  def prerequisite_map, do: @prerequisites

  @doc "Families (e.g. \"SQL databases\") the skill belongs to."
  @spec families_of(String.t()) :: [String.t()]
  def families_of(skill_name) do
    for {family, members} <- @families, skill_name in members, do: family
  end

  @spec families() :: %{String.t() => [String.t()]}
  def families, do: @families

  @doc "Maps a lowercase alias such as \"k8s\" to its graph name, if there is one."
  @spec resolve_alias(String.t()) :: String.t() | nil
  def resolve_alias(term), do: Map.get(@aliases, String.downcase(term))

  @spec aliases() :: %{String.t() => String.t()}
  def aliases, do: @aliases

  @spec goals() :: [GoalTemplate.t()]
  def goals, do: @goals

  @spec goal(String.t() | nil) :: GoalTemplate.t() | nil
  def goal(nil), do: nil
  def goal(slug), do: Enum.find(@goals, &(&1.slug == slug))

  @doc """
  Skills the Proxify graph lacks but the catalog's goals need (Elixir, Phoenix, Rust).
  They are seeded as custom skills.
  """
  @spec extra_skills() :: [String.t()]
  def extra_skills, do: @extra_skills

  @doc "Every skill name the catalog mentions, for validation against the graph."
  @spec referenced_names() :: [String.t()]
  def referenced_names do
    [
      Map.keys(@multipliers),
      Map.values(@aliases),
      Map.keys(@prerequisites),
      List.flatten(Map.values(@prerequisites)),
      List.flatten(Map.values(@families)),
      Enum.flat_map(@goals, fn goal -> Enum.map(goal.requirements, &elem(&1, 0)) end)
    ]
    |> List.flatten()
    |> Enum.uniq()
  end
end
