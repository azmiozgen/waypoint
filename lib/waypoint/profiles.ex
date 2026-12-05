defmodule Waypoint.Profiles do
  @moduledoc """
  Skill profiles: who the developer is, the skills they have, and the skills their goal
  requires.
  """

  import Ecto.Query, warn: false

  alias Waypoint.Repo
  alias Waypoint.Profiles.{Profile, ProfileSkill, Requirement}
  alias Waypoint.Skills
  alias Waypoint.Skills.Catalog

  @preloads [skills: :skill, requirements: :skill]

  ## Profiles

  @spec list_profiles() :: [Profile.t()]
  def list_profiles do
    Repo.all(from p in Profile, order_by: [desc: p.updated_at], preload: ^@preloads)
  end

  @spec get_profile!(pos_integer()) :: Profile.t()
  def get_profile!(id), do: Profile |> Repo.get!(id) |> Repo.preload(@preloads)

  @spec get_profile(pos_integer()) :: Profile.t() | nil
  def get_profile(id) do
    case Repo.get(Profile, id) do
      nil -> nil
      profile -> Repo.preload(profile, @preloads)
    end
  end

  @doc "Reloads a profile with its skills and requirements."
  @spec reload(Profile.t()) :: Profile.t()
  def reload(%Profile{id: id}), do: get_profile!(id)

  @spec create_profile(map()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def create_profile(attrs) do
    with {:ok, profile} <- %Profile{} |> Profile.changeset(attrs) |> Repo.insert() do
      maybe_apply_template(profile, nil)
    end
  end

  @doc """
  Updates a profile. Choosing a different goal template replaces the template's
  requirements; requirements the user added by hand are kept.
  """
  @spec update_profile(Profile.t(), map()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def update_profile(%Profile{} = profile, attrs) do
    with {:ok, updated} <- profile |> Profile.changeset(attrs) |> Repo.update() do
      maybe_apply_template(updated, profile.goal_template)
    end
  end

  @spec delete_profile(Profile.t()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def delete_profile(%Profile{} = profile), do: Repo.delete(profile)

  @spec change_profile(Profile.t(), map()) :: Ecto.Changeset.t()
  def change_profile(%Profile{} = profile, attrs \\ %{}), do: Profile.changeset(profile, attrs)

  defp maybe_apply_template(%Profile{goal_template: same} = profile, same),
    do: {:ok, reload(profile)}

  defp maybe_apply_template(%Profile{goal_template: nil} = profile, _), do: {:ok, reload(profile)}

  defp maybe_apply_template(%Profile{goal_template: slug} = profile, _previous) do
    requirements =
      for {name, level} <- Catalog.goal(slug).requirements,
          {:ok, skill} <- [Skills.find_or_create_skill(name)] do
        %{skill_id: skill.id, target_level: level, rationale: nil}
      end

    replace_goal_requirements(profile, "template", requirements)
  end

  ## Skills the developer has

  @doc "A map of skill ID to level, the shape gap analysis and planning work with."
  @spec known_levels(Profile.t()) :: %{pos_integer() => 1..5}
  def known_levels(%Profile{skills: skills}) when is_list(skills) do
    Map.new(skills, &{&1.skill_id, &1.level})
  end

  @doc "Adds a skill by name (graph, alias or new custom skill) or changes its level."
  @spec put_skill(Profile.t(), String.t(), 1..5) ::
          {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def put_skill(%Profile{} = profile, skill_name, level) do
    with {:ok, skill} <- Skills.find_or_create_skill(skill_name),
         {:ok, _} <- upsert_skill_level(profile, skill.id, level) do
      {:ok, reload(profile)}
    end
  end

  @doc """
  Raises a skill to `level` if the developer is below it. Used when they finish a step.
  Never lowers a level.
  """
  @spec raise_skill_level(Profile.t(), pos_integer(), 1..5) :: {:ok, Profile.t()}
  def raise_skill_level(%Profile{} = profile, skill_id, level) do
    if Map.get(known_levels(profile), skill_id, 0) < level do
      {:ok, _} = upsert_skill_level(profile, skill_id, level)
    end

    {:ok, reload(profile)}
  end

  @spec remove_skill(Profile.t(), pos_integer()) :: {:ok, Profile.t()}
  def remove_skill(%Profile{} = profile, skill_id) do
    Repo.delete_all(
      from ps in ProfileSkill, where: ps.profile_id == ^profile.id and ps.skill_id == ^skill_id
    )

    {:ok, reload(profile)}
  end

  defp upsert_skill_level(profile, skill_id, level) do
    %ProfileSkill{profile_id: profile.id, skill_id: skill_id}
    |> ProfileSkill.changeset(%{level: level})
    |> Repo.insert(
      on_conflict: [set: [level: level, updated_at: DateTime.utc_now(:second)]],
      conflict_target: [:profile_id, :skill_id]
    )
  end

  ## Target date

  @doc """
  Sets the target finish date to `estimate` if the developer has none yet, so the first
  real plan becomes the promise later plans are measured against.
  """
  @spec adopt_target_finish(Profile.t(), Date.t() | nil) :: {:ok, Profile.t()}
  def adopt_target_finish(%Profile{target_finish_on: nil} = profile, %Date{} = estimate) do
    {:ok, _} = profile |> Ecto.Changeset.change(target_finish_on: estimate) |> Repo.update()
    {:ok, reload(profile)}
  end

  def adopt_target_finish(%Profile{} = profile, _estimate), do: {:ok, profile}

  ## Focus

  @doc """
  Sets the skills the developer wants first, in order. The planner moves their steps,
  and the prerequisites those steps need, to the front of the path.
  """
  @spec set_focus(Profile.t(), [pos_integer()]) :: {:ok, Profile.t()}
  def set_focus(%Profile{} = profile, skill_ids) when is_list(skill_ids) do
    {:ok, _} =
      profile
      |> Ecto.Changeset.change(focus_skill_ids: Enum.uniq(skill_ids))
      |> Repo.update()

    {:ok, reload(profile)}
  end

  @spec focus(Profile.t(), pos_integer()) :: {:ok, Profile.t()}
  def focus(%Profile{focus_skill_ids: ids} = profile, skill_id),
    do: set_focus(profile, ids ++ [skill_id])

  @spec unfocus(Profile.t(), pos_integer()) :: {:ok, Profile.t()}
  def unfocus(%Profile{focus_skill_ids: ids} = profile, skill_id),
    do: set_focus(profile, List.delete(ids, skill_id))

  ## Requirements of the goal

  @doc "Requirements that count towards the goal (not removed by the user)."
  @spec active_requirements(Profile.t()) :: [Requirement.t()]
  def active_requirements(%Profile{requirements: requirements}) when is_list(requirements) do
    Enum.reject(requirements, & &1.removed)
  end

  @doc """
  Replaces the requirements that come from the goal (template or agent) with a new set.
  Requirements the user added by hand win over the new set and are kept.
  """
  @spec replace_goal_requirements(Profile.t(), String.t(), [map()]) :: {:ok, Profile.t()}
  def replace_goal_requirements(%Profile{} = profile, source, requirements)
      when source in ["template", "agent"] do
    now = DateTime.utc_now(:second)

    Repo.transaction(fn ->
      Repo.delete_all(
        from r in Requirement,
          where: r.profile_id == ^profile.id and r.source in ["template", "agent"]
      )

      rows =
        for requirement <- Enum.uniq_by(requirements, & &1.skill_id) do
          %{
            profile_id: profile.id,
            skill_id: requirement.skill_id,
            target_level: requirement.target_level,
            rationale: requirement.rationale,
            source: source,
            removed: false,
            inserted_at: now,
            updated_at: now
          }
        end

      Repo.insert_all(Requirement, rows, on_conflict: :nothing)
    end)

    {:ok, reload(profile)}
  end

  @doc """
  Adds a requirement by skill name (creating a custom skill if needed), or brings a
  removed one back at the given level.
  """
  @spec add_requirement(Profile.t(), String.t(), 1..5, String.t() | nil) ::
          {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def add_requirement(%Profile{} = profile, skill_name, target_level, rationale \\ nil) do
    with {:ok, skill} <- Skills.find_or_create_skill(skill_name),
         {:ok, _} <-
           %Requirement{profile_id: profile.id, skill_id: skill.id}
           |> Requirement.changeset(%{
             target_level: target_level,
             source: "user",
             rationale: rationale
           })
           |> Repo.insert(
             on_conflict: [
               set: [
                 target_level: target_level,
                 removed: false,
                 updated_at: DateTime.utc_now(:second)
               ]
             ],
             conflict_target: [:profile_id, :skill_id]
           ) do
      {:ok, reload(profile)}
    end
  end

  @doc """
  Removes a requirement from the goal. Hand-added ones are deleted; ones from a template
  or the agent are only marked removed, so they can be restored.
  """
  @spec remove_requirement(Profile.t(), pos_integer()) :: {:ok, Profile.t()}
  def remove_requirement(%Profile{} = profile, requirement_id) do
    requirement = Repo.get_by!(Requirement, id: requirement_id, profile_id: profile.id)

    case requirement.source do
      "user" -> Repo.delete!(requirement)
      _ -> requirement |> Ecto.Changeset.change(removed: true) |> Repo.update!()
    end

    {:ok, reload(profile)}
  end

  @doc """
  Brings a removed requirement back. A skill that was only excluded (see
  `exclude_skill/2`) simply stops being excluded.
  """
  @spec restore_requirement(Profile.t(), pos_integer()) :: {:ok, Profile.t()}
  def restore_requirement(%Profile{} = profile, requirement_id) do
    case Repo.get_by!(Requirement, id: requirement_id, profile_id: profile.id) do
      %Requirement{source: "user", removed: true} = exclusion -> Repo.delete!(exclusion)
      requirement -> requirement |> Ecto.Changeset.change(removed: false) |> Repo.update!()
    end

    {:ok, reload(profile)}
  end

  @doc """
  Keeps a skill out of the gap even when another skill lists it as a prerequisite
  (for example, the developer learns Docker at work and doesn't want it on the path).
  """
  @spec exclude_skill(Profile.t(), pos_integer()) :: {:ok, Profile.t()}
  def exclude_skill(%Profile{} = profile, skill_id) do
    %Requirement{profile_id: profile.id, skill_id: skill_id}
    |> Requirement.changeset(%{target_level: 1, source: "user", removed: true})
    |> Repo.insert!(
      on_conflict: [set: [removed: true, updated_at: DateTime.utc_now(:second)]],
      conflict_target: [:profile_id, :skill_id]
    )

    {:ok, reload(profile)}
  end
end
