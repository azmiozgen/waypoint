# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :waypoint,
  ecto_repos: [Waypoint.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :waypoint, WaypointWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: WaypointWeb.ErrorHTML, json: WaypointWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Waypoint.PubSub,
  live_view: [signing_salt: "TguNBZQS"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  waypoint: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  waypoint: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# The LLM behind the agent features. `Waypoint.LLM.Anthropic` talks to the Claude API;
# the API key and model are read at runtime (see runtime.exs).
config :waypoint, :llm_adapter, Waypoint.LLM.Anthropic

config :waypoint, Waypoint.LLM.Anthropic,
  model: "claude-opus-5-5",
  effort: "low",
  # Streaming answers arrive in chunks well under a second apart; 15 s of silence
  # means the connection is stuck, so fail and retry instead of waiting it out.
  idle_timeout: 15_000,
  max_retries: 2

# Hard deadline for one agent call, retries included. Simulated outages (the fault
# injector in the UI) use a short deadline so a demo never waits a full minute.
config :waypoint, Waypoint.Agent,
  deadline_ms: 90_000,
  simulated_outage_deadline_ms: 4_000

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
