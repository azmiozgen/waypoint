defmodule WaypointWeb.API.SkillJSON do
  def index(%{skills: skills}), do: %{data: Enum.map(skills, &data/1)}

  def data(skill) do
    %{id: skill.id, name: skill.name, parent_id: skill.parent_id, custom: skill.custom}
  end
end
