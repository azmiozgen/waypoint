defmodule WaypointWeb.PlanLive.Show do
  @moduledoc """
  The plan page: skill profile, gap analysis, learning path, progress and the agent.

  The deterministic gap and path render immediately. Agent work (interpreting the goal,
  tailoring the next steps, answering the coach) runs with `start_async/3`, so the page
  never waits on the LLM, and its result, or the reason it fell back, appears when it
  arrives.
  """
  use WaypointWeb, :live_view

  import WaypointWeb.CoachComponents

  alias Waypoint.{Agent, Gaps, LLM, Paths, Profiles, Skills}
  alias Waypoint.Agent.{Coach, GoalInterpreter, Outcome, StepTailor}
  alias Waypoint.Agent.Coach.Change
  alias Waypoint.LLM.{Error, Faults}
  alias Waypoint.Skills.{Catalog, Graph}

  @tailor_batch 4

  @impl true
  def mount(%{"id" => id} = params, _session, socket) do
    case Profiles.get_profile(id) do
      nil ->
        {:ok, socket |> put_flash(:error, "Profile not found") |> push_navigate(to: ~p"/")}

      profile ->
        if connected?(socket) do
          Phoenix.PubSub.subscribe(Waypoint.PubSub, Agent.topic(profile.id))
        end

        socket =
          socket
          |> assign(:page_title, profile.name)
          |> assign(:skill_names, Enum.map(Skills.list_skills(), & &1.name))
          |> assign(
            :level_options,
            Enum.map(Catalog.levels(), fn {n, label} -> {"#{n} · #{label}", n} end)
          )
          |> assign(:template_options, Enum.map(Catalog.goals(), &{&1.title, &1.slug}))
          |> assign(:fault_options, Enum.map(Faults.modes(), &{fault_label(&1), &1}))
          |> assign(goal_outcome: nil, tailor_outcome: nil, path: nil)
          |> assign(interpreting: false, tailoring: false)
          |> assign(:skill_form, blank_form(:skill))
          |> assign(:requirement_form, blank_form(:requirement))
          |> assign(coach_form: coach_form(), coach_thinking: false, coach_proposals: [])
          # Bumped on every message: a new input id makes LiveView replace the focused
          # input, which is the only way to clear it after sending.
          |> assign(:coach_input_key, 0)
          # The last few turns, as text, for the coach's prompt; the stream renders them.
          |> assign(:coach_history, [])
          |> stream_configure(:coach_messages, dom_id: &"coach-message-#{&1.id}")
          |> stream(:coach_messages, [])
          |> assign_agent_status()
          |> stream(:runs, Agent.recent_runs(profile.id))
          |> load(profile, "Path built")
          |> assign(:show_changes, false)

        socket =
          if connected?(socket) do
            if params["interpret"] == "true" or needs_interpretation?(profile),
              do: start_interpretation(socket),
              else: maybe_start_tailoring(socket)
          else
            socket
          end

        {:ok, socket}
    end
  end

  defp blank_form(name), do: to_form(%{"name" => "", "level" => "3"}, as: name)
  defp coach_form, do: to_form(%{"message" => ""}, as: :coach)

  defp needs_interpretation?(profile) do
    is_binary(profile.goal_text) and profile.goal_text != "" and is_nil(profile.goal_template) and
      profile.requirements == []
  end

  # Rebuilds the path if the profile changed (a no-op otherwise) and refreshes everything
  # derived from it.
  defp load(socket, profile, reason) do
    {:ok, path} = Paths.rebuild_path(profile, reason)
    previous = socket.assigns.path
    changed? = previous != nil and previous.id != path.id
    graph = Skills.graph()
    analysis = Gaps.for_profile(profile, graph)
    progress = Paths.progress(path, profile)
    {:ok, profile} = Profiles.adopt_target_finish(profile, progress.eta)

    socket
    |> assign(:profile, profile)
    |> assign(:path, path)
    |> assign(:analysis, analysis)
    |> assign(:progress, progress)
    |> assign(:pace, Paths.pace(progress, profile))
    |> assign(:coach_suggestions, coach_suggestions(analysis, progress, path, graph))
    |> assign(:removed, Enum.filter(profile.requirements, & &1.removed))
    |> assign(:show_changes, changed?)
    |> stream(:steps, path.steps, reset: true)
  end

  defp refresh(socket, profile, reason) do
    socket = load(socket, profile, reason)
    if socket.assigns.show_changes, do: maybe_start_tailoring(socket), else: socket
  end

  defp assign_agent_status(socket) do
    assign(socket, llm_configured: LLM.configured?(), fault: Faults.current())
  end

  ## Agent work

  defp start_interpretation(socket) do
    profile = socket.assigns.profile

    socket
    |> assign(:interpreting, true)
    |> start_async(:interpret, fn -> GoalInterpreter.interpret(profile) end)
  end

  defp maybe_start_tailoring(socket) do
    %{profile: profile, path: path, fault: fault, llm_configured: configured} = socket.assigns
    pending? = StepTailor.pending_steps(path, @tailor_batch) != []
    running? = Map.get(socket.assigns, :tailoring, false)

    # Without a key every call would fail the same way; don't log a fallback per page
    # view. A simulated fault still runs, so the fallback can be demonstrated.
    if pending? and not running? and (configured or fault != :none) do
      socket
      |> assign(:tailoring, true)
      |> start_async(:tailor, fn -> StepTailor.tailor(profile, path, @tailor_batch) end)
    else
      socket
    end
  end

  @impl true
  def handle_async(:interpret, {:ok, %Outcome{} = outcome}, socket) do
    {outcome, profile} =
      case GoalInterpreter.save(Profiles.reload(socket.assigns.profile), outcome) do
        {:ok, profile} -> {outcome, profile}
        {:kept, profile} -> {GoalInterpreter.kept(outcome), profile}
      end

    reason =
      case outcome.source do
        :agent -> "the AI interpreted your goal"
        :fallback -> "your goal was matched offline"
      end

    {:noreply,
     socket
     |> assign(interpreting: false, goal_outcome: outcome)
     |> refresh(profile, reason)}
  end

  def handle_async(:interpret, {:exit, reason}, socket) do
    {:noreply,
     socket
     |> assign(:interpreting, false)
     |> assign(:goal_outcome, crashed_outcome(%{summary: "", requirements: []}, reason))}
  end

  def handle_async(:tailor, {:ok, %Outcome{} = outcome}, socket) do
    path = Paths.active_path(socket.assigns.profile)

    {:noreply,
     socket
     |> assign(tailoring: false, tailor_outcome: outcome, path: path)
     |> assign(:progress, Paths.progress(path, socket.assigns.profile))
     |> stream(:steps, path.steps, reset: true)}
  end

  def handle_async(:tailor, {:exit, reason}, socket) do
    {:noreply, assign(socket, tailoring: false, tailor_outcome: crashed_outcome(0, reason))}
  end

  def handle_async(:coach, {:ok, %Outcome{} = outcome}, socket) do
    proposals =
      outcome.result.changes
      |> Enum.with_index()
      |> Enum.map(fn {change, index} -> %{index: index, change: change, applied: false} end)

    {:noreply,
     socket
     |> assign(coach_thinking: false, coach_proposals: proposals)
     |> add_coach_turn(:coach, outcome.result.reply, outcome.error)}
  end

  def handle_async(:coach, {:exit, reason}, socket) do
    error = Error.new(:crashed, Exception.format_exit(reason))

    {:noreply,
     socket
     |> assign(:coach_thinking, false)
     |> add_coach_turn(:coach, "Something went wrong on my side. Try again?", error)}
  end

  defp crashed_outcome(result, reason) do
    Outcome.fallback(result, Error.new(:crashed, Exception.format_exit(reason)))
  end

  @impl true
  def handle_info({:agent_run, run}, socket) do
    {:noreply, stream_insert(socket, :runs, run, at: 0, limit: 8)}
  end

  ## Events

  @impl true
  def handle_event("put_skill", %{"skill" => %{"name" => name, "level" => level}}, socket) do
    with name when name != "" <- String.trim(name),
         {level, ""} when level in 1..5 <- Integer.parse(level),
         {:ok, profile} <- Profiles.put_skill(socket.assigns.profile, name, level) do
      {:noreply,
       socket
       |> assign(:skill_form, blank_form(:skill))
       |> refresh(profile, "#{name} set to #{Catalog.level_label(level)}")}
    else
      _ -> {:noreply, put_flash(socket, :error, "Enter a skill name and a level from 1 to 5")}
    end
  end

  def handle_event("remove_skill", %{"skill-id" => skill_id}, socket) do
    {:ok, profile} = Profiles.remove_skill(socket.assigns.profile, String.to_integer(skill_id))
    {:noreply, refresh(socket, profile, "a skill was removed from your profile")}
  end

  def handle_event(
        "add_requirement",
        %{"requirement" => %{"name" => name, "level" => level}},
        socket
      ) do
    with name when name != "" <- String.trim(name),
         {level, ""} when level in 1..5 <- Integer.parse(level),
         {:ok, profile} <- Profiles.add_requirement(socket.assigns.profile, name, level) do
      {:noreply,
       socket
       |> assign(:requirement_form, blank_form(:requirement))
       |> refresh(profile, "you added #{name} to the goal")}
    else
      _ -> {:noreply, put_flash(socket, :error, "Enter a skill name and a level from 1 to 5")}
    end
  end

  def handle_event("remove_gap", %{"skill-id" => skill_id}, socket) do
    profile = socket.assigns.profile
    skill_id = String.to_integer(skill_id)

    {:ok, profile} =
      case Enum.find(profile.requirements, &(&1.skill_id == skill_id)) do
        nil -> Profiles.exclude_skill(profile, skill_id)
        requirement -> Profiles.remove_requirement(profile, requirement.id)
      end

    {:noreply, refresh(socket, profile, "you removed a skill from the goal")}
  end

  def handle_event("restore_requirement", %{"id" => id}, socket) do
    {:ok, profile} = Profiles.restore_requirement(socket.assigns.profile, String.to_integer(id))
    {:noreply, refresh(socket, profile, "you brought a skill back into the goal")}
  end

  def handle_event("set_template", %{"goal_template" => slug}, socket) do
    slug = if slug == "", do: nil, else: slug

    case Profiles.update_profile(socket.assigns.profile, %{goal_template: slug}) do
      {:ok, profile} ->
        {:noreply, refresh(socket, profile, "the goal changed to #{template_title(slug)}")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Unknown goal")}
    end
  end

  def handle_event("interpret_goal", _params, socket) do
    {:noreply, start_interpretation(socket)}
  end

  def handle_event("tailor", _params, socket) do
    {:noreply, socket |> assign_agent_status() |> maybe_start_tailoring()}
  end

  def handle_event("set_status", %{"id" => id, "status" => status}, socket) do
    step = Paths.get_step!(String.to_integer(id))

    if step.learning_path.profile_id == socket.assigns.profile.id do
      {:ok, _step} =
        case status do
          "done" -> Paths.complete_step(step)
          "skipped" -> Paths.skip_step(step)
          "todo" -> Paths.reopen_step(step)
        end

      profile = Profiles.reload(socket.assigns.profile)
      {:noreply, load(socket, profile, "progress")}
    else
      {:noreply, put_flash(socket, :error, "That step belongs to another profile")}
    end
  end

  def handle_event("set_fault", %{"fault" => fault}, socket) do
    mode = Enum.find(Faults.modes(), :none, &(Atom.to_string(&1) == fault))
    Faults.set(mode)
    {:noreply, assign_agent_status(socket)}
  end

  def handle_event("coach_ask", %{"coach" => %{"message" => message}}, socket),
    do: handle_event("coach_ask", %{"message" => message}, socket)

  def handle_event("coach_ask", %{"message" => message}, socket) do
    message = message |> String.trim() |> String.slice(0, 500)

    if message == "" or socket.assigns.coach_thinking do
      {:noreply, socket}
    else
      %{profile: profile, path: path, coach_history: history} = socket.assigns

      {:noreply,
       socket
       |> assign(coach_thinking: true, coach_proposals: [], coach_form: coach_form())
       |> update(:coach_input_key, &(&1 + 1))
       |> add_coach_turn(:user, message, nil)
       |> start_async(:coach, fn -> Coach.ask(profile, path, message, history) end)}
    end
  end

  def handle_event("coach_apply", %{"index" => index}, socket) do
    index = String.to_integer(index)

    case Enum.find(socket.assigns.coach_proposals, &(&1.index == index and not &1.applied)) do
      nil ->
        {:noreply, socket}

      %{change: change} ->
        case Change.apply_to(change, socket.assigns.profile) do
          {:ok, profile} ->
            proposals =
              Enum.map(socket.assigns.coach_proposals, fn proposal ->
                if proposal.index == index, do: %{proposal | applied: true}, else: proposal
              end)

            {:noreply,
             socket
             |> assign(:coach_proposals, proposals)
             |> refresh(profile, "coach: #{Change.describe(change)}")}

          {:error, _changeset} ->
            {:noreply, put_flash(socket, :error, "Couldn't apply that change")}
        end
    end
  end

  def handle_event("keep_date", _params, socket) do
    %{profile: profile, pace: pace} = socket.assigns

    with %{weekly_minutes_needed: minutes} when is_integer(minutes) <- pace,
         {:ok, profile} <- Profiles.update_profile(profile, %{weekly_minutes: minutes}) do
      {:noreply,
       socket
       |> refresh(profile, "weekly time raised to keep the date")
       |> put_flash(
         :info,
         "Weekly time set to #{duration(minutes)} to finish by #{date(pace.target)}."
       )}
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("move_date", _params, socket) do
    %{profile: profile, pace: pace} = socket.assigns

    case Profiles.update_profile(profile, %{target_finish_on: pace.eta}) do
      {:ok, profile} -> {:noreply, refresh(socket, profile, "target date moved")}
      {:error, _changeset} -> {:noreply, socket}
    end
  end

  def handle_event("unfocus", %{"skill-id" => skill_id}, socket) do
    {:ok, profile} = Profiles.unfocus(socket.assigns.profile, String.to_integer(skill_id))
    {:noreply, refresh(socket, profile, "a skill no longer goes first")}
  end

  def handle_event("dismiss_changes", _params, socket) do
    {:noreply, assign(socket, :show_changes, false)}
  end

  @coach_history_turns 6

  defp add_coach_turn(socket, role, text, error) do
    message = %{id: System.unique_integer([:positive]), role: role, text: text, error: error}

    history =
      Enum.take(
        socket.assigns.coach_history ++ [%{role: role, text: text}],
        -@coach_history_turns
      )

    socket
    |> assign(:coach_history, history)
    |> stream_insert(:coach_messages, message)
  end

  # Things to say that fit this path: pull forward the goal's deepest new skill (most
  # prerequisites in the gap, then the longest wait), ask about the next step, claim a
  # skill.
  defp coach_suggestions(analysis, progress, path, graph) do
    gap_ids = MapSet.new(analysis.gaps, & &1.skill_id)

    first_step =
      path.steps
      |> Enum.with_index()
      |> Enum.reverse()
      |> Map.new(&{elem(&1, 0).skill_id, elem(&1, 1)})

    depth = fn id ->
      graph |> Graph.prerequisites(id) |> Enum.count(&MapSet.member?(gap_ids, &1))
    end

    main =
      Enum.max_by(
        analysis.gaps,
        &{&1.target_level, &1.current_level == 0, depth.(&1.skill_id),
         Map.get(first_step, &1.skill_id, -1)},
        fn -> nil end
      )

    next = progress.next_step

    [
      main && "Start with #{main.skill_name}",
      next && "Why is #{next.skill.name} next?",
      next && next.skill.name != (main && main.skill_name) &&
        "I already know #{next.skill.name} basics"
    ]
    |> Enum.filter(&is_binary/1)
  end

  defp focused_skills(profile, analysis) do
    names = Map.new(analysis.gaps ++ analysis.covered, &{&1.skill_id, &1.skill_name})
    for id <- profile.focus_skill_ids, name when is_binary(name) <- [names[id]], do: {id, name}
  end

  defp template_title(nil), do: "your own words"
  defp template_title(slug), do: Catalog.goal(slug).title

  defp fault_label(:none), do: "Off: real API"
  defp fault_label(:timeout), do: "Hang (timeout)"
  defp fault_label(:server_error), do: "HTTP 529 overloaded"
  defp fault_label(:malformed), do: "Malformed JSON"

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <section id="plan-header" class="flex flex-wrap items-end justify-between gap-4">
        <div class="space-y-1">
          <h1 class="text-2xl font-semibold tracking-tight">{@profile.name}</h1>
          <p class="text-base-content/70">
            {@profile.title || "Developer"} · {@profile.years_experience} years · {duration(
              @profile.weekly_minutes
            )} a week
          </p>
        </div>
        <div class="flex items-center gap-2">
          <.agent_status configured={@llm_configured} fault={@fault} />
          <.button navigate={~p"/profiles/#{@profile}/edit"} id="edit-profile" class="btn btn-sm">
            <.icon name="hero-pencil-square" class="size-4" /> Edit
          </.button>
        </div>
      </section>

      <section id="progress" class="rounded-xl border border-base-300 bg-base-100 p-5">
        <div class="flex flex-wrap items-baseline justify-between gap-2">
          <p class="font-medium">
            {@progress.done} of {@progress.total} steps done
          </p>
          <p class="text-sm text-base-content/70">
            <%= if @progress.next_step do %>
              {duration(@progress.remaining_minutes)} left · finish around
              <span id="eta" class="font-semibold text-base-content">{date(@progress.eta)}</span>
            <% else %>
              <span class="font-semibold text-success">Path complete</span>
            <% end %>
          </p>
        </div>
        <progress class="progress progress-primary mt-3 w-full" value={@progress.percent} max="100" />
        <.pace_note pace={@pace} />
      </section>

      <.change_summary
        :if={@show_changes}
        summary={@path.change_summary}
        weekly_minutes={@profile.weekly_minutes}
      />

      <div class="grid gap-6 lg:grid-cols-3">
        <div class="space-y-6 lg:col-span-1">
          <.profile_panel
            profile={@profile}
            form={@skill_form}
            level_options={@level_options}
            skill_names={@skill_names}
          />
          <.goal_panel
            profile={@profile}
            interpreting={@interpreting}
            outcome={@goal_outcome}
            template_options={@template_options}
          />
          <.coach_panel
            messages={@streams.coach_messages}
            proposals={@coach_proposals}
            suggestions={@coach_suggestions}
            thinking={@coach_thinking}
            form={@coach_form}
            input_key={@coach_input_key}
          />
        </div>
        <div class="space-y-6 lg:col-span-2">
          <.gap_panel
            analysis={@analysis}
            removed={@removed}
            form={@requirement_form}
            level_options={@level_options}
          />
          <.path_panel
            path={@path}
            progress={@progress}
            steps={@streams.steps}
            tailoring={@tailoring}
            outcome={@tailor_outcome}
            focus={focused_skills(@profile, @analysis)}
          />
          <.agent_panel fault={@fault} fault_options={@fault_options} runs={@streams.runs} />
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :configured, :boolean, required: true
  attr :fault, :atom, required: true

  defp agent_status(assigns) do
    ~H"""
    <span
      id="agent-status"
      class={[
        "badge gap-1 py-3",
        cond do
          @fault != :none -> "badge-warning"
          @configured -> "badge-secondary badge-outline"
          true -> "badge-ghost"
        end
      ]}
    >
      <.icon name="hero-sparkles-micro" class="size-3" />
      <%= cond do %>
        <% @fault != :none -> %>
          Simulated outage: {fault_label(@fault)}
        <% @configured -> %>
          Claude connected
        <% true -> %>
          AI offline (no API key), fallbacks active
      <% end %>
    </span>
    """
  end

  attr :profile, :any, required: true
  attr :form, :any, required: true
  attr :level_options, :list, required: true
  attr :skill_names, :list, required: true

  defp profile_panel(assigns) do
    ~H"""
    <section id="skills-panel" class="rounded-xl border border-base-300 bg-base-100 p-5">
      <h2 class="font-semibold">Your skills</h2>
      <ul id="profile-skills" class="mt-3 divide-y divide-base-200">
        <li :if={@profile.skills == []} class="py-2 text-sm text-base-content/60">
          No skills yet: add what you already know so the path can skip it.
        </li>
        <li
          :for={skill <- @profile.skills}
          id={"profile-skill-#{skill.skill_id}"}
          class="group flex items-center justify-between gap-2 py-1.5"
        >
          <span class="text-sm">
            {skill.skill.name}
            <span :if={skill.skill.custom} class="badge badge-ghost badge-xs">custom</span>
          </span>
          <span class="flex items-center gap-2">
            <.level_dots level={skill.level} />
            <button
              type="button"
              phx-click="remove_skill"
              phx-value-skill-id={skill.skill_id}
              class="opacity-0 transition group-hover:opacity-100"
              aria-label={"Remove #{skill.skill.name}"}
            >
              <.icon name="hero-x-mark-micro" class="size-4 text-base-content/50" />
            </button>
          </span>
        </li>
      </ul>
      <.form for={@form} id="skill-form" phx-submit="put_skill" class="mt-3 flex items-end gap-2">
        <div class="flex-1">
          <.input field={@form[:name]} type="text" placeholder="Add a skill" list="skill-names" />
        </div>
        <div class="w-36">
          <.input field={@form[:level]} type="select" options={@level_options} />
        </div>
        <.button class="btn btn-sm mb-2" aria-label="Add skill"><.icon
          name="hero-plus"
          class="size-4"
        /></.button>
      </.form>
      <datalist id="skill-names">
        <option :for={name <- @skill_names} value={name} />
      </datalist>
    </section>
    """
  end

  attr :profile, :any, required: true
  attr :interpreting, :boolean, required: true
  attr :outcome, :any, required: true
  attr :template_options, :list, required: true

  defp goal_panel(assigns) do
    ~H"""
    <section id="goal-panel" class="space-y-3 rounded-xl border border-base-300 bg-base-100 p-5">
      <h2 class="font-semibold">Goal</h2>
      <p :if={@profile.goal_text} class="text-sm">
        <span class="badge badge-ghost badge-sm">{@profile.goal_kind}</span> {@profile.goal_text}
      </p>
      <button
        :if={@profile.goal_text}
        id="interpret-goal"
        type="button"
        phx-click="interpret_goal"
        disabled={@interpreting}
        class="btn btn-secondary btn-sm w-full"
      >
        <%= if @interpreting do %>
          <span class="loading loading-dots loading-xs"></span> Reading your goal...
        <% else %>
          <.icon name="hero-sparkles" class="size-4" /> Interpret my goal with AI
        <% end %>
      </button>
      <.outcome_note
        id="goal-outcome"
        outcome={@outcome}
        agent_text={@outcome && @outcome.result.summary}
        fallback_text={@outcome && @outcome.result.summary}
        retry="interpret_goal"
      />
      <.form for={%{}} as={:goal} id="template-form" phx-change="set_template">
        <label for="goal_template" class="text-sm text-base-content/70">Or use a ready-made goal</label>
        <select id="goal_template" name="goal_template" class="select select-sm mt-1 w-full">
          <option value="">-</option>
          <option
            :for={{title, slug} <- @template_options}
            value={slug}
            selected={slug == @profile.goal_template}
          >
            {title}
          </option>
        </select>
      </.form>
    </section>
    """
  end

  attr :path, :any, required: true
  attr :progress, :any, required: true
  attr :steps, :any, required: true
  attr :tailoring, :boolean, required: true
  attr :outcome, :any, required: true
  attr :focus, :list, required: true, doc: "{skill_id, name} of skills put first"

  defp path_panel(assigns) do
    ~H"""
    <section id="path-panel" class="rounded-xl border border-base-300 bg-base-100 p-5">
      <div class="flex items-center justify-between gap-2">
        <h2 class="font-semibold">
          Learning path <span class="text-base-content/50">v{@path.version}</span>
        </h2>
        <button
          id="tailor-steps"
          type="button"
          phx-click="tailor"
          disabled={@tailoring}
          class="btn btn-ghost btn-xs"
        >
          <%= if @tailoring do %>
            <span class="loading loading-dots loading-xs"></span> Tailoring next steps...
          <% else %>
            <.icon name="hero-sparkles-micro" class="size-3" /> Tailor next steps
          <% end %>
        </button>
      </div>

      <div :if={@focus != []} id="focus" class="mt-2 flex flex-wrap items-center gap-1 text-sm">
        <span class="text-base-content/60">First:</span>
        <span :for={{id, name} <- @focus} class="badge badge-primary badge-sm gap-1">
          {name}
          <button
            type="button"
            phx-click="unfocus"
            phx-value-skill-id={id}
            aria-label={"Stop putting #{name} first"}
          >
            <.icon name="hero-x-mark-micro" class="size-3" />
          </button>
        </span>
      </div>

      <.outcome_note
        id="tailor-outcome"
        outcome={@outcome}
        agent_text={@outcome && "Tailored #{@outcome.result} steps to what you already know."}
        fallback_text="Steps keep their standard text."
        retry="tailor"
      />

      <div
        :if={@progress.next_step}
        id="next-step"
        class="mt-4 rounded-xl border-2 border-primary/60 bg-primary/5 p-4"
      >
        <p class="text-xs font-semibold uppercase tracking-wide text-primary">Next step</p>
        <.step_body step={@progress.next_step} />
        <div class="mt-3 flex flex-wrap gap-2">
          <button
            id="complete-next"
            type="button"
            phx-click="set_status"
            phx-value-id={@progress.next_step.id}
            phx-value-status="done"
            class="btn btn-primary btn-sm"
          >
            <.icon name="hero-check" class="size-4" /> Done
          </button>
          <button
            id="skip-next"
            type="button"
            phx-click="set_status"
            phx-value-id={@progress.next_step.id}
            phx-value-status="skipped"
            class="btn btn-ghost btn-sm"
          >
            I already know this
          </button>
        </div>
      </div>

      <ol id="steps" phx-update="stream" class="mt-4 max-h-[28rem] space-y-1 overflow-y-auto pr-1">
        <li id="steps-empty" class="hidden only:block text-sm text-base-content/60">
          Nothing to learn: your skills already cover this goal.
        </li>
        <li :for={{id, step} <- @steps} id={id} class="rounded-lg hover:bg-base-200/60">
          <details class="group px-2 py-1.5">
            <summary class="flex cursor-pointer list-none items-center gap-3">
              <.step_icon
                step={step}
                next?={@progress.next_step && @progress.next_step.id == step.id}
              />
              <span class={[
                "flex-1 text-sm",
                step.status != "todo" && "text-base-content/50 line-through"
              ]}>
                {step.title}
                <.icon :if={step.tailored} name="hero-sparkles-micro" class="size-3 text-secondary" />
              </span>
              <span class="text-xs text-base-content/50">{duration(step.estimated_minutes)}</span>
              <button
                :if={step.status != "todo"}
                type="button"
                phx-click="set_status"
                phx-value-id={step.id}
                phx-value-status="todo"
                class="btn btn-ghost btn-xs"
              >
                Undo
              </button>
              <button
                :if={step.status == "todo"}
                type="button"
                phx-click="set_status"
                phx-value-id={step.id}
                phx-value-status="done"
                class="btn btn-ghost btn-xs"
                aria-label={"Mark #{step.title} done"}
              >
                <.icon name="hero-check-micro" class="size-4" />
              </button>
            </summary>
            <div class="pb-2 pl-8 pr-2">
              <.step_body step={step} compact />
            </div>
          </details>
        </li>
      </ol>
    </section>
    """
  end

  attr :step, :any, required: true
  attr :compact, :boolean, default: false

  defp step_body(assigns) do
    ~H"""
    <h3 :if={!@compact} class="mt-1 text-lg font-semibold">
      {@step.title}
      <.icon :if={@step.tailored} name="hero-sparkles" class="size-4 text-secondary" />
    </h3>
    <p class="text-xs text-base-content/60">
      {@step.skill.name} → {Catalog.level_label(@step.level)} · about {duration(
        @step.estimated_minutes
      )}
    </p>
    <p class="mt-2 text-sm">{@step.body}</p>
    <p :if={@step.exercise} class="mt-2 text-sm">
      <span class="font-medium">Exercise:</span> {@step.exercise}
    </p>
    <p :if={@step.transfer_note} class="mt-2 text-xs text-success">
      <.icon name="hero-bolt-micro" class="size-3" /> {@step.transfer_note}
    </p>
    """
  end

  attr :step, :any, required: true
  attr :next?, :boolean, default: false

  defp step_icon(assigns) do
    ~H"""
    <%= cond do %>
      <% @step.status == "done" -> %>
        <.icon name="hero-check-circle-solid" class="size-5 text-success" />
      <% @step.status == "skipped" -> %>
        <.icon name="hero-forward-solid" class="size-5 text-base-content/40" />
      <% @next? -> %>
        <.icon name="hero-arrow-right-circle-solid" class="size-5 text-primary" />
      <% true -> %>
        <span class="mx-0.5 size-4 rounded-full border-2 border-base-300"></span>
    <% end %>
    """
  end

  attr :analysis, :any, required: true
  attr :removed, :list, required: true
  attr :form, :any, required: true
  attr :level_options, :list, required: true

  defp gap_panel(assigns) do
    ~H"""
    <section id="gap-panel" class="rounded-xl border border-base-300 bg-base-100 p-5">
      <div class="flex items-baseline justify-between">
        <h2 class="font-semibold">Gap analysis</h2>
        <span class="text-sm text-base-content/60">
          {length(@analysis.gaps)} skills to grow · {duration(@analysis.total_minutes)}
        </span>
      </div>

      <ul id="gaps" class="mt-3 divide-y divide-base-200">
        <li :if={@analysis.gaps == []} class="py-2 text-sm text-base-content/60">
          No gaps. Pick a goal or add requirements below.
        </li>
        <li :for={item <- @analysis.gaps} id={"gap-#{item.skill_id}"} class="group py-2">
          <div class="flex items-center gap-3">
            <span class="w-40 truncate text-sm font-medium">{item.skill_name}</span>
            <.level_dots level={item.current_level} target={item.target_level} />
            <.source_badge source={item.source} />
            <span class="flex-1" />
            <span class="text-xs text-base-content/60">{duration(item.minutes)}</span>
            <button
              type="button"
              phx-click="remove_gap"
              phx-value-skill-id={item.skill_id}
              class="opacity-0 transition group-hover:opacity-100 focus:opacity-100"
              aria-label={"Remove #{item.skill_name} from the goal"}
            >
              <.icon name="hero-x-mark-micro" class="size-4 text-base-content/50" />
            </button>
          </div>
          <p
            :if={item.source == "prerequisite" or item.rationale}
            id={"gap-#{item.skill_id}-why"}
            class="mt-0.5 ml-40 pl-3 text-xs text-base-content/60"
          >
            <%= if item.source == "prerequisite" do %>
              Needed for {Enum.join(item.required_by, ", ")}.
            <% else %>
              {item.rationale}
            <% end %>
          </p>
          <p :if={item.transfer} class="ml-40 pl-3 text-xs text-success">
            <.icon name="hero-bolt-micro" class="size-3" />
            {round(item.transfer.discount * 100)}% quicker: {item.transfer.reason}
          </p>
        </li>
      </ul>

      <div :if={@analysis.covered != []} id="covered" class="mt-3 text-sm">
        <span class="text-base-content/60">Already covered:</span>
        <span :for={item <- @analysis.covered} class="badge badge-success badge-outline badge-sm ml-1">
          {item.skill_name}
        </span>
      </div>

      <div :if={@removed != []} id="removed" class="mt-2 text-sm">
        <span class="text-base-content/60">Removed:</span>
        <button
          :for={requirement <- @removed}
          type="button"
          phx-click="restore_requirement"
          phx-value-id={requirement.id}
          class="badge badge-ghost badge-sm ml-1 line-through hover:no-underline"
          title="Bring back"
        >
          {requirement.skill.name}
        </button>
      </div>

      <.form
        for={@form}
        id="requirement-form"
        phx-submit="add_requirement"
        class="mt-4 flex items-end gap-2"
      >
        <div class="flex-1">
          <.input
            field={@form[:name]}
            type="text"
            placeholder="Add a skill to the goal"
            list="skill-names"
          />
        </div>
        <div class="w-36">
          <.input field={@form[:level]} type="select" options={@level_options} />
        </div>
        <.button class="btn btn-sm mb-2" aria-label="Add to goal"><.icon
          name="hero-plus"
          class="size-4"
        /></.button>
      </.form>
    </section>
    """
  end

  attr :fault, :atom, required: true
  attr :fault_options, :list, required: true
  attr :runs, :any, required: true

  defp agent_panel(assigns) do
    ~H"""
    <section id="agent-panel" class="rounded-xl border border-base-300 bg-base-100 p-5">
      <div class="flex flex-wrap items-center justify-between gap-2">
        <h2 class="font-semibold">Agent activity</h2>
        <.form
          for={%{}}
          as={:fault}
          id="fault-form"
          phx-change="set_fault"
          class="flex items-center gap-2"
        >
          <label for="fault" class="text-xs text-base-content/60">Simulate an outage</label>
          <select id="fault" name="fault" class="select select-xs">
            <option :for={{label, mode} <- @fault_options} value={mode} selected={mode == @fault}>
              {label}
            </option>
          </select>
        </.form>
      </div>
      <ul id="agent-runs" phx-update="stream" class="mt-2 divide-y divide-base-200">
        <li id="agent-runs-empty" class="hidden only:block py-2 text-sm text-base-content/60">
          No agent calls yet.
        </li>
        <.agent_run :for={{id, run} <- @runs} id={id} run={run} />
      </ul>
    </section>
    """
  end
end
