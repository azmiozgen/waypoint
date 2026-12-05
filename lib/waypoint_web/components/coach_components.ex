defmodule WaypointWeb.CoachComponents do
  @moduledoc """
  The coach panel on the plan page: the conversation, the changes the coach proposes,
  and suggested things to say. Events are handled by `WaypointWeb.PlanLive.Show`.
  """
  use Phoenix.Component

  import WaypointWeb.CoreComponents, only: [icon: 1, input: 1]

  alias Waypoint.Agent.Coach.Change
  alias Waypoint.LLM.Error

  attr :messages, :any, required: true, doc: "stream of %{role, text, error}"
  attr :proposals, :list, required: true, doc: "the latest reply's changes"
  attr :suggestions, :list, required: true
  attr :thinking, :boolean, required: true
  attr :form, :any, required: true
  attr :input_key, :integer, default: 0, doc: "changes after each message to clear the input"

  def coach_panel(assigns) do
    ~H"""
    <section id="coach-panel" class="rounded-xl border border-base-300 bg-base-100 p-5">
      <div class="flex items-baseline justify-between gap-2">
        <h2 class="font-semibold">Coach</h2>
        <span class="text-xs text-base-content/60">argue with your path</span>
      </div>

      <ol
        id="coach-messages"
        phx-update="stream"
        phx-hook=".FollowLatest"
        class="mt-3 max-h-96 space-y-2 overflow-y-auto"
      >
        <li id="coach-messages-empty" class="hidden text-sm text-base-content/60 only:block">
          Disagree with the order? Already know something? Tell the coach; nothing changes
          until you apply a suggestion.
        </li>
        <li :for={{id, message} <- @messages} id={id} class="flex">
          <.coach_message message={message} />
        </li>
      </ol>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".FollowLatest">
        // Keeps the newest message in view as the conversation outgrows the panel.
        export default {
          mounted() { this.el.scrollTop = this.el.scrollHeight },
          updated() { this.el.scrollTo({top: this.el.scrollHeight, behavior: "smooth"}) }
        }
      </script>

      <p
        :if={@thinking}
        id="coach-thinking"
        class="mt-2 flex items-center gap-2 text-sm text-base-content/60"
      >
        <span class="loading loading-dots loading-xs"></span> The coach is thinking...
      </p>

      <ul :if={@proposals != []} id="coach-proposals" class="mt-3 space-y-1">
        <li :for={proposal <- @proposals} id={"coach-proposal-#{proposal.index}"}>
          <%= if proposal.applied do %>
            <p class="flex items-center gap-2 px-1 py-1 text-sm text-success">
              <.icon name="hero-check-circle-micro" class="size-4" />
              {Change.describe(proposal.change)}: applied
            </p>
          <% else %>
            <button
              type="button"
              phx-click="coach_apply"
              phx-value-index={proposal.index}
              class="btn btn-sm btn-outline btn-primary w-full justify-start text-left"
            >
              <.icon name="hero-arrow-right-circle-micro" class="size-4" />
              {Change.describe(proposal.change)}
            </button>
          <% end %>
        </li>
      </ul>

      <div
        :if={@suggestions != [] and not @thinking}
        id="coach-suggestions"
        class="mt-3 flex flex-wrap gap-1"
      >
        <button
          :for={suggestion <- @suggestions}
          type="button"
          phx-click="coach_ask"
          phx-value-message={suggestion}
          class="badge badge-outline cursor-pointer transition hover:badge-primary"
        >
          {suggestion}
        </button>
      </div>

      <.form for={@form} id="coach-form" phx-submit="coach_ask" class="mt-3 flex items-start gap-2">
        <div class="flex-1">
          <.input
            field={@form[:message]}
            id={"coach-input-#{@input_key}"}
            placeholder="e.g. I'd rather start with Phoenix"
            autocomplete="off"
            maxlength="500"
          />
        </div>
        <button type="submit" class="btn btn-primary btn-sm mt-1" disabled={@thinking}>
          <.icon name="hero-paper-airplane-micro" class="size-4" />
          <span class="sr-only">Send</span>
        </button>
      </.form>
    </section>
    """
  end

  attr :message, :map, required: true

  defp coach_message(%{message: %{role: :user}} = assigns) do
    ~H"""
    <p class="ml-auto max-w-[85%] rounded-2xl rounded-br-sm bg-primary/10 px-3 py-2 text-sm">
      {@message.text}
    </p>
    """
  end

  defp coach_message(assigns) do
    ~H"""
    <div class="max-w-[90%] space-y-1">
      <p class="flex gap-2 rounded-2xl rounded-bl-sm bg-base-200 px-3 py-2 text-sm">
        <.icon
          name={if @message.error, do: "hero-cpu-chip", else: "hero-sparkles"}
          class={[
            "mt-0.5 size-4 shrink-0",
            if(@message.error, do: "text-warning", else: "text-secondary")
          ]}
        />
        <span>{@message.text}</span>
      </p>
      <p :if={@message.error} class="px-1 text-xs text-warning">
        AI unavailable ({Error.describe(@message.error)}), so this was read offline.
      </p>
    </div>
    """
  end
end
