defmodule WaypointWeb.API.StepJSON do
  def show(%{step: step}), do: %{data: data(step)}

  def data(step) do
    %{
      id: step.id,
      position: step.position,
      skill_id: step.skill_id,
      skill: step.skill.name,
      level: step.level,
      title: step.title,
      body: step.body,
      exercise: step.exercise,
      transfer_note: step.transfer_note,
      estimated_minutes: step.estimated_minutes,
      status: step.status,
      completed_at: step.completed_at,
      tailored: step.tailored
    }
  end
end
