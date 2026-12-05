# Work log

Decisions that shaped this solution, and why. Each decision has an ID (`D1`, `D2`, ...);
every commit that carries one out ends with a `Decision: Dn` trailer.

```
git log --grep="Decision: D1" --oneline
git log --oneline -- .worklog/README.md
```

## About your build

| | |
|---|---|
| Stack you built in | Elixir (Phoenix LiveView, Ecto, SQLite) |
| Interface (API, CLI, UI, other) | Web UI (LiveView) + JSON API |
| Coding agent(s) and model(s) | Claude Code, Claude Opus 5.5 |
| LLM used in the agent feature | Anthropic Claude via the Messages API |
| Extensions built, if any | _filled in as they land_ |

## Decisions

### D1. Elixir + Phoenix LiveView + SQLite, not Rust

- **When:** day 2
- **Area:** architecture
- **Context:** distance "far" from a Python home stack allows Rust or Elixir. The demo must
  show five capabilities in three minutes, and judges score idiomatic code plus how the
  LLM feature behaves when a call fails.
- **Options considered:** Rust (Axum + sqlx + htmx, or a CLI); Elixir with Phoenix LiveView.
- **Choice:** Elixir 1.20 / OTP 29, Phoenix 1.8 LiveView, Ecto with SQLite.
- **Why:** LiveView gives an interactive UI without a separate JS frontend, which keeps the
  video simple. Supervised tasks with timeouts are the idiomatic Elixir answer to "the LLM
  call failed", so the resilience story is native, not bolted on. SQLite means a judge runs
  `mix setup` with no database server. Trade-off: Rust would have been more useful for an
  ML career (PyO3, polars), and LiveView limits the UI to what server rendering does well.
- **Agent's role:** the agent compared both stacks against the scoring rules and
  recommended Elixir; I picked it. The agent installed OTP/Elixir from the official
  precompiled builds (checksums verified) because the official install script refuses
  Linux Mint, then generated the app with `mix phx.new --database sqlite3 --no-mailer`.
- **Commits:** _pending_
- **Looking back:** _pending_

## Anything else

_Known limitations and shortcuts go here at the end._
