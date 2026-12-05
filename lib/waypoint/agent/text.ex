defmodule Waypoint.Agent.Text do
  @moduledoc """
  Cleans up free text from the LLM before it is stored or shown.
  """

  @doc """
  Trims `text` and keeps it within `max` characters. Overlong text is cut at the last
  sentence end that fits, or failing that at the last word, followed by an ellipsis, so
  a long answer never shows up cut mid-word.

      iex> Waypoint.Agent.Text.clip("  Short enough.  ", 40)
      "Short enough."

      iex> Waypoint.Agent.Text.clip("First sentence. Second one is much longer than that.", 30)
      "First sentence."

      iex> Waypoint.Agent.Text.clip("One very long sentence without a stop", 20)
      "One very long…"
  """
  @spec clip(String.t(), pos_integer()) :: String.t()
  def clip(text, max) when is_binary(text) and is_integer(max) and max > 1 do
    text = String.trim(text)

    if String.length(text) <= max do
      text
    else
      head = String.slice(text, 0, max)

      case Regex.run(~r/\A.*[.!?](?=\s)/s, head <> " ") do
        [sentences] when sentences != "" -> sentences
        _ -> cut_at_word(String.slice(text, 0, max - 1)) <> "…"
      end
    end
  end

  defp cut_at_word(head) do
    case Regex.run(~r/\A(.*\S)\s+\S*\z/s, head) do
      [_, words] -> String.trim_trailing(words, ",;:")
      nil -> head
    end
  end
end
