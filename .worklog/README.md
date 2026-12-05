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
- **Commits:** `3c3b3c7`
- **Looking back:** _pending_

### D2. Keep Phoenix's generated AGENTS.md and add a thin CLAUDE.md plus a format hook

- **When:** day 2
- **Area:** agent setup
- **Context:** I can't yet judge idiomatic Elixir myself, so the coding agent needs
  framework rules it will actually follow, and formatting must never be a review topic.
- **Options considered:** write my own Elixir style guide; rely on the agent's defaults;
  keep the `AGENTS.md` that Phoenix 1.8 generates (maintained by the Phoenix team) and
  layer project rules on top.
- **Choice:** `CLAUDE.md` imports `AGENTS.md` and adds project rules (fallback-first LLM,
  no secrets, worklog trailers). A `PostToolUse` hook runs `mix format` on every `.ex`,
  `.exs` and `.heex` file the agent edits; `mix precommit` runs before each commit.
- **Why:** framework authors know the idioms better than I do on day 2. The hook makes
  formatting deterministic instead of something the agent has to remember. Trade-off: one
  `mix format` per edit costs about a second.
- **Agent's role:** the agent proposed the split and wrote the hook; I tested it on a
  deliberately misformatted file before committing.
- **Commits:** `ea4b8ee`
- **Looking back:** _pending_

### D3. A small curated catalog on top of the skill graph, plus graph-derived transfer

- **When:** day 2
- **Area:** data
- **Context:** `skills.json` is a tree of 100 skills with no prerequisites, levels or
  roles, so it can't produce a gap for "become an ML engineer" on its own.
- **Options considered:** ask the LLM for requirements every time; hand-curate everything;
  a small curated catalog (prerequisites, goal templates, effort) validated against the
  graph, with the LLM covering what the catalog doesn't.
- **Choice:** `priv/data/catalog.json`, keyed by skill name, checked in tests so every
  name exists in the graph. Siblings and parents in the tree give an effort discount
  ("you know MySQL, PostgreSQL is quicker").
- **Why:** the gap analysis must work offline and be explainable; the tree's structure is
  the only real signal in the data, so transfer comes from it. Trade-off: the catalog
  covers a handful of roles, not every goal.
- **Agent's role:** the agent drafted the catalog; I checked the role requirements against
  my own sense of those jobs.
- **Commits:** `7ea086c`, `c36860c`, `326711d`
- **Looking back:** _pending_

### D4. The deterministic planner owns the path; the LLM interprets and enriches

- **When:** day 2
- **Area:** architecture / agent feature
- **Context:** judges score how the agent feature behaves when an LLM call fails.
- **Options considered:** LLM generates the whole path (best text, nothing without it);
  deterministic only (robust, no agent feature); deterministic planner that always
  produces a full path, with Claude interpreting free-text goals and tailoring step text,
  each result validated before it is used.
- **Choice:** the third. Agent calls run with LiveView `start_async`; the page shows the
  deterministic path at once and swaps in tailored content if and when it validates.
- **Why:** a failure only costs quality, never function, and it is visible ("AI
  unavailable: timeout") rather than silent. Trade-off: two code paths per feature to
  build and test.
- **Agent's role:** the agent laid out the three options against the scoring rules; I
  chose the hybrid.
- **Commits:** `7ea086c`, `a1c8109`
- **Looking back:** _pending_

### D5. The user's edits to the gap beat the catalog

- **When:** day 2
- **Area:** data / gap analysis
- **Context:** the gap is built from a goal (template or agent) plus prerequisites. Users
  must be able to add and remove skills, but a removed skill can come back as a
  prerequisite of another one (remove Docker, keep Kubernetes).
- **Options considered:** always re-add prerequisites (strictly "correct"); refuse to
  remove a skill something depends on; let the removal win and stop pulling it in.
- **Choice:** removing a template or agent requirement only marks it `removed`, and
  removed skills are excluded from prerequisite expansion. Hand-added requirements survive
  a change of goal template.
- **Why:** the developer knows things the catalog doesn't (they may learn Docker at work).
  A tool that argues by quietly re-adding skills feels broken. Trade-off: a user can
  produce a path with a missing foundation; the UI shows what each skill is required by,
  so it's an informed choice.
- **Agent's role:** the agent implemented the gap analysis and pointed out the
  remove-then-re-add loop in its tests; I picked "removal wins".
- **Commits:** `326711d`
- **Looking back:** _pending_

### D6. Order steps as a spiral, not skill by skill

- **When:** day 2
- **Area:** learning path
- **Context:** the first planner sorted whole skills by prerequisites. For a data
  scientist aiming at "ML engineer", Machine Learning (the point of the goal) came last,
  after months of JSON, Linux and AWS.
- **Options considered:** skill-level topological sort (simple, foundations first);
  priority to the goal's explicit requirements; a step-level sort where each step needs the
  previous level of its skill and the matching level of its prerequisites, with lower
  levels first.
- **Choice:** the step-level sort. Ties go to the lowest level, then the skill that
  unlocks most others, then the quickest.
- **Why:** every skill gets its orientation early, the goal's core included, and depth
  comes in rounds; prerequisites still hold at each level. Trade-off: more switching
  between skills, which suits short daily sessions anyway.
- **Agent's role:** the agent built the first version, printed a real path for a sample
  profile, spotted that the core skill came last, and proposed the spiral; I agreed after
  comparing both printed paths.
- **Commits:** `9633fe8`
- **Looking back:** _pending_

### D7. Paths are versioned; a rebuild carries finished work and explains itself

- **When:** day 2
- **Area:** data / progress check
- **Context:** "what happens if the path changes" must have a real answer: goals and
  skills change while someone is halfway through.
- **Options considered:** edit the path in place; throw it away and regenerate; store
  versions, carry finished steps over, and record a change summary.
- **Choice:** each rebuild writes a new version only if the steps differ. Done and
  skipped steps for skills the goal still needs move to the new version; finishing a step
  raises the profile's level, so the new plan starts from what was learned. The summary
  lists added and removed steps, steps kept done, and remaining minutes before and after.
- **Why:** progress is never lost, and the UI can say what changed and why. Trade-off: old
  versions accumulate (small rows, fine for this scale).
- **Agent's role:** the agent wrote the context and tests for carry-over, unchanged
  rebuilds and tailored text surviving a rebuild.
- **Commits:** `9633fe8`
- **Looking back:** _pending_

### D8. One LLM behaviour, raw HTTP via Req, supervised calls with a hard deadline

- **When:** day 2
- **Area:** agent feature / resilience
- **Context:** Elixir has no official Anthropic SDK. Judges test how the agent feature
  behaves when a call fails, so failures must be caught, classified and visible.
- **Options considered:** a community Elixir SDK; LangChain for Elixir; a small adapter
  over Req (already the Phoenix-recommended HTTP client) behind a `Waypoint.LLM`
  behaviour.
- **Choice:** `Waypoint.LLM.Anthropic` posts to the Messages API with structured JSON
  output, `fallbacks: "default"` for refusals, and Req retries on 408/429/5xx/529
  (`retry-after` honoured). Every failure becomes a typed `Waypoint.LLM.Error` (timeout,
  rate limited, overloaded, refused, truncated, invalid output, no key...).
  `Waypoint.Agent.call/4` runs the request in a `Task.Supervisor` task with a hard
  deadline, validates the data, logs an `agent_runs` row and broadcasts it. A fault
  injector (`Waypoint.LLM.Faults`) simulates hangs, 529s and malformed JSON on demand.
  Model `claude-opus-5-5` at `low` effort, both overridable by env.
- **Why:** few dependencies I'd have to trust blind; the behaviour makes Mox tests
  trivial; tasks make hangs and crashes harmless. Trade-off: I own the request format,
  pinned to an API version.
- **Agent's role:** the agent checked the current API shape against Anthropic's docs
  (structured output, refusal fallbacks, API version) and the installed Req 0.7's retry
  API before writing the adapter, then wrote tests for every error kind.
- **Commits:** `a1c8109`
- **Looking back:** _pending_

### D9. One LiveView plan page; agent work runs with start_async, outages on a switch

- **When:** day 2
- **Area:** interface
- **Context:** the video has three minutes to show five capabilities, and the agent's
  failure handling has to be visible, not just claimed.
- **Options considered:** a wizard (profile → gap → path pages); a single plan page with
  all five capabilities; an API plus a thin client.
- **Choice:** one plan page (skills, goal, gap, path with next step, "what changed",
  agent activity), a profile form, a one-click demo profile, and a JSON API with the same
  operations. Goal interpretation and step tailoring run with `start_async/3`; the
  deterministic gap and path render first. An outage switch on the page (hang, HTTP 529,
  malformed JSON) drives `Waypoint.LLM.Faults`, and the activity log shows each run's
  latency, tokens and fallback reason, live over PubSub.
- **Why:** everything the judges need is on one screen, and a failure can be shown on
  demand in seconds. Trade-off: a dense page; the step list scrolls inside its panel.
- **Agent's role:** the agent built the views and tests, then rendered the pages in
  headless Chrome to check them. That review moved the gap above the path and found the
  offline-matching problem in D10.
- **Commits:** `88b2946`
- **Looking back:** _pending_

### D10. Make the offline fallback good enough to demo

- **When:** day 2
- **Area:** agent feature / data
- **Context:** a screenshot with no API key showed an Elixir goal matched offline to the
  Node.js backend template: "backend" tied, and Elixir and Phoenix are not in the
  Proxify graph, so the matcher couldn't see them.
- **Options considered:** accept a weak fallback ("it's only a fallback"); call a second
  LLM provider; improve the offline matcher and the catalog.
- **Choice:** the catalog declares a few extra skills (Elixir, Phoenix, Rust), seeded as
  custom skills so they're never passed off as Proxify's. Add an Elixir/Phoenix template.
  Templates need a keyword hit, then score double for each of their skills named in the
  goal.
- **Why:** judges score how the feature behaves when the LLM fails; a fallback that
  picks the wrong stack fails that test while technically "working". Trade-off: the
  catalog now carries skills beyond the given graph, clearly marked custom.
- **Agent's role:** the agent found the problem in its own screenshot, proposed the fix,
  and added regression tests (Elixir goal → Elixir template; "go deeper into SQL" →
  no role template).
- **Commits:** `88b2946`
- **Looking back:** _pending_

## Anything else

_Known limitations and shortcuts go here at the end._
