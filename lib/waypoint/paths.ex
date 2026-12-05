defmodule Waypoint.Paths do
  @moduledoc """
  Learning paths: building them from the gap analysis, versioning them when the goal
  changes, and tracking progress through their steps.
  """

  import Ecto.Query, warn: false

  alias Waypoint.{Gaps, Profiles, Repo, Skills}
  alias Waypoint.Paths.{LearningPath, Pace, Planner, Progress, Step}
  alias Waypoint.Profiles.Profile

  @doc "The profile's current path with steps (and their skills) in order, or `nil`."
  @spec active_path(Profile.t() | pos_integer()) :: LearningPath.t() | nil
  def active_path(%Profile{id: id}), do: active_path(id)

  def active_path(profile_id) do
    Repo.one(
      from p in LearningPath,
        where: p.profile_id == ^profile_id and p.active,
        preload: [steps: :skill]
    )
  end

  @spec progress(LearningPath.t(), Profile.t()) :: Progress.t()
  def progress(%LearningPath{} = path, %Profile{weekly_minutes: weekly_minutes}) do
    Progress.compute(path, weekly_minutes)
  end

  @doc "Whether the developer will finish by their target date at their weekly time."
  @spec pace(Progress.t(), Profile.t(), Date.t()) :: Pace.t()
  def pace(%Progress{} = progress, %Profile{} = profile, today \\ Date.utc_today()) do
    Pace.compute(progress, profile.target_finish_on, today)
  end

  @doc """
  Rebuilds the profile's path from its current gap analysis.

  Finished and skipped steps for skills the goal still needs are carried over, ahead of
  the newly planned steps. Text the agent tailored for a step is kept when the same step
  is planned again. When nothing changed, the current version is returned as is;
  otherwise a new version is stored with a summary of what changed and why.
  """
  @spec rebuild_path(Profile.t(), String.t()) :: {:ok, LearningPath.t()}
  def rebuild_path(%Profile{} = profile, reason \\ "Path rebuilt") do
    graph = Skills.graph()
    analysis = Gaps.for_profile(profile, graph)
    planned = Planner.plan(graph, analysis, profile.focus_skill_ids)
    previous = active_path(profile)

    goal_skills = MapSet.new(analysis.gaps ++ analysis.covered, & &1.skill_id)
    previous_steps = if previous, do: previous.steps, else: []

    carried =
      Enum.filter(
        previous_steps,
        &(&1.status != "todo" and MapSet.member?(goal_skills, &1.skill_id))
      )

    if previous && unchanged?(previous_steps, carried, planned) do
      {:ok, previous}
    else
      insert_version(profile, previous, carried, planned, reason)
    end
  end

  defp unchanged?(previous_steps, carried, planned) do
    {previous_todo, previous_finished} = Enum.split_with(previous_steps, &(&1.status == "todo"))

    keys(previous_todo) == keys(planned) and keys(previous_finished) == keys(carried)
  end

  defp keys(steps), do: Enum.map(steps, &{&1.skill_id, &1.level})

  defp insert_version(profile, previous, carried, planned, reason) do
    previous_steps = if previous, do: previous.steps, else: []
    summary = change_summary(previous, previous_steps, carried, planned, reason)

    tailored =
      for step <- previous_steps, step.status == "todo", step.tailored, into: %{} do
        {{step.skill_id, step.level}, Map.take(step, [:title, :body, :exercise, :tailored])}
      end

    now = DateTime.utc_now(:second)

    {:ok, _path} =
      Repo.transaction(fn ->
        Repo.update_all(
          from(p in LearningPath, where: p.profile_id == ^profile.id and p.active),
          set: [active: false, updated_at: now]
        )

        path =
          Repo.insert!(%LearningPath{
            profile_id: profile.id,
            version: if(previous, do: previous.version + 1, else: 1),
            active: true,
            total_minutes: Enum.sum_by(planned, & &1.estimated_minutes),
            change_summary: summary
          })

        carried_rows =
          Enum.map(carried, fn step ->
            step
            |> Map.take([:skill_id, :level, :title, :body, :exercise, :transfer_note])
            |> Map.merge(Map.take(step, [:estimated_minutes, :status, :completed_at, :tailored]))
          end)

        planned_rows =
          Enum.map(planned, fn step ->
            step
            |> Map.take([:skill_id, :level, :title, :body, :exercise, :transfer_note])
            |> Map.merge(%{
              estimated_minutes: step.estimated_minutes,
              status: "todo",
              completed_at: nil,
              tailored: false
            })
            |> Map.merge(Map.get(tailored, {step.skill_id, step.level}, %{}))
          end)

        rows =
          (carried_rows ++ planned_rows)
          |> Enum.with_index()
          |> Enum.map(fn {row, position} ->
            Map.merge(row, %{
              learning_path_id: path.id,
              position: position,
              inserted_at: now,
              updated_at: now
            })
          end)

        Repo.insert_all(Step, rows)
        path
      end)

    {:ok, active_path(profile)}
  end

  defp change_summary(previous, previous_steps, carried, planned, reason) do
    previous_todo = Enum.filter(previous_steps, &(&1.status == "todo"))
    before_keys = MapSet.new(keys(previous_todo))
    after_keys = MapSet.new(keys(planned))

    %{
      "reason" => reason,
      "first_version" => is_nil(previous),
      "added" =>
        planned |> Enum.reject(&MapSet.member?(before_keys, {&1.skill_id, &1.level})) |> labels(),
      "removed" =>
        previous_todo
        |> Enum.reject(&MapSet.member?(after_keys, {&1.skill_id, &1.level}))
        |> labels(),
      "moved_up" => moved_up(previous_todo, planned),
      "kept_done" => length(carried),
      "minutes_before" => Enum.sum_by(previous_todo, & &1.estimated_minutes),
      "minutes_after" => Enum.sum_by(planned, & &1.estimated_minutes)
    }
  end

  # Skills whose first remaining step now comes earlier than before: what a change of
  # order (a focus) looks like when no step was added or removed.
  defp moved_up(previous_todo, planned) do
    before = first_positions(previous_todo)
    names = Map.new(planned, &{&1.skill_id, &1.skill_name})

    planned
    |> first_positions()
    |> Enum.filter(fn {skill_id, position} ->
      Map.has_key?(before, skill_id) and position < before[skill_id]
    end)
    |> Enum.sort_by(&elem(&1, 1))
    |> Enum.map(&names[elem(&1, 0)])
  end

  defp first_positions(steps) do
    steps
    |> Enum.with_index()
    |> Enum.reverse()
    |> Map.new(fn {step, i} -> {step.skill_id, i} end)
  end

  defp labels(steps) do
    Enum.map(steps, fn
      %{skill_name: name, level: level} -> "#{name} → level #{level}"
      %{skill: %{name: name}, level: level} -> "#{name} → level #{level}"
    end)
  end

  ## Steps

  @spec get_step!(pos_integer()) :: Step.t()
  def get_step!(id), do: Step |> Repo.get!(id) |> Repo.preload([:skill, :learning_path])

  @doc """
  Marks a step done. The developer's level in that skill rises to the step's level, so
  their profile and gap analysis reflect what they've learned.
  """
  @spec complete_step(Step.t()) :: {:ok, Step.t()} | {:error, Ecto.Changeset.t()}
  def complete_step(%Step{} = step), do: set_status(step, "done")

  @doc "Skips a step the developer already knows. Counts as reaching its level."
  @spec skip_step(Step.t()) :: {:ok, Step.t()} | {:error, Ecto.Changeset.t()}
  def skip_step(%Step{} = step), do: set_status(step, "skipped")

  @doc "Puts a step back on the to-do list. Levels already reached are kept."
  @spec reopen_step(Step.t()) :: {:ok, Step.t()} | {:error, Ecto.Changeset.t()}
  def reopen_step(%Step{} = step), do: set_status(step, "todo")

  defp set_status(step, status) do
    step = Repo.preload(step, :learning_path)

    with {:ok, updated} <- step |> Step.status_changeset(status) |> Repo.update() do
      if status != "todo" do
        {:ok, _profile} =
          step.learning_path.profile_id
          |> Profiles.get_profile!()
          |> Profiles.raise_skill_level(step.skill_id, step.level)
      end

      {:ok, updated}
    end
  end

  @doc """
  Applies agent-written text to steps of a path. `entries` map step IDs to
  `%{title, body, exercise}`; steps that aren't in the path, or text that fails
  validation, are ignored. Returns the number of steps updated.
  """
  @spec apply_tailoring(LearningPath.t(), %{pos_integer() => map()}) :: non_neg_integer()
  def apply_tailoring(%LearningPath{steps: steps}, entries) do
    Enum.count(steps, fn step ->
      with %{} = attrs <- Map.get(entries, step.id),
           {:ok, _} <- step |> Step.tailor_changeset(attrs) |> Repo.update() do
        true
      else
        _ -> false
      end
    end)
  end
end
