defmodule Waypoint.Agent.GoalMatcher do
  @moduledoc """
  Offline goal interpretation: the fallback when the LLM is unavailable.

  Picks the goal template whose keywords best match the goal text, and adds any skill
  from the graph the text names outright. Cruder than the model, but it always gives
  the developer a starting gap they can edit.
  """

  alias Waypoint.Skills.{Catalog, Graph}

  @spec match(String.t() | nil, Graph.t()) :: %{summary: String.t(), requirements: [map()]}
  def match(text, graph) do
    text = String.downcase(text || "")
    template = best_template(text)

    from_template =
      if template do
        for {name, level} <- template.requirements do
          %{name: name, level: level, why: "Part of the \"#{template.title}\" goal template"}
        end
      else
        []
      end

    mentioned =
      for name <- mentioned_skills(text, graph) do
        %{name: name, level: 3, why: "Named in your goal"}
      end

    requirements = Enum.uniq_by(mentioned ++ from_template, &String.downcase(&1.name))

    summary =
      cond do
        template -> "Matched your goal to the \"#{template.title}\" template by keywords."
        mentioned != [] -> "No template matched; using the skills your goal names."
        true -> "Couldn't match your goal offline. Pick a template or add skills by hand."
      end

    %{summary: summary, requirements: requirements}
  end

  defp best_template(text) do
    Catalog.goals()
    |> Enum.map(fn goal -> {goal, score(goal, text)} end)
    |> Enum.filter(fn {_goal, score} -> score > 0 end)
    |> Enum.max_by(fn {_goal, score} -> score end, fn -> {nil, 0} end)
    |> elem(0)
  end

  # A template needs at least one of its keywords. Its skills named outright then count
  # double, so "Elixir and PostgreSQL" beats a template that only shares "backend", and
  # naming one skill ("go deeper into SQL") doesn't drag in a whole role.
  defp score(goal, text) do
    case Enum.count(goal.keywords, &mentions?(text, &1)) do
      0 ->
        0

      keyword_hits ->
        skill_hits =
          Enum.count(goal.requirements, fn {name, _level} ->
            mentions?(text, String.downcase(name))
          end)

        keyword_hits + 2 * skill_hits
    end
  end

  defp mentioned_skills(text, graph) do
    # Short aliases like "go" or "ts" are ordinary words in prose; only match longer ones.
    aliases = for {term, name} <- Catalog.aliases(), String.length(term) >= 3, do: {term, name}

    names =
      for {_id, skill} <- graph.skills,
          not skill.custom,
          do: {String.downcase(skill.name), skill.name}

    (names ++ aliases)
    |> Enum.filter(fn {term, _name} -> mentions?(text, term) end)
    |> Enum.map(&elem(&1, 1))
    |> Enum.uniq()
  end

  defp mentions?(text, term) do
    Regex.match?(~r/(?<![\w.#+])#{Regex.escape(term)}(?![\w#+])/u, text)
  end
end
