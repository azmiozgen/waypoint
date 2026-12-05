defmodule WaypointWeb.ProfileLive.Index do
  use WaypointWeb, :live_view

  alias Waypoint.{Demo, Profiles}
  alias Waypoint.Skills.Catalog

  @impl true
  def mount(_params, _session, socket) do
    profiles = Profiles.list_profiles()

    {:ok,
     socket
     |> assign(:page_title, "Profiles")
     |> assign(:empty?, profiles == [])
     |> stream(:profiles, profiles)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Skill profiles
        <:subtitle>
          Tell Waypoint what you know and where you're going; it maps the gap and builds a path
          you can work through step by step.
        </:subtitle>
        <:actions>
          <.button id="load-demo" phx-click="load_demo">
            <.icon name="hero-play" class="size-4" /> Try the demo profile
          </.button>
          <.button variant="primary" navigate={~p"/profiles/new"} id="new-profile">
            <.icon name="hero-plus" class="size-4" /> New profile
          </.button>
        </:actions>
      </.header>

      <div id="profiles" phx-update="stream" class="grid gap-4 sm:grid-cols-2">
        <div
          id="profiles-empty"
          class="hidden only:block rounded-xl border border-dashed border-base-300 p-8 text-center text-base-content/60 sm:col-span-2"
        >
          No profiles yet. Start with the demo, or create your own.
        </div>
        <.link
          :for={{id, profile} <- @streams.profiles}
          id={id}
          navigate={~p"/profiles/#{profile}"}
          class="group rounded-xl border border-base-300 bg-base-100 p-5 transition hover:-translate-y-0.5 hover:border-primary hover:shadow-md"
        >
          <div class="flex items-start justify-between gap-2">
            <div>
              <p class="font-semibold group-hover:text-primary">{profile.name}</p>
              <p class="text-sm text-base-content/60">
                {profile.title || "Developer"} · {profile.years_experience} years
              </p>
            </div>
            <.icon
              name="hero-arrow-right"
              class="size-5 text-base-content/40 group-hover:text-primary"
            />
          </div>
          <p class="mt-3 line-clamp-2 text-sm">
            <span class="text-base-content/60">Goal:</span> {goal(profile)}
          </p>
          <p class="mt-2 text-xs text-base-content/50">
            {length(profile.skills)} skills · {length(profile.requirements)} requirements
          </p>
        </.link>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("load_demo", _params, socket) do
    profile = Demo.create_profile!()
    {:noreply, push_navigate(socket, to: ~p"/profiles/#{profile}")}
  end

  defp goal(%{goal_text: text}) when is_binary(text) and text != "", do: text

  defp goal(%{goal_template: slug}) do
    case Catalog.goal(slug) do
      nil -> "not set yet"
      goal -> goal.title
    end
  end
end
