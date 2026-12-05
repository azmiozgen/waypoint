defmodule WaypointWeb.API.ProfileJSON do
  alias Waypoint.Agent.Outcome
  alias Waypoint.LLM.Error

  def index(%{profiles: profiles}), do: %{data: Enum.map(profiles, &profile/1)}

  def show(%{profile: profile}), do: %{data: profile(profile)}

  def gaps(%{analysis: analysis}) do
    %{
      data: %{
        total_minutes: analysis.total_minutes,
        gaps: Enum.map(analysis.gaps, &gap/1),
        covered: Enum.map(analysis.covered, &gap/1)
      }
    }
  end

  def path(%{path: path, progress: progress}), do: %{data: path(path, progress)}

  def interpretation(%{outcome: %Outcome{} = outcome, path: path, progress: progress}) do
    %{
      data: %{
        source: outcome.source,
        error:
          outcome.error && %{kind: outcome.error.kind, message: Error.describe(outcome.error)},
        summary: outcome.result.summary,
        requirements: outcome.result.requirements,
        path: path(path, progress)
      }
    }
  end

  defp profile(profile) do
    %{
      id: profile.id,
      name: profile.name,
      title: profile.title,
      years_experience: profile.years_experience,
      weekly_minutes: profile.weekly_minutes,
      goal: %{kind: profile.goal_kind, text: profile.goal_text, template: profile.goal_template},
      skills:
        Enum.map(profile.skills, fn skill ->
          %{skill_id: skill.skill_id, name: skill.skill.name, level: skill.level}
        end),
      requirements:
        Enum.map(profile.requirements, fn requirement ->
          %{
            id: requirement.id,
            skill_id: requirement.skill_id,
            name: requirement.skill.name,
            target_level: requirement.target_level,
            source: requirement.source,
            rationale: requirement.rationale,
            removed: requirement.removed
          }
        end)
    }
  end

  defp gap(item) do
    %{
      skill_id: item.skill_id,
      name: item.skill_name,
      current_level: item.current_level,
      target_level: item.target_level,
      source: item.source,
      rationale: item.rationale,
      required_by: item.required_by,
      minutes: item.minutes,
      transfer: item.transfer
    }
  end

  defp path(path, progress) do
    %{
      id: path.id,
      version: path.version,
      change_summary: path.change_summary,
      progress: %{
        done: progress.done,
        total: progress.total,
        percent: progress.percent,
        remaining_minutes: progress.remaining_minutes,
        eta: progress.eta,
        next_step_id: progress.next_step && progress.next_step.id
      },
      steps: Enum.map(path.steps, &WaypointWeb.API.StepJSON.data/1)
    }
  end
end
