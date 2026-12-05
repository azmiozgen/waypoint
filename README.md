# Waypoint

**Learning paths beyond your stack.** Waypoint takes a developer's current skills and a
goal (a role, a project or a new stack) and returns a personal learning path they can
work through step by step, with progress tracking and an LLM agent that keeps working,
visibly, when the LLM doesn't.

**Stack built in: Elixir** (Elixir 1.20 / OTP 29, Phoenix 1.8 LiveView, Ecto, SQLite).
Built for the Proxify "Go beyond your stack" hackathon by a Python developer, distance
"far".

**Demo video (2:52):** [youtu.be/_wrTNafvlzY](https://youtu.be/_wrTNafvlzY). It is a scripted recording against live
Claude with a synthetic narrator; [`demo/video/`](demo/video/) shows how it was made.

## Run it locally

You need Erlang/OTP 29 and Elixir 1.20 (versions pinned in `.tool-versions`; `mise
install` or `asdf install` picks them up). No database server: SQLite files are created
in the project folder.

```sh
mix setup                          # deps, database, skill graph seed, assets
export ANTHROPIC_API_KEY=sk-ant-…  # optional: without it, the agent features fall back
mix phx.server
```

Open http://localhost:4000 and click **Try the demo profile** (a Python data scientist
moving to backend work in Elixir), or create your own profile.

```sh
mix test        # 124 tests, no network: the LLM is mocked
mix precommit   # compile with warnings as errors, format, test
```

| Variable | Default | Purpose |
|---|---|---|
| `ANTHROPIC_API_KEY` | none | Enables the Claude agent features. Read at runtime, never stored or logged. |
| `ANTHROPIC_MODEL` | `claude-opus-5-5` | Model for the agent features. |
| `ANTHROPIC_EFFORT` | `low` | `output_config.effort` for each call. |

On Linux, the dev server warns that `inotify-tools` is missing; that only disables
browser live-reload.

## The five core capabilities

| Capability | Where |
|---|---|
| **Skill profile** | Profile form (name, role, experience, weekly time, goal) and the "Your skills" panel (any skill from the Proxify graph, or a new one, at levels 1 to 5). `Waypoint.Profiles` |
| **Gap analysis** | "Gap analysis" panel: required skills from the goal plus their prerequisites, current vs target level, why each is needed, effort, and how much quicker it is thanks to a related skill you know. Add or remove skills; removed ones can be restored. `Waypoint.Gaps` |
| **Learning path** | "Learning path" panel: one step per level to climb, ordered so prerequisites come first and every skill (including the core of the goal) starts early. Time per step and an ETA from your weekly budget. `Waypoint.Paths.Planner` |
| **Progress check** | Done / "I already know this" on each step; the next step is highlighted, your skill level rises as you finish steps, and any change to the goal or skills rebuilds the path as a new version, keeping finished work and showing what changed (steps added and removed, ETA before and after). `Waypoint.Paths` |
| **Agent feature** | Claude interprets a free-text goal into skills with reasons (and proposes skills the graph lacks), and tailors the next steps to what you already know. `Waypoint.Agent` |

## Extensions

- **Coach.** A chat on the plan page where you argue with your path: "I'd rather start
  with Phoenix", "I already know Docker", "my team uses GitLab, not GitHub Actions". Claude
  answers in a few sentences, pushes back when a request fights a prerequisite, and
  proposes changes as buttons. Nothing changes until you apply one; then the path is
  rebuilt as a new version that says what changed. Offline, the coach reads the same
  requests from keywords and says it did. `Waypoint.Agent.Coach`
- **Target date and pace.** Your first plan's finish estimate becomes your target
  (editable). When a missed week or a bigger goal pushes the estimate past it, the page
  says how far, and offers to keep the date (the weekly time that would) or move it.
  `Waypoint.Paths.Pace`

## When the LLM fails

The deterministic gap analysis and planner always produce a complete path; the agent only
improves it. Every LLM call:

- runs in a supervised task with a hard deadline (`Waypoint.Agent.call/4`), so a hang or
  crash never blocks or kills the page;
- is streamed, so 15 seconds of silence counts as a stalled connection and is retried,
  while a slow answer that keeps streaming is never cut off;
- is retried by Req on 408/429/5xx/529 (honouring `retry-after`) and on an overload
  reported mid-stream;
- is validated against the skill graph and the path before anything is stored;
- ends as data or as a typed error (`timeout`, `rate_limited`, `overloaded`, `refused`,
  `truncated`, `invalid_output`, `not_configured`...);
- is logged in the agent activity panel with latency, tokens and the fallback reason.

On failure, goal interpretation falls back to offline keyword and skill matching against
the goal templates, and steps keep their standard text. The page says so ("AI
unavailable (the API is overloaded)") and offers a retry. The **Simulate an outage**
switch on the plan page makes the API hang, return HTTP 529 or return malformed JSON, so
each path can be seen on demand.

## JSON API

```sh
curl localhost:4000/api/skills
curl -X POST localhost:4000/api/profiles -H 'content-type: application/json' -d '{
  "profile": {"name": "Ada", "goal_kind": "stack",
              "goal_text": "Build realtime services in Elixir with Phoenix",
              "skills": [{"name": "Python", "level": 4}]}}'
curl -X POST localhost:4000/api/profiles/1/interpret   # agent, or offline fallback
curl localhost:4000/api/profiles/1/gaps
curl localhost:4000/api/profiles/1/path
curl -X PATCH localhost:4000/api/steps/1 -H 'content-type: application/json' -d '{"status": "done"}'
curl -X PUT localhost:4000/api/profiles/1/skills -H 'content-type: application/json' -d '{"name": "Docker", "level": 3}'
curl -X POST localhost:4000/api/profiles/1/requirements -H 'content-type: application/json' -d '{"name": "Kubernetes", "level": 2}'
```

## How it's built

```
lib/waypoint/
  skills/        Proxify graph + curated catalog (prerequisites, families, effort, goals)
  profiles/      profiles, skill levels, goal requirements
  gaps.ex        gap analysis (pure)
  paths/         planner (pure topological sort), versioned paths, progress
  llm/           LLM behaviour, Anthropic adapter (Req), typed errors, fault injector
  agent/         supervised calls, goal interpreter + offline matcher, step tailor
lib/waypoint_web/
  live/          profile list and form, plan page
  controllers/api/  JSON API
```

Design notes: `docs/design.md`. Decisions and why: `.worklog/README.md`.

## Agent configuration

Built with Claude Code. `AGENTS.md` holds Phoenix's own generated rules; `CLAUDE.md`
adds project rules; `.claude/settings.json` runs `mix format` on every file the agent
edits (`.claude/hooks/mix-format.sh`).
