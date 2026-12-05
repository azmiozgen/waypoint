defmodule Waypoint.Paths.StepText do
  @moduledoc """
  Generic, level-based text for a step. This is what every step says until (or unless)
  the agent tailors it, so it has to be useful on its own.
  """

  @spec default(String.t(), 1..5) :: %{title: String.t(), body: String.t(), exercise: String.t()}
  def default(skill, 1) do
    %{
      title: "#{skill}: orientation",
      body:
        "Find out what #{skill} is for and where it sits in a typical stack. Skim the " <>
          "official overview and note the two or three problems it solves.",
      exercise: "Explain in three sentences when you would reach for #{skill}, and when not."
    }
  end

  def default(skill, 2) do
    %{
      title: "#{skill}: fundamentals",
      body:
        "Work through the official getting-started material and the core concepts, " <>
          "typing every example yourself.",
      exercise:
        "Build the smallest thing that works with #{skill}, starting from an empty " <>
          "folder and without copying a finished example."
    }
  end

  def default(skill, 3) do
    %{
      title: "#{skill}: build something real",
      body:
        "Use #{skill} in a small end-to-end project with realistic data, error cases " <>
          "and the tooling people use with it day to day.",
      exercise:
        "Ship a small project that uses #{skill} for a real task, and write down what " <>
          "surprised you."
    }
  end

  def default(skill, 4) do
    %{
      title: "#{skill}: production depth",
      body:
        "Testing, debugging, performance and failure modes. Read code written by " <>
          "experienced #{skill} developers and compare it with yours.",
      exercise:
        "Add tests and failure handling to your project, then measure and improve one " <>
          "performance characteristic."
    }
  end

  def default(skill, 5) do
    %{
      title: "#{skill}: mastery",
      body: "Internals, trade-offs between approaches, and teaching #{skill} to others.",
      exercise:
        "Write a short guide or review someone else's #{skill} code, explaining the " <>
          "trade-offs you see."
    }
  end

  @spec transfer_note(Waypoint.Skills.Graph.transfer() | nil) :: String.t() | nil
  def transfer_note(nil), do: nil

  def transfer_note(%{reason: reason}) do
    "Quicker for you: #{reason}. Skim what you know and focus on the differences."
  end
end
