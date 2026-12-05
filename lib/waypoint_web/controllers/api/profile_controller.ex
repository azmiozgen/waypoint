defmodule WaypointWeb.API.ProfileController do
  @moduledoc """
  JSON API for skill profiles, their gap analysis, learning path and the goal agent.
  """
  use WaypointWeb, :controller

  alias Waypoint.{Gaps, Paths, Profiles}
  alias Waypoint.Agent.GoalInterpreter

  action_fallback WaypointWeb.API.FallbackController

  def index(conn, _params) do
    render(conn, :index, profiles: Profiles.list_profiles())
  end

  def create(conn, %{"profile" => params}) do
    with {:ok, profile} <- Profiles.create_profile(params),
         {:ok, profile} <- put_skills(profile, Map.get(params, "skills", [])) do
      {:ok, _path} = Paths.rebuild_path(profile, "Profile created")

      conn
      |> put_status(:created)
      |> put_resp_header("location", ~p"/api/profiles/#{profile}")
      |> render(:show, profile: profile)
    end
  end

  def show(conn, %{"id" => id}) do
    with {:ok, profile} <- fetch(id), do: render(conn, :show, profile: profile)
  end

  @doc "Sets a skill level: `{\"name\": \"Elixir\", \"level\": 2}`."
  def put_skill(conn, %{"id" => id, "name" => name, "level" => level}) do
    with {:ok, profile} <- fetch(id),
         {:ok, level} <- parse_level(level),
         {:ok, profile} <- Profiles.put_skill(profile, name, level) do
      {:ok, _path} = Paths.rebuild_path(profile, "#{name} set to level #{level}")
      render(conn, :show, profile: profile)
    end
  end

  @doc "Adds a requirement to the goal: `{\"name\": \"Kubernetes\", \"level\": 3}`."
  def add_requirement(conn, %{"id" => id, "name" => name, "level" => level}) do
    with {:ok, profile} <- fetch(id),
         {:ok, level} <- parse_level(level),
         {:ok, profile} <- Profiles.add_requirement(profile, name, level) do
      {:ok, _path} = Paths.rebuild_path(profile, "Added #{name} to the goal")
      render(conn, :show, profile: profile)
    end
  end

  def gaps(conn, %{"id" => id}) do
    with {:ok, profile} <- fetch(id) do
      render(conn, :gaps, analysis: Gaps.for_profile(profile))
    end
  end

  def path(conn, %{"id" => id}) do
    with {:ok, profile} <- fetch(id) do
      {:ok, path} = Paths.rebuild_path(profile)
      render(conn, :path, path: path, progress: Paths.progress(path, profile))
    end
  end

  @doc """
  Interprets the profile's goal text with the agent (or offline if the LLM fails),
  stores the requirements and rebuilds the path. The response says which one ran, and
  whether an earlier AI interpretation was kept because this one fell back.
  """
  def interpret(conn, %{"id" => id}) do
    with {:ok, profile} <- fetch(id) do
      outcome = GoalInterpreter.interpret(profile)

      {outcome, profile} =
        case GoalInterpreter.save(profile, outcome) do
          {:ok, profile} -> {outcome, profile}
          {:kept, profile} -> {GoalInterpreter.kept(outcome), profile}
        end

      {:ok, path} = Paths.rebuild_path(profile, "Goal interpreted")

      render(conn, :interpretation,
        outcome: outcome,
        path: path,
        progress: Paths.progress(path, profile)
      )
    end
  end

  defp fetch(id) do
    with {id, ""} <- Integer.parse(id),
         %{} = profile <- Profiles.get_profile(id) do
      {:ok, profile}
    else
      _ -> {:error, :not_found}
    end
  end

  defp parse_level(level) when level in 1..5, do: {:ok, level}

  defp parse_level(level) when is_binary(level) do
    case Integer.parse(level) do
      {level, ""} -> parse_level(level)
      _ -> {:error, :bad_request}
    end
  end

  defp parse_level(_level), do: {:error, :bad_request}

  defp put_skills(profile, skills) when is_list(skills) do
    Enum.reduce_while(skills, {:ok, profile}, fn
      %{"name" => name, "level" => level}, {:ok, profile} ->
        with {:ok, level} <- parse_level(level),
             {:ok, profile} <- Profiles.put_skill(profile, name, level) do
          {:cont, {:ok, profile}}
        else
          error -> {:halt, error}
        end

      _other, _acc ->
        {:halt, {:error, :bad_request}}
    end)
  end

  defp put_skills(_profile, _skills), do: {:error, :bad_request}
end
