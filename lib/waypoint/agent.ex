defmodule Waypoint.Agent do
  @moduledoc """
  Runs LLM calls for the agent features, safely.

  Every call runs in a task under `Waypoint.TaskSupervisor` with a hard deadline, so a
  hung connection, a crash or a slow model can never take the caller down or block it
  past the deadline. The response is validated before anyone sees it, and every call is
  recorded as a `Waypoint.Agent.Run` and broadcast for the activity panel.
  """

  import Ecto.Query, warn: false
  require Logger

  alias Waypoint.Agent.Run
  alias Waypoint.LLM
  alias Waypoint.LLM.{Error, Faults}
  alias Waypoint.Repo

  @type validator :: (map() -> {:ok, term()} | {:error, String.t()})

  @doc """
  Calls the LLM with `request` and validates the data it returns with `validate`.
  Returns the validated value, or the `Waypoint.LLM.Error` explaining why there is none.
  """
  @spec call(String.t(), pos_integer() | nil, LLM.request(), validator()) ::
          {:ok, term()} | {:error, Error.t()}
  def call(purpose, profile_id, request, validate) do
    started = System.monotonic_time(:millisecond)
    deadline = deadline()

    task =
      Task.Supervisor.async_nolink(Waypoint.TaskSupervisor, fn -> LLM.structured(request) end)

    {result, response} =
      case Task.yield(task, deadline) || Task.shutdown(task, :brutal_kill) do
        {:ok, {:ok, response}} -> {validate_data(response.data, validate), response}
        {:ok, {:error, %Error{} = error}} -> {{:error, error}, nil}
        {:exit, reason} -> {{:error, Error.new(:crashed, Exception.format_exit(reason))}, nil}
        nil -> {{:error, Error.new(:timeout, "no answer within #{deadline} ms")}, nil}
      end

    record(purpose, profile_id, result, response, System.monotonic_time(:millisecond) - started)
    result
  end

  defp validate_data(data, validate) do
    case validate.(data) do
      {:ok, value} -> {:ok, value}
      {:error, reason} -> {:error, Error.new(:invalid_output, reason)}
    end
  end

  defp deadline do
    config = Application.fetch_env!(:waypoint, __MODULE__)

    if Faults.current() == :none,
      do: Keyword.fetch!(config, :deadline_ms),
      else: Keyword.fetch!(config, :simulated_outage_deadline_ms)
  end

  defp record(purpose, profile_id, result, response, latency_ms) do
    {status, error} =
      case result do
        {:ok, _} ->
          {"ok", nil}

        {:error, %Error{kind: kind, message: message}} ->
          Logger.warning("agent #{purpose} fell back: #{kind}: #{message}")
          {"fallback", String.slice("#{kind}: #{message}", 0, 250)}
      end

    run =
      Repo.insert!(%Run{
        profile_id: profile_id,
        purpose: purpose,
        status: status,
        error: error,
        latency_ms: latency_ms,
        model: response && response.model,
        input_tokens: response && response.input_tokens,
        output_tokens: response && response.output_tokens
      })

    if profile_id do
      Phoenix.PubSub.broadcast(Waypoint.PubSub, topic(profile_id), {:agent_run, run})
    end

    run
  end

  @doc "PubSub topic carrying `{:agent_run, run}` messages for a profile."
  @spec topic(pos_integer()) :: String.t()
  def topic(profile_id), do: "agent_runs:#{profile_id}"

  @spec recent_runs(pos_integer(), pos_integer()) :: [Run.t()]
  def recent_runs(profile_id, limit \\ 8) do
    Repo.all(
      from r in Run,
        where: r.profile_id == ^profile_id,
        order_by: [desc: r.inserted_at, desc: r.id],
        limit: ^limit
    )
  end
end
