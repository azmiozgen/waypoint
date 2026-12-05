@AGENTS.md

# Waypoint project rules (for coding agents)

Waypoint turns a developer's skill profile and goal into a learning path they can work
through step by step. It is a hackathon entry built in Elixir/Phoenix by a Python developer,
so **idiomatic Elixir matters more than cleverness**: contexts, pattern matching, tagged
tuples, pipelines, `with`, behaviours, supervised processes.

## Ground rules

- Design lives in `docs/design.md`. Read it before changing domain modules.
- The deterministic planner is the source of truth. The LLM interprets goals and enriches
  steps; every LLM call must have a fallback that produces a usable result without it.
- The LLM is reached only through the `Waypoint.LLM` behaviour. Tests use the Mox mock,
  never the network.
- Never commit secrets. `ANTHROPIC_API_KEY` comes from the environment only, and is never
  logged, stored in the database, or written to `agent_runs`.
- Run `mix precommit` before every commit and fix everything it reports.

## Commits and the work log

- Every real design decision gets an entry in `.worklog/README.md` (IDs `D1`, `D2`, ...),
  added in the same commit as the first code that carries it out.
- Every commit that carries out a decision ends with one trailer line per decision:
  `Decision: D3`.
- Never squash, rebase, amend pushed commits, or force-push.

## Toolchain

Erlang/OTP and Elixir versions are pinned in `.tool-versions`. If `mix` is not on PATH, the
official precompiled builds live under `~/.elixir-install/installs/`.
