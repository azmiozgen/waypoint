defmodule WaypointWeb.PlanComponents do
  @moduledoc """
  Function components for profiles, gaps, paths and agent activity.
  """
  use Phoenix.Component
  use Gettext, backend: WaypointWeb.Gettext

  import WaypointWeb.CoreComponents, only: [icon: 1]

  alias Waypoint.LLM.Error
  alias Waypoint.Skills.Catalog

  @doc "Formats an estimate in minutes as \"45 min\", \"2 h 30 min\" or \"187 h\"."
  @spec duration(non_neg_integer()) :: String.t()
  def duration(minutes) when minutes < 60, do: "#{minutes} min"
  def duration(minutes) when minutes >= 600, do: "#{round(minutes / 60)} h"

  def duration(minutes) do
    case {div(minutes, 60), rem(minutes, 60)} do
      {hours, 0} -> "#{hours} h"
      {hours, rest} -> "#{hours} h #{rest} min"
    end
  end

  @spec date(Date.t() | nil) :: String.t()
  def date(nil), do: "-"
  def date(%Date{} = date), do: Calendar.strftime(date, "%-d %b %Y")

  @doc "Five dots: filled up to `level`, outlined up to `target`."
  attr :level, :integer, required: true
  attr :target, :integer, default: nil

  def level_dots(assigns) do
    ~H"""
    <span
      class="inline-flex items-center gap-0.5"
      title={level_title(@level, @target)}
      aria-label={level_title(@level, @target)}
    >
      <span
        :for={n <- 1..5}
        class={[
          "size-2 rounded-full",
          cond do
            n <= @level -> "bg-primary"
            @target && n <= @target -> "ring-1 ring-primary bg-transparent"
            true -> "bg-base-300"
          end
        ]}
      />
    </span>
    """
  end

  defp level_title(0, target), do: "not started, target #{Catalog.level_label(target)}"
  defp level_title(level, nil), do: Catalog.level_label(level)

  defp level_title(level, target),
    do: "#{Catalog.level_label(level)}, target #{Catalog.level_label(target)}"

  @doc "Where a gap item comes from."
  attr :source, :string, required: true

  def source_badge(assigns) do
    ~H"""
    <span class={["badge badge-sm whitespace-nowrap", source_class(@source)]}>
      <.icon :if={@source == "agent"} name="hero-sparkles-micro" class="size-3" />
      {source_label(@source)}
    </span>
    """
  end

  defp source_label("agent"), do: "AI"
  defp source_label("template"), do: "goal"
  defp source_label("user"), do: "you"
  defp source_label("prerequisite"), do: "prerequisite"

  defp source_class("agent"), do: "badge-secondary"
  defp source_class("template"), do: "badge-neutral"
  defp source_class("user"), do: "badge-primary"
  defp source_class("prerequisite"), do: "badge-ghost"

  @doc "Says whether the agent or its offline fallback produced something, and why."
  attr :id, :string, required: true
  attr :outcome, :any, required: true
  attr :agent_text, :string, required: true
  attr :fallback_text, :string, required: true
  attr :retry, :string, default: nil

  def outcome_note(%{outcome: nil} = assigns), do: ~H""

  def outcome_note(assigns) do
    ~H"""
    <div
      id={@id}
      class={[
        "flex items-start gap-2 rounded-lg px-3 py-2 text-sm",
        if(@outcome.source == :agent,
          do: "bg-secondary/10 text-base-content",
          else: "bg-warning/15 text-base-content"
        )
      ]}
    >
      <%= if @outcome.source == :agent do %>
        <.icon name="hero-sparkles" class="mt-0.5 size-4 shrink-0 text-secondary" />
        <span>{@agent_text}</span>
      <% else %>
        <.icon name="hero-exclamation-triangle" class="mt-0.5 size-4 shrink-0 text-warning" />
        <span class="flex-1">
          <span class="font-medium">AI unavailable ({Error.describe(@outcome.error)}).</span>
          {@fallback_text}
        </span>
        <button
          :if={@retry}
          id={"#{@id}-retry"}
          type="button"
          phx-click={@retry}
          class="btn btn-xs btn-ghost"
        >
          <.icon name="hero-arrow-path-micro" class="size-3" /> Retry
        </button>
      <% end %>
    </div>
    """
  end

  @doc "Late, on track or ahead of the developer's target date, with ways to act on it."
  attr :pace, Waypoint.Paths.Pace, required: true

  def pace_note(%{pace: %{status: :no_target}} = assigns), do: ~H""

  def pace_note(assigns) do
    ~H"""
    <div id="pace" class="mt-3 flex flex-wrap items-center gap-x-3 gap-y-2 text-sm">
      <%= case @pace.status do %>
        <% :late -> %>
          <span class="flex items-center gap-1 text-warning">
            <.icon name="hero-clock-micro" class="size-4" />
            {weeks(@pace.days_off)} past your target of {date(@pace.target)}
          </span>
          <button
            :if={@pace.weekly_minutes_needed}
            id="keep-date"
            type="button"
            phx-click="keep_date"
            class="btn btn-xs btn-warning"
          >
            Keep the date: {duration(@pace.weekly_minutes_needed)} a week
          </button>
          <button id="move-date" type="button" phx-click="move_date" class="btn btn-xs btn-ghost">
            Move the date to {date(@pace.eta)}
          </button>
        <% :ahead -> %>
          <span class="flex items-center gap-1 text-success">
            <.icon name="hero-bolt-micro" class="size-4" />
            {weeks(-@pace.days_off)} ahead of your target of {date(@pace.target)}
          </span>
        <% :on_track -> %>
          <span class="flex items-center gap-1 text-success">
            <.icon name="hero-check-micro" class="size-4" /> On track for {date(@pace.target)}
          </span>
      <% end %>
    </div>
    """
  end

  defp weeks(days) when days < 14, do: "#{days} days"
  defp weeks(days), do: "#{round(days / 7)} weeks"

  @doc "What changed in the latest rebuild of the path."
  attr :summary, :map, required: true
  attr :weekly_minutes, :integer, required: true

  def change_summary(assigns) do
    ~H"""
    <div
      id="change-summary"
      class="rounded-xl border border-info/40 bg-info/10 p-4 text-sm transition-all"
    >
      <div class="flex items-start justify-between gap-4">
        <div class="space-y-1">
          <p class="font-semibold">
            <.icon name="hero-arrow-path" class="size-4 text-info" />
            Path updated: {@summary[
              "reason"
            ]}
          </p>
          <p class="text-base-content/70">
            {length(@summary["added"])} steps added, {length(@summary["removed"])} removed, {@summary[
              "kept_done"
            ]} finished steps kept. Remaining time {duration(@summary["minutes_before"])} →
            <span class="font-semibold">{duration(@summary["minutes_after"])}</span>
            ({delta_weeks(@summary, @weekly_minutes)}).
          </p>
          <p :if={@summary["added"] != []} class="text-base-content/70">
            <span class="font-medium text-success">Added:</span> {preview(@summary["added"])}
          </p>
          <p :if={@summary["removed"] != []} class="text-base-content/70">
            <span class="font-medium text-error">Removed:</span> {preview(@summary["removed"])}
          </p>
          <p
            :if={
              @summary["added"] == [] and @summary["removed"] == [] and
                (@summary["moved_up"] || []) != []
            }
            id="moved-up"
            class="text-base-content/70"
          >
            <span class="font-medium text-info">Same steps, new order. Moved up:</span>
            {preview(@summary["moved_up"])}
          </p>
        </div>
        <button
          id="dismiss-changes"
          type="button"
          phx-click="dismiss_changes"
          class="btn btn-ghost btn-xs"
          aria-label="Dismiss"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>
    </div>
    """
  end

  defp preview(labels) when length(labels) > 5,
    do: Enum.join(Enum.take(labels, 5), ", ") <> " and #{length(labels) - 5} more"

  defp preview(labels), do: Enum.join(labels, ", ")

  defp delta_weeks(summary, weekly_minutes) do
    weeks = (summary["minutes_after"] - summary["minutes_before"]) / weekly_minutes

    cond do
      abs(weeks) < 0.1 -> "same finish date"
      weeks > 0 -> "about #{Float.round(weeks, 1)} weeks later"
      true -> "about #{Float.round(-weeks, 1)} weeks sooner"
    end
  end

  @doc "One row of the agent activity log."
  attr :id, :string, required: true
  attr :run, :any, required: true

  def agent_run(assigns) do
    ~H"""
    <li id={@id} class="flex items-start gap-2 py-2 text-sm">
      <.icon
        name={if @run.status == "ok", do: "hero-check-circle", else: "hero-exclamation-triangle"}
        class={[
          "mt-0.5 size-4 shrink-0",
          if(@run.status == "ok", do: "text-success", else: "text-warning")
        ]}
      />
      <div class="min-w-0 flex-1">
        <p>
          <span class="font-medium">{purpose(@run.purpose)}</span>
          <span class="text-base-content/60">
            · {@run.latency_ms} ms{if @run.output_tokens, do: " · #{@run.output_tokens} tokens out"}
          </span>
        </p>
        <p :if={@run.error} class="truncate text-xs text-warning" title={@run.error}>
          fell back: {@run.error}
        </p>
      </div>
      <time class="shrink-0 text-xs text-base-content/50">
        {Calendar.strftime(@run.inserted_at, "%H:%M:%S")}
      </time>
    </li>
    """
  end

  defp purpose("interpret_goal"), do: "Interpret goal"
  defp purpose("tailor_steps"), do: "Tailor steps"
  defp purpose("coach"), do: "Coach"
  defp purpose(other), do: other
end
