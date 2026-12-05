import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :waypoint, Waypoint.Repo,
  database: Path.expand("../waypoint_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :waypoint, WaypointWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "/gbv7f0Bir+eh7AZF6n+4exogk5g5eEsXbN4cXpUlOqqp1eUdBbDbTdvm71dJKZN",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Agent features talk to a Mox mock; the Anthropic adapter's own tests stub HTTP with
# Req.Test, so no test ever reaches the network.
config :waypoint, :llm_adapter, Waypoint.LLM.Mock

config :waypoint, Waypoint.LLM.Anthropic,
  api_key: "test-key",
  req_options: [plug: {Req.Test, Waypoint.LLM.Anthropic}, retry: false]

config :waypoint, Waypoint.Agent, deadline_ms: 300, simulated_outage_deadline_ms: 50
