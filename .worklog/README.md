# Work log

Decisions that shaped this solution, and why. Each has an ID (`D1`, `D2`, ...); every commit that carries one out ends with a `Decision: Dn` trailer (`git log --grep="Decision: D4" --oneline`).

## About your build

| | |
|---|---|
| Stack you built in | Elixir (Phoenix LiveView, Ecto, SQLite) |
| Interface (API, CLI, UI, other) | Web UI (LiveView) + JSON API |
| Coding agent(s) and model(s) | Claude Code, Claude Opus 5.5 |
| LLM used in the agent feature | Anthropic Claude via the Messages API |
| Extensions built, if any | Coach chat that argues about the path and proposes changes you apply (D13); target date with pace check and "keep the date / move the date" (D14) |

## Decisions

### D1. Elixir + Phoenix LiveView + SQLite, not Rust

- **When:** day 2 · **Area:** architecture
- **Context:** distance "far" from my Python home stack allows Rust or Elixir. The demo must show five capabilities in three minutes; judges score idiomatic code and how the LLM feature behaves when a call fails.
- **Options considered:** Rust (Axum + sqlx + htmx, or a CLI); Elixir with Phoenix LiveView.
- **Choice:** Elixir 1.20 / OTP 29, Phoenix 1.8 LiveView, Ecto with SQLite.
- **Why:** LiveView gives an interactive UI with no separate JS frontend; supervised tasks with timeouts are the native answer to "the LLM call failed"; SQLite means a judge runs `mix setup` with no database server. Trade-off: Rust would have been more useful for my ML career (PyO3, polars).
- **Agent's role:** compared both stacks against the scoring rules and recommended Elixir; I chose it. It installed OTP/Elixir from official precompiled builds (checksums verified) because the install script refuses Linux Mint, then ran `mix phx.new --database sqlite3 --no-mailer`.
- **Commits:** `3c3b3c7`
- **Looking back:** Same. SQLite kept setup to one command; its cost was synchronous DB tests (async ones hit "Database busy"). For a deployed version I'd move to PostgreSQL.

### D2. Keep Phoenix's generated AGENTS.md; add a thin CLAUDE.md and a format hook

- **When:** day 2 · **Area:** agent setup
- **Context:** I can't yet judge idiomatic Elixir myself, so the agent needs framework rules it follows, and formatting must never be a review topic.
- **Options considered:** write my own Elixir style guide; rely on the agent's defaults; keep the `AGENTS.md` Phoenix 1.8 generates and layer project rules on top.
- **Choice:** `CLAUDE.md` imports `AGENTS.md` and adds project rules (fallback-first LLM, no secrets, worklog trailers). A `PostToolUse` hook runs `mix format` on every edited `.ex`/`.exs`/`.heex`; `mix precommit` runs before each commit.
- **Why:** the framework authors know the idioms better than I do on day 2; the hook makes formatting deterministic. Trade-off: about a second per edit.
- **Agent's role:** proposed the split and wrote the hook; I tested it on a deliberately misformatted file.
- **Commits:** `ea4b8ee`
- **Looking back:** Same. The format hook removed most `mix precommit` round trips. Next time I'd also add a hook that refuses a commit before `mix precommit` passes.

### D3. A small curated catalog on top of the skill graph, plus transfer

- **When:** day 2 · **Area:** data
- **Context:** `skills.json` is a category tree (Kotlin sits under Android, Bash under DevOps): no prerequisites, levels or roles, so it can't produce a gap for "become an ML engineer" alone.
- **Options considered:** ask the LLM for requirements every time; hand-curate everything; a small catalog (prerequisites, goal templates, effort, skill families) validated against the graph, with the LLM covering the rest.
- **Choice:** `priv/data/catalog.json`, keyed by skill name and checked in tests (every name exists, no prerequisite cycles). Parent links are not prerequisites; they and curated families ("SQL databases") give an effort discount.
- **Why:** gap analysis must work offline and be explainable. Trade-off: the catalog covers a dozen goals, not every goal.
- **Agent's role:** drafted the catalog; I checked the role requirements against my sense of those jobs. It spotted that parent ≠ prerequisite in this taxonomy.
- **Commits:** `7ea086c`, `c36860c`, `326711d`
- **Looking back:** Same; the catalog is why every gap can be explained offline. The weak spot is the hand-set transfer discounts; with more time I'd calibrate them against how long steps really take.

### D4. The deterministic planner owns the path; the LLM interprets and enriches

- **When:** day 2 · **Area:** architecture / agent feature
- **Context:** judges score how the agent feature behaves when an LLM call fails.
- **Options considered:** LLM generates the whole path (best text, nothing without it); deterministic only (robust, no agent); deterministic planner that always produces a full path, with Claude interpreting free-text goals and tailoring step text, each result validated before use.
- **Choice:** the hybrid. The page shows the deterministic path at once and swaps in tailored content if and when it validates.
- **Why:** a failure costs quality, never function, and it is visible ("AI unavailable: timeout") rather than silent. Trade-off: two code paths per feature to build and test.
- **Agent's role:** laid out the three options against the scoring rules; I chose the hybrid.
- **Commits:** `7ea086c`, `a1c8109`
- **Looking back:** Same, and the failure tests bore it out: with Claude down the path never breaks, it only gets less personal. With more time, AI-proposed skills outside the graph would go to a review queue instead of becoming custom skills at once.

### D5. The user's edits to the gap beat the catalog

- **When:** day 2 · **Area:** gap analysis
- **Context:** users must add and remove skills, but a removed skill can come back as a prerequisite of another (remove Docker, keep Kubernetes).
- **Options considered:** always re-add prerequisites; refuse to remove a skill something depends on; let the removal win.
- **Choice:** removing marks a requirement `removed` (restorable) and removed skills are excluded from prerequisite expansion. Hand-added requirements survive a change of goal template.
- **Why:** the developer knows things the catalog doesn't (they may learn Docker at work); quietly re-adding skills feels broken. Trade-off: a user can drop a foundation, but the UI shows what each skill is needed for.
- **Agent's role:** implemented it and surfaced the remove-then-re-add loop in tests; I picked "removal wins".
- **Commits:** `326711d`
- **Looking back:** Same. Letting a user drop a foundation looked risky, but showing what each skill is needed for made it a visible choice rather than a silent gap.

### D6. Order steps as a spiral, not skill by skill

- **When:** day 2 · **Area:** learning path
- **Context:** the first planner sorted whole skills by prerequisites. For a data scientist aiming at "ML engineer", Machine Learning (the point of the goal) came last, after months of JSON, Linux and AWS.
- **Options considered:** skill-level topological sort; priority to explicit requirements; a step-level sort where each step needs its skill's previous level and its prerequisites' matching level, lower levels first.
- **Choice:** the step-level sort; ties go to lowest level, then the skill that unlocks most others, then the quickest.
- **Why:** every skill gets its orientation early, the goal's core included, and depth comes in rounds; prerequisites still hold at each level. Trade-off: more switching between skills, which suits short daily sessions.
- **Agent's role:** printed a real path for a sample profile, spotted the core skill came last, proposed the spiral; I agreed after comparing both paths.
- **Commits:** `9633fe8`
- **Looking back:** Same. It means more switching between skills; with more time I'd let the developer choose spiral or depth-first per profile.

### D7. Versioned paths: a rebuild carries finished work and explains itself

- **When:** day 2 · **Area:** progress check
- **Context:** "what happens if the path changes" needs a real answer; goals and skills change mid-path.
- **Options considered:** edit the path in place; regenerate from scratch; store versions, carry finished steps, record a change summary.
- **Choice:** a rebuild writes a new version only if steps differ. Done and skipped steps for skills still needed carry over; finishing a step raises the profile's level, so the new plan starts from what was learned. The summary lists steps added/removed, steps kept, and remaining time before/after.
- **Why:** progress is never lost and the UI can say what changed and why. Trade-off: old versions accumulate (small rows).
- **Agent's role:** wrote the context and tests for carry-over, no-op rebuilds and tailored text surviving a rebuild.
- **Commits:** `9633fe8`
- **Looking back:** Same. An end-to-end run found one gap: a pure reorder showed "0 added, 0 removed" and looked like nothing happened, so the summary now lists what moved up (`fc70131`).

### D8. One LLM behaviour, raw HTTP via Req, supervised calls with a hard deadline

- **When:** day 2 · **Area:** agent feature / resilience
- **Context:** Elixir has no official Anthropic SDK; failures must be caught, classified and visible.
- **Options considered:** a community Elixir SDK; LangChain for Elixir; a small adapter over Req behind a `Waypoint.LLM` behaviour.
- **Choice:** the adapter posts to the Messages API with structured JSON output, `fallbacks: "default"` for refusals, and Req retries on 408/429/5xx/529. Failures become typed `Waypoint.LLM.Error`s. `Waypoint.Agent.call/4` runs each request in a `Task.Supervisor` task with a hard deadline, validates, logs an `agent_runs` row and broadcasts it. `Waypoint.LLM.Faults` simulates hangs, 529s and malformed JSON. Model `claude-opus-5-5`, effort `low`, both env-overridable.
- **Why:** few dependencies to trust blind; the behaviour makes Mox tests trivial; tasks make hangs and crashes harmless. Trade-off: I own the request format, pinned to an API version.
- **Agent's role:** checked the API shape against Anthropic's docs and the installed Req 0.7 retry API before writing the adapter, then tested every error kind.
- **Commits:** `a1c8109`
- **Looking back:** Same; Req and a 190-line adapter (plus a 100-line stream parser) beat an unofficial SDK. With more time I'd add a circuit breaker so a burst of 529s goes straight to the fallback instead of every call waiting out its retries.

### D9. One LiveView plan page; agent work with start_async, outages on a switch

- **When:** day 2 · **Area:** interface
- **Context:** three minutes of video for five capabilities, and failure handling must be shown, not claimed.
- **Options considered:** a wizard (profile → gap → path pages); one plan page with everything; an API plus a thin client.
- **Choice:** one plan page (skills, goal, gap, path with next step, "what changed", agent activity), a profile form, a one-click demo profile, and a JSON API with the same operations. Agent work runs with `start_async/3`; an outage switch drives `Waypoint.LLM.Faults`; the activity log updates live over PubSub.
- **Why:** everything the judges need on one screen, and any failure shown on demand in seconds. Trade-off: a dense page; the step list scrolls inside its panel.
- **Agent's role:** built the views and tests, then checked the pages in headless Chrome; that review moved the gap above the path and found D10.
- **Commits:** `88b2946`
- **Looking back:** Same. The outage switch is global (`:persistent_term`), so it affects every open tab: fine for a demo, per-session in production.

### D10. Make the offline fallback good enough to demo

- **When:** day 2 · **Area:** agent feature / data
- **Context:** with no API key, an Elixir goal matched the Node.js backend template offline: "backend" tied, and Elixir and Phoenix aren't in the Proxify graph.
- **Options considered:** accept a weak fallback; call a second LLM provider; improve the matcher and the catalog.
- **Choice:** the catalog declares extra skills (Elixir, Phoenix, Rust), seeded as custom so they're never passed off as Proxify's, plus an Elixir/Phoenix template. Templates need a keyword hit, then score double per skill of theirs the goal names.
- **Why:** a fallback that picks the wrong stack fails the judges' test while technically "working". Trade-off: the catalog carries skills beyond the given graph, clearly marked custom.
- **Agent's role:** found the problem in its own screenshot, proposed the fix, added regression tests ("go deeper into SQL" must not pull in a whole role).
- **Commits:** `88b2946`
- **Looking back:** Same; without it the fallback picked the wrong stack. The end-to-end run also caught a fallback overwriting an earlier AI interpretation; it now keeps the AI answer (`fc70131`).

### D11. Schema property order is part of the prompt

- **When:** day 2 · **Area:** agent feature / resilience
- **Context:** the first live run with a real key: goal interpretation worked, but step tailoring fell back with "no usable step". Replaying the request showed about half the answers were schema-valid stubs, `{"body": "", "exercise": "", "id": 163, "title": ""}`.
- **Options considered:** retry on invalid output; raise effort; stronger prompt wording; drop the server-side fallback beta; fix the schema.
- **Choice:** measure each before changing anything. Effort `medium` and "never leave a field empty" both failed 5/5. The fallback beta made no difference (5/8 vs 4/8 usable). The cause: small Elixir maps encode keys alphabetically, so the schema asked for `body` before `id`. Sent in the intended order (`id, title, body, exercise`) it was 10/10, then 8/8 through the app. `Waypoint.LLM.Schema` now builds schemas as `Jason.OrderedObject`s with every field declared once, in order.
- **Why:** the order fields are generated in is the order the model thinks in; an answer that must start with prose before naming its subject degenerates. A retry would have hidden a ~50% failure rate behind doubled latency. Trade-off: the schema DSL is a tiny module to maintain.
- **Agent's role:** found the stub in the activity log, replayed the request in small A/B batches, and rejected its own first two hypotheses (effort, fallback beta) on the numbers before finding the ordering cause.
- **Commits:** `288f4a5`
- **Looking back:** Same, and the most surprising finding of the build. The next time structured output comes back thin, schema order is the first thing I'd check.

### D12. Stream responses to detect stalls, not to show partial text

- **When:** day 2 · **Area:** agent feature / resilience
- **Context:** a live goal interpretation waited out the whole 45 s receive timeout before Req's retry succeeded in 13 s: 59 s for a call that normally takes 7.
- **Options considered:** a shorter whole-response timeout (cuts off slow but healthy answers, tailoring takes ~14 s); leave it (the deterministic path is already on screen); stream and time out on silence.
- **Choice:** stream every call. Finch's receive timeout applies per chunk, so `idle_timeout: 15_000` catches a dead connection, while the 90 s agent deadline bounds the whole call. `Waypoint.LLM.Anthropic.Stream` folds the events back into one message, so parsing is unchanged. Errors sent mid-stream inside an HTTP 200 (`overloaded_error`) are mapped and retried like a 529; after a server-side fallback, the text after the hand-over block is read first.
- **Why:** measured before choosing the number: first byte in 1.5–1.9 s and gaps under 300 ms across 6 live calls, so 15 s of silence is never a healthy answer. Trade-off: an SSE parser to own (doctested, plus tests for chunk splits, mid-stream errors and fallback blocks).
- **Agent's role:** spotted the 45 s timeout in the server log, measured the chunk gaps, checked Finch's timeout semantics and the documented fallback streaming behaviour before writing the parser; a first measurement script lost the opening chunk (`update_private/4` puts the default without applying the function), caught before it reached the adapter.
- **Commits:** `2650425`
- **Looking back:** Same. A hand-written SSE parser was the price of turning 45 s hangs into a 15 s retry, and it is small and tested.

### D13. Extension: a coach that argues, proposes, and never edits on its own

- **When:** day 2 · **Area:** agent feature / extension
- **Context:** extensions break ties, and "argue about the order" is the natural thing to do with a generated path. A chat that edits the plan directly would bypass the planner and be hard to trust.
- **Options considered:** free-form chat with no effect on the plan; let the model rewrite the step list; a chat whose answer carries typed proposals from a fixed set, applied by the developer.
- **Choice:** `Waypoint.Agent.Coach` returns a reply plus up to three `Coach.Change`s (focus, unfocus, set_skill_level, add_to_goal, remove_from_goal, set_target). Each maps onto an existing context function, so applying one rebuilds the path as a new version with a "what changed" summary. "Focus" is new planner support: a focused skill's steps and everything they depend on rank first, prerequisites still before. Offline, `Coach.Offline` reads the same intents from keywords. The prompt carries the gaps, the next 15 steps with minutes, pace and ETA, and the last six turns.
- **Why:** the model can do what rules can't (push back on "Phoenix before Elixir", ask before changing on a question), while the planner stays the only thing that orders steps. Trade-off: the conversation lives in the page, not the database; reloading starts a new one.
- **Agent's role:** built it test-first against Mox, then ran live conversations: it fixed the coach claiming "Done" before anything was applied, and added time to the prompt after a "how long?" answer came back in steps instead of hours. It also found a D10 edit that had silently not applied (custom skills invisible to the offline matcher), now covered by `Graph.mentioned/2` tests.
- **Commits:** `acee175`
- **Looking back:** Same. The conversation lives in the LiveView, so a reload clears it; with more time I'd store turns per profile.

### D14. Extension: pace against a target date, not against a past rate

- **When:** day 2 · **Area:** progress check / extension
- **Context:** "what if I miss a week?" needs a reference point. The first version compared finished work with weeks-since-start × weekly time; its own test showed the flaw: raising the weekly time to catch up raised what you "should" have done, so catching up made you further behind.
- **Options considered:** store the rate history; reset the baseline on every change; compare the live finish estimate with a target date.
- **Choice:** profiles get `target_finish_on`, adopted from the first non-empty plan's estimate (editable). `Waypoint.Paths.Pace` compares the estimate with it: late (more than a week), on track, or ahead (more than two weeks). Late offers "keep the date" (the weekly time that finishes by then, rounded up to 15 minutes) or "move the date". The coach's prompt carries the verdict.
- **Why:** nothing is judged retroactively; a missed week, an added skill or a dropped one simply moves the estimate, which is exactly the "what happens if the path changes" question. Trade-off: no history of past rates.
- **Agent's role:** built the rate-based version first; the LiveView test for "catch up" failed, the agent traced it to the design rather than the test and replaced it before committing.
- **Commits:** `0fbb145`
- **Looking back:** Same, after throwing away the rate-based version. Missing: a history of target dates, so "how often did I move it?" has no answer yet.

## Anything else

Known limitations, mostly shortcuts for the five-day window:

- **No accounts.** One user per browser; any profile is reachable by its URL or API id.
- **Catalog reach.** About a dozen goal templates. Other goals depend on Claude; offline they get a keyword match only, and skills relate through families, not inference (MySQL doesn't imply SQL).
- **Estimates are heuristics.** Step minutes come from catalog effort and level, not from measured completion times.
- **Coach memory.** The conversation isn't stored; the coach sees the last six turns of the open page.
- **Cost control.** Opening a profile with stale requirements calls Claude twice (interpretation, tailoring). Tailored text survives rebuilds for the same step, but there is no cache across profiles.

What I'd build next: accounts, PostgreSQL, a stored coach history, and a small eval set for goal interpretation, so prompt and schema changes are measured instead of eyeballed.

The demo video is a scripted recording of the app against live Claude, narrated by a local text-to-speech voice (Kokoro); `demo/video/` has the scripts and how to rerun them. The only edit speeds up waits for Claude, labelled on screen. Scripting it found three coach bugs, fixed in `a0af928` and `b0939f5`: the input kept the sent text, messages had the wrong DOM ids, and new replies landed below the fold.

Session logs are in `.worklog/sessions/`, produced by `.worklog/scrub_sessions.py`. Home paths, emails, account and doc IDs, request IDs, the GitHub handle and personal details are replaced by placeholders (`~`, `<email>`, `<account-id>`, `<doc-id>`, `<name>`, `<redacted>` and similar); the script stops if any known term, a foreign email or an API key survives. The API key was only ever passed on the command line from a file, never printed.
