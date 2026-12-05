# Waypoint design

Waypoint takes a developer's current skills and a goal (a role, a project or a new stack)
and returns a learning path they can work through step by step, with progress tracking
and an LLM that does real work: interpreting free-text goals and tailoring each step to
what the developer already knows.

## Goals

- The five core capabilities, each visible in the UI and the JSON API:
  1. **Skill profile**: skills with levels, years of experience, weekly time budget, goal.
  2. **Gap analysis**: skills missing for the goal, derived from the Proxify skill graph;
     the user can add or remove requirements.
  3. **Learning path**: ordered steps with time estimates and an ETA.
  4. **Progress check**: mark steps done, see what's next, see what changes when the path
     is rebuilt.
  5. **Agent feature**: Claude interprets goals and tailors steps, and the service keeps
     working, visibly, when Claude fails.
- Idiomatic Elixir/Phoenix: contexts, Ecto schemas and changesets, behaviours, tagged
  tuples, `with`, LiveView `start_async`, supervised tasks.

## Non-goals

- Authentication and accounts. Profiles are open records; this is a local demo service.
- Links to external courses. LLM-generated URLs are often wrong; steps name concepts and
  exercises instead.
- Deployment. It runs locally with `mix setup && mix phx.server`.

## Anti-goals (would count as failure even if it technically works)

- A path that only exists when the LLM answers. The deterministic planner always produces
  a complete path; the LLM only improves it.
- LLM output trusted blindly. Every response is validated against the skill graph and the
  planner's constraints before it touches the database.
- A spinner that blocks the page while Claude thinks.

## Knowledge layer

The starter `skills.json` is a tree: 100 skills, each with at most one parent, no levels,
no prerequisites, no roles. Waypoint adds a small curated catalog,
`priv/data/catalog.json`, keyed by skill name and validated against the graph in tests:

- **Prerequisites** beyond the parent link (React.js needs JavaScript, HTML, CSS;
  Kubernetes needs Docker and Linux).
- **Goal templates**: roles and stacks (for example "Backend engineer (Node.js)",
  "ML engineer", "DevOps engineer") with required skills and target levels, plus keywords
  for offline goal matching.
- **Effort**: hours per level step, with per-skill multipliers.

Graph-derived **transfer**: knowing a sibling (same parent) or the parent at level 3 or
higher discounts a skill's effort (MySQL makes PostgreSQL cheaper). This is how the path
tells you what you can move through quickly.

Users can add **custom skills** not in the graph (Elixir and Rust are not in it). The LLM
proposes them when interpreting goals; offline, the user adds them by hand.

Levels: 1 aware, 2 beginner, 3 practitioner, 4 proficient, 5 expert.

## Domain (contexts)

- `Waypoint.Skills`: graph and custom skills, catalog lookup, prerequisites, transfer.
- `Waypoint.Profiles`: `Profile` (name, title, years of experience, weekly minutes,
  goal kind, goal text, goal template), `ProfileSkill` (skill, level), and
  `Requirement` (skill, target level, source: template | agent | user, rationale,
  removed flag).
- `Waypoint.Gaps`: pure functions. Requirements plus transitive prerequisites, minus
  what the profile already covers, give gap items: skill, current level, target level,
  effort, transfer note.
- `Waypoint.Paths`: `LearningPath` (profile, version, active, generated_by, change
  summary) and `Step` (skill, level, position, title, body, estimated minutes, status
  todo | done | skipped, tailored flag). `Waypoint.Paths.Planner` is pure: it
  topologically sorts gap skills by prerequisites (Kahn), breaks ties by lower effort
  first, and emits one step per level increment.
- `Waypoint.Agent`: LLM features. Each call is recorded in `agent_runs` (purpose,
  status, error kind, latency, model, token counts; never prompts with secrets).

## Progress and path changes

- The next step is the first `todo` step in path order.
- Finishing the last step of a skill raises that skill's level on the profile.
- Any change to the profile, the goal or the requirements rebuilds the path as a new
  version. Done steps carry over by `(skill, level)`. The new version stores a change
  summary: steps added, steps removed, steps kept done, and the ETA before and after. The
  UI shows that summary as "what changed".

## Agent feature

Claude is reached only through the `Waypoint.LLM` behaviour. The adapter
`Waypoint.LLM.Anthropic` uses Req against `POST /v1/messages` (Elixir has no official SDK),
with structured JSON output (`output_config.format`), refusal fallbacks
(`fallbacks: "default"`), a receive timeout and Req's transient retry. Model and API key
come from the environment.

1. **Goal interpreter**: free text goal → required skills with target levels and a
   reason for each. Names are matched to the graph (case-insensitive, aliases); unknown
   names become custom skills. Offline fallback: keyword match against goal templates and
   skill names.
2. **Step tailor**: rewrites each step's title and body for this developer: an exercise,
   and a bridge from a skill they already have ("you know Python generators: Elixir
   streams are lazy in the same way"). Fallback: level-based templates.
3. **Coach** (extension): questions about the path ("why Docker before Kubernetes?",
   "can I start with Phoenix?"). Proposed reorders go through the planner's constraints.

Failure handling: LiveViews render the deterministic result at once and run agent calls
with `start_async`. Results replace the deterministic content when they pass validation.
Timeouts, HTTP errors, refusals, invalid JSON, schema mismatches and a missing API key
all become tagged errors. The page then keeps the deterministic content and shows why
("AI unavailable: timeout, showing the standard path", with a retry button). A fault
injector adapter can simulate timeouts, 5xx and malformed output, both for the demo and in
tests.

## Interfaces

- LiveView UI: profile list, profile editor, and a plan page with profile, gap, path,
  "what changed" and agent activity.
- JSON API under `/api`: skills, profiles, gaps, current path, complete or skip a step.

## Testing

ExUnit throughout. The planner and gap analysis are pure and tested directly. LLM
behaviour is tested with Mox, including every failure kind. LiveView tests cover the main
flows using element IDs.
