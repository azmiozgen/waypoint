defmodule WaypointWeb.ProfileLive.Form do
  use WaypointWeb, :live_view

  alias Waypoint.Profiles
  alias Waypoint.Profiles.Profile
  alias Waypoint.Skills.Catalog

  @impl true
  def mount(params, _session, socket) do
    {:ok,
     socket
     |> assign(:template_options, Enum.map(Catalog.goals(), &{&1.title, &1.slug}))
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :new, _params) do
    profile = %Profile{}

    socket
    |> assign(:page_title, "New profile")
    |> assign(:profile, profile)
    |> assign(:form, to_form(Profiles.change_profile(profile)))
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    profile = Profiles.get_profile!(id)

    socket
    |> assign(:page_title, "Edit #{profile.name}")
    |> assign(:profile, profile)
    |> assign(:form, to_form(Profiles.change_profile(profile)))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mx-auto max-w-2xl">
        <.header>
          {@page_title}
          <:subtitle>
            Describe your goal in your own words and the AI maps it to skills, or pick a
            ready-made goal. You add your current skills on the next screen.
          </:subtitle>
        </.header>

        <.form for={@form} id="profile-form" phx-change="validate" phx-submit="save" class="space-y-4">
          <div class="grid gap-4 sm:grid-cols-2">
            <.input field={@form[:name]} type="text" label="Name" placeholder="Ada" />
            <.input
              field={@form[:title]}
              type="text"
              label="Current role"
              placeholder="Data scientist"
            />
            <.input
              field={@form[:years_experience]}
              type="number"
              label="Years of experience"
              min="0"
            />
            <.input
              field={@form[:weekly_minutes]}
              type="number"
              label="Minutes per week for learning"
              min="20"
              step="10"
            />
            <.input
              field={@form[:target_finish_on]}
              type="date"
              label="Finish by (optional; set from your first plan otherwise)"
            />
          </div>

          <.input
            field={@form[:goal_kind]}
            type="select"
            label="Goal type"
            options={[{"A role", "role"}, {"A project", "project"}, {"A new stack", "stack"}]}
          />
          <.input
            field={@form[:goal_text]}
            type="textarea"
            label="Your goal, in your words"
            placeholder="e.g. Build a realtime chat service in Elixir and run it in production"
          />
          <.input
            field={@form[:goal_template]}
            type="select"
            label="Or start from a ready-made goal"
            prompt="None, interpret my words"
            options={@template_options}
          />

          <div class="flex justify-end gap-2">
            <.button navigate={if @profile.id, do: ~p"/profiles/#{@profile}", else: ~p"/"}>Cancel</.button>
            <.button variant="primary" phx-disable-with="Saving...">Save profile</.button>
          </div>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("validate", %{"profile" => params}, socket) do
    changeset = Profiles.change_profile(socket.assigns.profile, params)
    {:noreply, assign(socket, :form, to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"profile" => params}, socket) do
    save(socket, socket.assigns.live_action, params)
  end

  defp save(socket, :new, params) do
    case Profiles.create_profile(params) do
      {:ok, profile} ->
        {:noreply,
         socket
         |> put_flash(:info, "Profile created. Add the skills you already have.")
         |> push_navigate(to: ~p"/profiles/#{profile}")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  defp save(socket, :edit, params) do
    case Profiles.update_profile(socket.assigns.profile, params) do
      {:ok, profile} ->
        {:noreply,
         socket
         |> put_flash(:info, "Profile updated")
         |> push_navigate(to: ~p"/profiles/#{profile}")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end
end
