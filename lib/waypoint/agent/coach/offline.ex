defmodule Waypoint.Agent.Coach.Offline do
  @moduledoc """
  The coach's fallback when the LLM is unavailable: reads one intent from keywords and
  applies it to the skills the message names.

  It understands the common requests ("start with Elixir", "I already know Docker
  basics", "skip JavaScript", "add Kubernetes") and says plainly when it doesn't. It
  never argues back; that is what the model is for.
  """

  alias Waypoint.Agent.Coach.Change
  alias Waypoint.Skills.Graph

  # Checked in this order: "I already know Docker, skip it" is about knowing.
  @intents [
    {:know,
     ~r/\b(already know|i know|i've used|i have used|familiar with|done with|experience (with|in))\b/},
    {:drop, ~r/\b(skip|drop|remove|don'?t need|do not need|no need for|not interested)\b/},
    {:unfocus, ~r/\b(stop (focusing|prioriti[sz]ing)|unfocus|no longer first)\b/},
    {:focus, ~r/\b(first|start with|begin with|focus|prioriti[sz]e|sooner|earlier|before)\b/},
    {:add, ~r/\b(add|also (want|learn)|want to learn|include)\b/}
  ]

  @examples ~s("Start with Elixir", "I already know Docker basics" or "Skip JavaScript")

  @spec propose(String.t(), Graph.t()) :: %{reply: String.t(), changes: [Change.t()]}
  def propose(message, graph) do
    text = String.downcase(message)
    mentioned = Graph.mentioned(graph, message)

    intent =
      Enum.find_value(@intents, fn {intent, pattern} -> Regex.match?(pattern, text) && intent end)

    changes = changes(intent, mentioned, text, graph)

    reply =
      case changes do
        [] ->
          "I couldn't turn that into a change offline. Try #{@examples}."

        changes ->
          "Matched offline: " <> Enum.map_join(changes, "; ", &Change.describe/1) <> "."
      end

    %{reply: reply, changes: changes}
  end

  defp changes(nil, _mentioned, _text, _graph), do: []
  defp changes(_intent, [], _text, _graph), do: []

  # "Elixir before HTML": only the first skill named moves.
  defp changes(:focus, [first | _] = mentioned, text, graph) do
    ids = if text =~ ~r/\bbefore\b/, do: [first], else: Enum.take(mentioned, 3)
    build("focus", ids, 0, graph)
  end

  defp changes(:know, mentioned, text, graph),
    do: build("set_skill_level", Enum.take(mentioned, 3), known_level(text), graph)

  defp changes(:drop, mentioned, _text, graph),
    do: build("remove_from_goal", Enum.take(mentioned, 3), 0, graph)

  defp changes(:unfocus, mentioned, _text, graph),
    do: build("unfocus", Enum.take(mentioned, 3), 0, graph)

  defp changes(:add, mentioned, _text, graph),
    do: build("add_to_goal", Enum.take(mentioned, 3), 3, graph)

  defp known_level(text) do
    cond do
      text =~ ~r/\b(basics?|beginner|a bit|a little|some)\b/ -> 2
      text =~ ~r/\b(well|expert|deeply|years|production)\b/ -> 4
      true -> 3
    end
  end

  defp build(action, ids, level, graph) do
    for id <- ids, {:ok, change} <- [Change.new(action, id, Graph.name(graph, id), level)] do
      change
    end
  end
end
