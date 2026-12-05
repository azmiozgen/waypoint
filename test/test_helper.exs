ExUnit.start()

Mox.defmock(Waypoint.LLM.Mock, for: Waypoint.LLM)

# The skill graph is reference data every test relies on: load it once, outside the
# sandbox, so each test sees it without re-seeding.
Waypoint.Skills.seed_graph!()

Ecto.Adapters.SQL.Sandbox.mode(Waypoint.Repo, :manual)
