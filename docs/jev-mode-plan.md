# Skyfall: Jev Mode + UI/UX Plan

## What Jev actually is

Jev (TypeSafe) is **not an LLM**. It is a *System One* decision model:

- You send one `state` (text / JSON / image) and a map of **typed questions**.
- It answers each question with a typed value plus probabilities/confidence.
- Question types: **Choice**, **Score**, **Noul** (yes/no probability), **Box** (bounding box, needs an image).
- Every question in a request is evaluated **in parallel**. Adding questions barely changes latency.
- Limits: 64k context per request / 32k per question (262k with the long-context danger header).
- It cannot write plans, prose, or text to type. That is the LLM's job.

Docs: <https://docs.typesafe.ai/concepts/system-one>, </primitives>, </patterns/fan-out>, </confidence>

### Consequence for Skyfall

Jev can never "write a plan". The correct architecture is:

> **The main LLM is the supervisor/planner. Jev is a fast, autonomous *executor* subagent.**
> The LLM writes a **goal contract** (goal + success condition + text values + budget), and Jev
> drives the phone on its own, step by step, until the contract is met or it hands back.

## Current state (v1.0.0+19)

- `Jev.navigate()` asks Jev one question: "tap which control?" for a **single** `target` label.
- The main LLM must call `navigate` once per step, then verify each step itself.
- Cost per step: 1 main-LLM round trip (~1.5–6 s) **plus** 1 Jev call (~0.2–0.8 s), serialized.
- A 12-step task ≈ 12 × 4 s ≈ **45–60 s**, and the LLM burns tokens on every tap.
- Jev screenshot/box support exists but is only used for one-shot locating.

## Target architecture

```
User goal
   │
   ▼
Supervisor (main LLM)  ── writes a goal contract ──▶  Jev Runner (subagent)
   │  jev_goal(goal, done_when, text, max_steps)          │
   │                                                      ├─ observe (frame + UI dump in parallel)
   │                                                      ├─ ONE fan-out request:
   │                                                      │    done? · safe? · next action? ·
   │                                                      │    needs text? · target visible? · box?
   │                                                      ├─ execute 1 safe action (validated tap)
   │                                                      ├─ settle for layout, repeat
   │                                                      └─ outcome: done | blocked | needs_text |
   │                                                                   stuck | budget | interrupted
   ▼
Supervisor verifies the outcome (1 call), then done / re-plan / confirm
```

### Why this is much faster

| | Today | Jev Runner |
|---|---|---|
| LLM calls per step | 1 | 0 |
| Jev calls per step | 1 | 1 (all questions batched) |
| Wall time per step | ~1.5–6 s | ~0.5–1.2 s |
| 12-step task | ~45–60 s | ~10–15 s |
| Tokens | every tap | one contract + one verification |

Parallelism comes from three places:

1. **Fan-out** — one request asks every question (actor + verifier + safety + box) at once.
2. **Parallel observation** — `capture_frame` and `dump_ui` are awaited together, not serially.
3. **Read-only scout lanes** — a `read_only: true` subagent can run on the foreground display
   while the input lane works on the background display (no input conflict by construction).

### Safety model (unchanged guarantees)

- Jev never types free text. The supervisor supplies `text` slots; Jev only picks *which* slot.
- Local gates before input: locked screen, system/permission packages, password fields,
  and a sensitive-text scan (pay / transfer / delete account / uninstall / grant / allow).
- Per-action confidence thresholds; below threshold → scroll/wait/ask instead of tapping.
- Budget, layout-hash loop detection, repeat-action guard, oscillation guard.
- Anything sensitive returns `blocked` so the **supervisor** can `confirm` / `request_takeover`.
  Jev can never self-authorize.
- Scheduled runs still require the background display and still never touch the foreground.

### Goal contract (tool surface)

```json
{"action":"jev_goal",
 "goal":"Open Clock, open the Alarm tab, tap the add button",
 "done_when":"The alarm editor is open",
 "text":{"label":"gym"},
 "max_steps":8,
 "app":"com.android.deskclock",
 "read_only":false}
```

## Work plan

### 1. Jev API layer (`lib/services/jev.dart`)

- Typed question builders (`choice`, `noul`, `score`, `box`) and a generic `ask(state, questions)`.
- Typed answer reader with `probability(option)` / `confidence` helpers and risk tiers.
- Keep `navigate()` for Assistant mode (one-control delegation) so existing behaviour is stable.
- `JevConfig`: `mode` (off / assistant / runner), `maxSteps`, `minConfidence`, images, OpenRouter.
  Null-safe decode for older saved configs; legacy `enabled` maps to a mode.

### 2. Jev Runner (`lib/services/jev_agent.dart`)

- `JevGoal` contract + `JevOutcome`.
- Observe → plan questions → act → settle loop with:
  - batched `done`, `safe`, `needs_text`, `next`, `target_visible`, `target_box`
  - action validation through `ScreenTargets.resolve` (stale-target recheck)
  - focus-verified typing from supervisor-supplied text slots
  - budgets, loop/repeat/oscillation detection, sensitive-screen gates
  - progress callbacks for the UI and overlay (`Jev deciding…`, `Jev 3/8 · tapping Alarm`)
- Read-only mode: observe + answer, never taps.

### 3. Supervisor integration (`lib/services/openai_agent.dart`)

- New `jev_goal` tool in Runner mode; keep `navigate` in Assistant mode.
- Supervisor prompt: plan once, delegate multi-step navigation, verify the outcome.
- Emit runner steps into `TaskRun.steps` and record subagent stats
  (`jevGoal`, `jevSteps`, `jevBudget`, `jevConfidence`).
- Respect pause / stop / steer mid-lane; return `interrupted` and re-plan.

### 4. UI/UX

The app currently has no place to *use* the assistant: tasks only exist in the Android overlay.

- **New Activity tab** (Setup · Activity · Models · Memory)
  - composer with send, live task card, pause/resume/stop/confirm actions
  - live Jev subagent card: goal, step budget bar, last decision + confidence
  - recent tasks with outcomes; empty state with real examples
  - tab badge while a task is running
- **Jev screen redesign**
  - mode selector (Off / Assistant / Runner) with plain-language trade-offs
  - step budget + confidence sliders, privacy note (what is sent), test connection
  - keep the `API Format` section and the TypeSafe / OpenRouter switch
- **Models tab**: one "Speed" section that explains Main model (plans) vs Jev (acts).
- **Setup**: readiness headline gains a *View task* affordance while running.
- **Polish**: consistent empty states, live-region announcements, 48dp targets, no overflow at
  320 dp / 1.45 text scale.

### 5. CI (GitHub Actions)

- `ci.yml` — `flutter analyze` + `flutter test` on every push/PR.
- `build.yml` — debug APK on PRs, release APK on `main` + tags, artifacts uploaded,
  GitHub Release assets on tags. Flutter 3.50.3 (Dart 3.14.3, matches `pubspec.yaml`).
- Caches: Flutter SDK, pub, Gradle, and `android/app/pocket` voice/model downloads.
- `dependabot.yml` for pub + actions.

### 6. Verification

- Unit/widget tests for the runner (done / budget / blocked / typing / read-only / supervisor
  round-trip), plus the existing 9 suites kept green.
- CI is the build surface (`flutter test`, `flutter build apk`), since the repo has no
  Android SDK locally.

## Delivered in this branch

- **Jev Runner subagent** (`lib/services/jev_agent.dart`): goal contracts, one
  fan-out request per step, validated actions, typing from supplied slots,
  budgets, loop detection, safety gates, read-only scout lanes.
- **Supervisor integration**: `jev_goal` tool, outcome verification, live
  subagent progress in the overlay and app.
- **Jev config**: Off / Assistant / Runner, step budget, minimum certainty,
  image toggle, null-safe decoding for older saved settings.
- **Input & focus fix**: a new `input` tool that focuses an editable control,
  waits for the keyboard, types and optionally submits in one turn; `type` with
  an `id` now takes the same path. Focus is resolved by field key, including
  apps that briefly report more than one focused field.
- **Scroll before search**: the supervisor prompt now tells the model to scroll
  and browse before opening an app search box, and the Jev actor gets the same
  instruction.
- **Reasoning effort**: per-model selector (`Auto`, `Minimal`, `Low`, `Medium`,
  `High`) sent as `reasoning_effort`, with an automatic retry for endpoints that
  reject optional parameters.
- **Activity tab**: chat-style composer, live task card, Jev subagent card with
  progress and certainty, pause/resume/stop/approve, recent tasks, and a running
  badge on the tab.
- **CI**: analyze + test workflow, APK build workflow with artifacts and tagged
  releases, Dependabot for pub and actions.
