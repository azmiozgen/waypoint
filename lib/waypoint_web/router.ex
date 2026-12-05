defmodule WaypointWeb.Router do
  use WaypointWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {WaypointWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", WaypointWeb do
    pipe_through :browser

    live "/", ProfileLive.Index, :index
    live "/profiles/new", ProfileLive.Form, :new
    live "/profiles/:id/edit", ProfileLive.Form, :edit
    live "/profiles/:id", PlanLive.Show, :show
  end

  scope "/api", WaypointWeb.API do
    pipe_through :api

    get "/skills", SkillController, :index
    resources "/profiles", ProfileController, only: [:index, :show, :create]
    put "/profiles/:id/skills", ProfileController, :put_skill
    post "/profiles/:id/requirements", ProfileController, :add_requirement
    get "/profiles/:id/gaps", ProfileController, :gaps
    get "/profiles/:id/path", ProfileController, :path
    post "/profiles/:id/interpret", ProfileController, :interpret
    patch "/steps/:id", StepController, :update
  end

  # Enable LiveDashboard in development
  if Application.compile_env(:waypoint, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: WaypointWeb.Telemetry
    end
  end
end
