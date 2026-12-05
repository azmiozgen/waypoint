# Loads the Proxify skill graph. Run with `mix run priv/repo/seeds.exs`
# (also part of `mix setup` and `mix ecto.reset`). Safe to run more than once.
count = Waypoint.Skills.seed_graph!()
IO.puts("Seeded #{count} skills from the Proxify skill graph")
