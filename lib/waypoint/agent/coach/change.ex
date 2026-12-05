defmodule Waypoint.Agent.Coach.Change do
  @moduledoc """
  One change the coach proposes to a profile, and how to apply it.

  The set of actions is fixed and each one maps onto an existing context function, so
  a proposal can never do anything the developer couldn't do by hand in the UI.
  """

  alias Waypoint.Profiles
  alias Waypoint.Profiles.Profile
  alias Waypoint.Skills.Catalog

  @actions ~w(focus unfocus set_skill_level add_to_goal remove_from_goal set_target)

  @enforce_keys [:action, :skill_name]
  defstruct [:action, :skill_id, :skill_name, level: 0]

  @type t :: %__MODULE__{
          action: String.t(),
          skill_id: pos_integer() | nil,
          skill_name: String.t(),
          level: 0..5
        }

  @spec actions() :: [String.t()]
  def actions, do: @actions

  @doc """
  Builds a change if the action and level make sense together; `skill_id` is nil only
  for `add_to_goal` of a skill outside the graph, which is then created as custom.
  """
  @spec new(String.t(), pos_integer() | nil, String.t(), integer()) :: {:ok, t()} | :error
  def new(action, skill_id, skill_name, level) do
    if valid?(action, skill_id, level) do
      level = if action in ~w(focus unfocus remove_from_goal), do: 0, else: level
      {:ok, %__MODULE__{action: action, skill_id: skill_id, skill_name: skill_name, level: level}}
    else
      :error
    end
  end

  defp valid?("add_to_goal", _skill_id, level), do: level in 1..5
  defp valid?(_action, nil, _level), do: false
  defp valid?("set_target", _skill_id, level), do: level in 1..5
  defp valid?("set_skill_level", _skill_id, level), do: level in 0..5
  defp valid?(action, _skill_id, _level), do: action in ~w(focus unfocus remove_from_goal)

  @doc "A short label for the button that applies the change."
  @spec describe(t()) :: String.t()
  def describe(%__MODULE__{action: "focus", skill_name: name}), do: "Put #{name} first"
  def describe(%__MODULE__{action: "unfocus", skill_name: name}), do: "Stop putting #{name} first"

  def describe(%__MODULE__{action: "set_skill_level", skill_name: name, level: 0}),
    do: "Remove #{name} from your skills"

  def describe(%__MODULE__{action: "set_skill_level", skill_name: name, level: level}),
    do: "You know #{name} at level #{level} (#{Catalog.level_label(level)})"

  def describe(%__MODULE__{action: "add_to_goal", skill_name: name, level: level}),
    do: "Add #{name} to the goal, up to #{Catalog.level_label(level)}"

  def describe(%__MODULE__{action: "remove_from_goal", skill_name: name}),
    do: "Drop #{name} from the goal"

  def describe(%__MODULE__{action: "set_target", skill_name: name, level: level}),
    do: "Aim for #{name} at #{Catalog.level_label(level)}"

  @doc "Applies the change through the profile context and returns the updated profile."
  @spec apply_to(t(), Profile.t()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def apply_to(%__MODULE__{action: "focus", skill_id: id}, profile),
    do: Profiles.focus(profile, id)

  def apply_to(%__MODULE__{action: "unfocus", skill_id: id}, profile),
    do: Profiles.unfocus(profile, id)

  def apply_to(%__MODULE__{action: "set_skill_level", skill_id: id, level: 0}, profile),
    do: Profiles.remove_skill(profile, id)

  def apply_to(%__MODULE__{action: "set_skill_level", skill_name: name, level: level}, profile),
    do: Profiles.put_skill(profile, name, level)

  def apply_to(%__MODULE__{action: action, skill_name: name, level: level}, profile)
      when action in ["add_to_goal", "set_target"],
      do: Profiles.add_requirement(profile, name, level, "Agreed with the coach")

  def apply_to(%__MODULE__{action: "remove_from_goal", skill_id: id}, profile) do
    case Enum.find(Profiles.active_requirements(profile), &(&1.skill_id == id)) do
      nil -> Profiles.exclude_skill(profile, id)
      requirement -> Profiles.remove_requirement(profile, requirement.id)
    end
  end
end
