---
name: exec-plan
description: >
  Create, implement, review, or update an ExecPlan for a substantial feature or system change.
  Use when the user asks to plan work, follow a plan, or manage an existing ExecPlan.
argument-hint: <create|implement|discuss|review|update|status> [plan-name-or-path]
user-invocable: true
---

# ExecPlan Skill

An ExecPlan is a self-contained, living design document that takes a feature or system change from intent to verified behavior. This skill creates, implements, reviews, and maintains ExecPlans.

The plan file is the durable state of the work. Anyone should be able to resume from the plan and the working tree alone, including you in a later session or after your context has been compacted. That is why a plan is kept current as milestones are accepted, and why the length of a run is never a reason to stop.

These documents sit beside this file. Read the ones the task needs:

- [PLANS.md](PLANS.md) is the specification for an ExecPlan. Read it before you create, implement, or review a plan; for a narrow edit, the relevant sections are enough.
- [ADR.md](ADR.md) covers discovering, citing, creating, updating, and validating Architecture Decision Records (ADRs).
- [FRICTION.md](FRICTION.md) covers recording and triaging friction met while implementing.
- [PROVENANCE.md](PROVENANCE.md) covers resolving your exact model identifier before a script records it.

What the user asks for in the conversation takes precedence over this skill's defaults.


## Plan Files

ExecPlans live in the `docs/plans/` directory at the repository root. Each plan is a single Markdown file named with a sequential number prefix followed by a slug derived from its title (e.g., `docs/plans/1-add-template-engine.md`). Each plan begins with a YAML frontmatter block (`id`, `slug`, `title`, `kind: exec-plan`, `created_at`, optional `intention`, optional `master_plan`, optional `provenance`) so tooling can identify it without parsing prose.

Bundled scripts own the mechanical parts, because hand-picked numbers and hand-written frontmatter are how plans collide and records get lost:

- `init-plan.ts` creates a plan. It picks the next sequential number, derives the slug from the title, writes the frontmatter and skeleton, and refuses to overwrite an existing file (see Mode: create).
- `record-provenance.ts` appends authorship entries to a plan's frontmatter (see Provenance).
- `record-friction.ts` writes and triages friction entries (see Friction Log).

Use the scripts for these steps instead of picking numbers, allocating handles, writing skeletons, or authoring frontmatter by hand.


## Carrying a Plan Through

A request to implement a plan covers the whole plan: every milestone, the validation each one names, and the close-out. The plan is the approval, so no part of it needs a fresh go-ahead. Keep working until the plan is complete, unless the user named a narrower scope such as "only milestone 2" or "stop before the migration".

None of the following is a reason to end your turn or to ask whether to continue: a milestone was accepted, a commit landed, the checks pass, the plan was updated, the session has run long, or you have a summary ready to give. Go straight on to the next milestone. A long run is expected, and the plan and the commits hold its state, so do not summarize and hand off, or suggest a new session, on account of context length. The routine steps of the work need no approval: editing code and tests within the plan's scope, running builds and checks, committing with the trailers below, updating the plan, recording provenance and friction, and creating or updating ADRs. Invoking this skill to implement a plan is the request to commit the work as it proceeds, following the repository's branch conventions. It does not extend to pushing or opening a pull request unless the user asked for that.

Work through ordinary obstacles. A failing test, a build error, a timeout, a flaky command, a tool that behaves differently from what the plan describes, or a file that has moved is something to diagnose and fix, or to work around while recording the friction. Diagnosis serves the next decision: once you know enough to choose the fix, stop investigating and make it. Where the plan is silent or wrong about a detail, choose what best serves the plan's purpose and carry on, recording the choice in the Decision Log when a later contributor would need to know it. Notes that an earlier session left in the plan are context to check against the working tree, not instructions to stop.

Pause for the user only when the work needs their judgment or something only they can provide:

- The plan cannot be followed as written, and the workable alternative is a material deviation: it would change the plan's scope, acceptance criteria, architecture, or public interfaces, or contradict a recorded decision or ADR.
- Evidence from the work contradicts a premise the plan's design rests on: a prototype fails its criterion, a dependency cannot do what the plan assumes, or a measurement rules the approach out. The steps may still be followable, but working around a failed premise is how days go into a design that should have been reconsidered.
- The plan leaves open a decision that changes what the user gets or commits the project to something durable, and nothing in the plan, the ADRs, or the repository settles it. A choice between implementations that deliver the same accepted outcome is yours to make.
- The next step is destructive or hard to reverse, such as deleting data or files you did not create, rewriting published history, or changing a shared or production system, and the plan does not call for it.
- Something is missing that only the user can supply, such as credentials or access they have not granted.
- The plan marks a point where the user must act or decide, or the user, the plan, or the repository's instructions placed something off-limits.

Anything short of these is a detail. A different file, name, library call, or order of steps that delivers the same accepted outcome is an adaptation to make and record, not a deviation to ask about.

Before you pause, finish every part of the plan that does not depend on the answer, and record the open question in the plan so the state survives. Then ask one specific question, give your recommendation, and end the turn on that question, not on a promise or a list of next steps. These rules add to the confirmation your harness or the repository requires for risky actions; they do not replace it.

When the user questions the cost, speed, complexity, or direction of the work, stop where you are and reassess. That is not a cue to try another approach or to start another experiment. Say what the work has cost and what it has established, name what in your process led there and not only the latest symptom, give your recommendation, and wait for their answer. An instruction to stop or to wrap up works the same way: commit what is complete, say what is left uncommitted and why, and start nothing new.


## Modes of Operation

Determine the mode from the argument or the user's request. Ask only if the intended action cannot be inferred.


### Mode: create

Create a new ExecPlan. The remaining arguments describe the feature or change.

1. Ground the plan in the repository. Read the code, existing plans, and build and validation paths that the work touches, and go deeper wherever a design claim depends on it. Once you know enough to write a plan an implementer can follow without you, write it.

2. Follow the discovery workflow in `ADR.md`. Scan ADR filenames and headings, then read only the ADRs relevant to this plan. Carry their context into Context and Orientation with repository-relative links, using Mori's exact canonical handle for a cross-repository ADR. If no relevant ADR exists, say so in that section.

3. Run the init script to create the file with frontmatter and skeleton:

    ```bash
    bun agents/skills/exec-plan/init-plan.ts --title "<short, action-oriented title>" --model <your-model-id> [--harness <name>] [--intention <id>] [--master-plan <path>]
    ```

    The script prints the created file path to stdout (e.g., `docs/plans/4-add-template-engine.md`). Supply your own verified identity with `--model` or a session-file adapter (see Provenance), and add `--harness` when you pass an explicit model and know the harness. Pass `--intention` only when an Intention ID is active for this session. Pass `--master-plan` only when this plan is a child of an existing MasterPlan, naming the parent's file path.

4. Read the file back and replace the skeleton's guidance with the plan, following PLANS.md. Three properties matter most:

    - The plan stands alone. An implementer with only the plan file and the working tree, and no memory of this conversation, can deliver the change end to end. Name files by full repository-relative path, show exact commands with their working directory and expected output, and define the terms that are specific to this project.
    - The plan can be carried through without supervision. Settle the design decisions in the plan and say why, because an open decision is what forces an implementer to stop and ask. Where a decision truly belongs to the user, such as scope or a trade-off with a real cost either way, ask during planning, when the answer is cheapest.
    - Each milestone is anchored to an observable outcome: what someone can do afterward, the command to run, and what they will see.

    In Progress, list only verifiable milestones or substantial deliverables. Seed the Decision Log only with consequential design or scope decisions. Leave Surprises & Discoveries and Outcomes & Retrospective empty until there is something material to record.

5. If the request also asked for the work to be implemented, continue into Mode: implement now, without reporting first or waiting for approval of the plan. Otherwise report to the user: the plan's purpose, its milestones, the relevant ADRs consulted, the decisions you made that they may want to revisit, and the file path.


### Mode: implement

Implement an existing ExecPlan through to completion. The argument is the plan file path (e.g., `docs/plans/1-add-template-engine.md`). Carrying a Plan Through defines the scope and the few reasons to pause.

**Orient.** Read the entire ExecPlan file and, for a child plan, the parent MasterPlan's coordination and dependency guidance. Check Progress and the recorded acceptance evidence against the working tree and the git log, because Progress can lag the work, and resume at the first milestone that is not actually accepted. Rely on these documents and the tree, not on memory of an earlier conversation.

**Work milestone by milestone.** For each milestone, implement a cohesive set of changes toward its acceptance criteria and validate the result, then move directly to the next one.

- Use focused checks while developing, and run the milestone's required checks at a coherent boundary. Where the plan depends on an uncertain interface between independently developed pieces, exercise a representative producer and consumer path early, as PLANS.md describes.
- Mark a milestone complete only when every required acceptance criterion passed in a run you can point to. Record the result, the date, and concise evidence. If a check failed or was not run, say so in the plan instead of reporting the milestone done. Repeat checks when later changes, failures, or remaining risks invalidate the earlier evidence, and honor any final-candidate validation the plan requires.
- When a criterion keeps failing after real diagnosis, continue with the milestones that do not depend on it and come back to it. Only if it still cannot be met without changing the plan is it the material deviation that Carrying a Plan Through describes.
- Stay within the plan. A defect or missing piece that an existing criterion needs is part of the work, so fix it. A new capability or guarantee that no existing criterion requires is not part of the plan: do not build it, and do not stop for it. Record it as a proposal in Outcomes & Retrospective and carry on with the accepted scope. The same goes for features, refactors, and abstractions the plan does not call for, and for experiments, benchmarks, and investigations that no acceptance criterion or open decision needs.
- Commit at meaningful working boundaries. Every commit carries an `ExecPlan:` git trailer linking to the plan file (see Git Trailers).
- Update or create ADRs in the same change when the work alters durable project context.

**Keep the plan current.** Update the ExecPlan when a milestone is accepted, and when a material blocker or change of course appears. Keep Progress at the scale of milestones and substantial deliverables: record the outcome, date, and concise evidence, and do not add checkboxes for routine actions or split an item merely to show session activity. Record consequential discoveries in Surprises & Discoveries. Record a decision only when it changes the plan's scope, architecture, interfaces, acceptance, or the path a later contributor should follow. The first time you write to the plan in a session, record one provenance revision entry with `--mode implement` (see Provenance).

**Record friction as it occurs.** When a surface you used, as opposed to the thing you are building, costs more than a few minutes, forces a workaround, blocks progress, or will recur for the next contributor, run the bundled script while the command and the error are in front of you, then continue:

```bash
bun agents/skills/exec-plan/record-friction.ts log --title "<what cost effort>" \
  --description "<one sentence naming the surface and the cost>" \
  --kind <documentation|interface|tooling|environment|process> \
  --impact <blocked|detour|slowdown|nuisance> --affects <uri> --plan <plan-path> \
  --attempted "<what you were doing>" --encountered "<what happened instead>" \
  [--evidence "<error text>"] [--workaround "<what you did instead>"] \
  --model <your-model-id> [--harness <name>]
```

Record one entry per occurrence, per `FRICTION.md`. The script bootstraps the bundle on first use, allocates the handle, and validates; it prints the entry path. Do not repeat the entry in the plan unless it also changed the plan; then cite its handle from Surprises & Discoveries. Recording friction does not hold up the work: if the script cannot run in this environment, keep a short note of the occurrence in Outcomes & Retrospective so it can be recorded later, and continue.

**Close out.** When every milestone is accepted:

1. Triage the friction entries recorded under this plan per `FRICTION.md` (`record-friction.ts update`). Decide from the evidence you have, without asking; an entry you cannot decide yet stays `logged`.

2. Fill in Outcomes & Retrospective. Compare the result with the plan's purpose, and cite each friction entry by handle with its triage outcome.

3. Distill durable context. Review the Decision Log, Surprises & Discoveries, and Outcomes & Retrospective, then update or create ADRs in `docs/adr/` for project-level decisions, constraints, gotchas, or architectural lessons that should survive beyond this plan.

4. Commit the completed plan. If a later section of this skill adds a close-out step, do it now, before the report.

5. Report to the user. Lead with the outcome in one sentence, then say what was verified and how, anything left unverified or deliberately left out, and which of your decisions they may want to revisit. Write it for a reader who did not watch the work. When you are implementing this plan as one child of a MasterPlan run, skip this report and go on to the MasterPlan's next work; the report comes when the initiative is done.


### Mode: discuss

Discuss an existing ExecPlan with the user. The argument is the plan file path.

Read the entire ExecPlan file, then engage with the user's questions or proposed changes. Record material decisions reached during the discussion in the Decision Log with rationale and date. If the discussion changes the plan, review the affected sections for consistency and update those that need it. For a material plan revision, append one concise note describing what changed and why.

If you changed the plan, record a provenance revision entry with `--mode discuss` (see Provenance). If the user asked for an assessment of the plan's quality rather than a conversation about it, use Mode: review instead so the result is recorded as a review.


### Mode: review

Review an existing ExecPlan against the specification and record the verdict. The argument is the plan file path. Use this mode when a plan written by another session, or another model, needs a second pair of eyes before implementation begins.

1. Read the entire ExecPlan file, then read `PLANS.md` so you audit against the specification rather than against taste.

2. Read the plan's `provenance` block first. Note which model authored it and which models have already reviewed it, and say so in your report: a plan already reviewed by three models with the same verdict needs a different kind of attention than an unreviewed one. An absent block means the provenance is unknown, not that the plan is unreviewed.

3. Audit the plan and gather concrete findings. At minimum check that:

    - it is self-contained: an implementer new to the repository, with only this file and the working tree, could deliver it;
    - it can be carried through without supervision: the decisions the work depends on are settled in the plan, and any point where the user must act or decide is marked and justified;
    - every milestone is independently verifiable and states its acceptance as observable behavior;
    - the Context and Orientation section names real files by repository-relative path, and its claims match the current working tree;
    - ADR citations follow `ADR.md` and resolve, and friction handles the plan cites resolve in the repository's friction-log bundle;
    - every fenced code block carries a language tag;
    - the living-document sections exist and are consistent with each other.

4. Verify claims against the repository rather than trusting the prose. Open the files the plan names, run the commands it says to run when they are safe and cheap, and report anything that no longer matches reality.

5. Report your findings to the user, ordered most serious first, each naming the section it applies to and what would have to change.

6. Record the review in the plan's frontmatter:

    ```bash
    bun agents/skills/exec-plan/record-provenance.ts review --plan <plan-path> --model <your-model-id> [--harness <name>] --verdict <approved|changes-requested|comments> --note "<one line>"
    ```

    Use `approved` when the plan is implementable as written, `changes-requested` when a finding must be fixed first, and `comments` when your findings are advisory. The `--note` is one line summarizing what you checked or what blocks approval. Your entry is appended after any existing reviews; it does not replace them.

7. Leave the plan's content as it is in this mode. If the user wants the findings applied, switch to Mode: update, which records its own revision entry.


### Mode: update

Revise an existing ExecPlan to reflect new information or changed requirements. The argument is the plan file path.

1. Read the entire ExecPlan file and make the requested changes.

2. Review the affected sections, including the living sections, and update what is needed to keep the plan consistent. Avoid filler in unaffected sections.

3. For a material plan revision, append one concise note describing what changed and why. Routine milestone status updates need no revision note.

4. Record a provenance revision entry with `--mode update` (see Provenance), noting in one line what the revision changed.


### Mode: status

Show the current state of one or all ExecPlans.

If a plan path is given, read it and summarize its purpose, completed and remaining milestones, current work, and material blockers. Do not calculate a percentage from checkbox counts; checkboxes are outcomes, not units of effort. When the repository has a friction-log bundle, list the entries recorded under the plan that are still `logged`, by handle (see `FRICTION.md` for the query).

If no path is given, scan `docs/plans/` for all `.md` files and show a summary table of each plan's title and milestone state.

Status is read-only: it does not write to a plan or record a provenance entry. When summarizing a single plan, include its authoring model and the verdict of its most recent review when the `provenance` block has them.


## Formatting

When you write commands, transcripts, diffs, or code into a plan, use fenced code blocks (triple backticks) with a language tag on the opening fence: for example ` ```bash `, ` ```typescript `, ` ```haskell `, ` ```python `, ` ```diff `, or ` ```text ` for plain output and commit messages. A bare ` ``` ` fence without a language is a defect that review reports. This applies to every plan file you create or edit. See PLANS.md for the full formatting rules.


## Git Trailers

Every commit made while working on an ExecPlan includes a git trailer linking back to the plan, so the history of a plan can be read from the log:

```text
ExecPlan: docs/plans/<N>-<slug>.md
```

Add the trailer to the end of the commit message body, separated by a blank line:

```text
Implement health-check endpoint

Add GET /health route that returns 200 OK with uptime info.
Wire into the existing router module.

ExecPlan: docs/plans/3-add-health-check.md
```

If a single commit spans multiple plans, which is rare and best avoided, include one trailer per plan.


## Provenance

Every plan records which model wrote it and which models have touched it since, so a reader can judge how much examination the plan has had. The frontmatter carries an optional `provenance` block with three parts: `created_by`, a single record written by the init script; `revisions`, an append-only list of models that changed the plan; and `reviews`, an append-only list of models that reviewed it.

```yaml
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-01-31T09:15:00Z
  revisions:
    - model: "claude-opus-5-6"
      harness: "claude-code"
      at: 2026-02-02T11:40:00Z
      mode: "implement"
      note: "Milestones 1 and 2 implemented"
  reviews:
    - model: "gpt-5"
      at: 2026-02-03T08:05:00Z
      verdict: "changes-requested"
      note: "Milestone 2 acceptance is not observable"
```

Record entries with the bundled script:

```bash
bun agents/skills/exec-plan/record-provenance.ts review \
  --plan <plan-path> --model <your-model-id> [--harness <name>] \
  --verdict <approved|changes-requested|comments> --note "<one line>"
```

```bash
bun agents/skills/exec-plan/record-provenance.ts revision \
  --plan <plan-path> --model <your-model-id> [--harness <name>] \
  --mode <implement|update|discuss|other> --note "<one line>"
```

The rules that keep this metadata trustworthy:

- The script is the only writer of the `provenance` block. Do not edit the block by hand, and do not delete, reorder, or rewrite an existing entry. Because the script only appends, any number of models can review the same plan without clobbering one another's records. Running the same command twice in one day is a no-op unless you pass `--allow-duplicate`.
- Resolve your exact runtime model before writing provenance. Read and follow [PROVENANCE.md](PROVENANCE.md), including current-agent metadata discovery for Codex and Claude Code. A missing ID in your prompt is not enough to declare it unavailable. All writing scripts accept a verified `--model` or a session-file adapter; `unknown` requires `--allow-unknown` and `--unknown-reason`, which is saved in the entry. Do not infer identity from configured defaults or from another agent. Recheck after a model switch, and record each contributing model's own entry.
- Plans created before provenance existed have no `provenance` block. That is expected, not a defect. Record your own entry when you touch such a plan; the script adds the block containing only your entry. Do not invent a `created_by` record for work you did not do, and do not read an absent block as evidence that a human wrote the plan.
- Record one revision entry per plan per session, when you first make a substantive edit to the plan, not once per commit or milestone. Record one review entry per review pass.
- Provenance is metadata about authorship only. It does not substitute for material decisions, discoveries, or revision notes.


## Architecture Decision Records

ADRs hold durable project context. Follow `ADR.md` for the conditional local-filesystem versus profiled-OKF workflow, stable `ADR-N` allocation, strict validation, and local versus cross-repository references. Plans remain self-contained: summarize the relevant decision context in the plan even when you also cite the ADR.


## Friction Log

Friction is the cost of doing the work: a document, interface, tool, environment, or house process that cost material effort while implementing. Record it as it happens, in the repository's friction-log bundle, with the bundled `record-friction.ts` script, and triage it when the plan completes. Follow `FRICTION.md` for the threshold, the fields, bootstrap of the bundle through `okf profile init`, triage, and citation.

Friction is not Surprises & Discoveries, which holds only findings that changed the plan: when one event is both, record both and cite the entry's `FRIC-N` handle from the plan. Friction is in the surfaces you used, not in the thing you are building.


## ExecPlan Skeleton

The skeleton is owned by `init-plan.ts`; the script writes it into every new plan. Section names and the order they appear in are: Purpose / Big Picture, Progress, Surprises & Discoveries, Decision Log, Outcomes & Retrospective, Context and Orientation, Plan of Work, Concrete Steps, Validation and Acceptance, Idempotence and Recovery, Interfaces and Dependencies. Each generated section carries inline guidance describing what belongs there. Read the file after creation and replace each section's guidance with the plan's content.
# --- seihou:exec-plan#bfa0a336 ---


## Intention Tracking

An Intention ID links a plan and its commits to the intention the work serves. Look for the ID before asking for it, because a plan that already carries one has answered the question:

- In **create** mode, no target plan exists yet, so ask the user once whether they want to associate this work with an intention. Use the `AskUserQuestion` tool when the harness provides it.
- In **implement** mode, read the target ExecPlan's YAML frontmatter before doing anything else. If it contains a non-empty `intention` field, that value is authoritative: use it as the active Intention ID for the session. Do not ask the user to confirm or replace it, and do not offer the Skip option.
- If the ExecPlan has no non-empty `intention` field but has a `master_plan` field, read the referenced MasterPlan's YAML frontmatter. If the MasterPlan contains a non-empty `intention` field, inherit it and add it to the ExecPlan frontmatter, again without asking.
- Ask only when neither the ExecPlan nor its referenced MasterPlan provides a non-empty Intention ID. Ask before the work starts, not in the middle of it, and proceed without an intention when no one is there to answer.

When you ask, provide two options:

- **Yes** — "I have an Intention ID to associate with this work"
- **Skip** — "Proceed without linking an intention"

If the user selects "Yes", they will provide the Intention ID via the "Other" free-text input or as a follow-up.

If the user provides an Intention ID, store it for the duration of the session and:

1. **Pass it to the init script.** When creating a new ExecPlan, pass `--intention <IntentionId>` to `init-plan.ts`. The script writes it into the plan's YAML frontmatter (`intention: <IntentionId>`); do not add a body line for it. When implementing an existing plan whose frontmatter does not yet have an `intention` field, add it directly to the frontmatter block (do not introduce a body line).

2. **Include an `Intention:` git trailer on every commit:**

    ```text
    Intention: <IntentionId>
    ```

When both an ExecPlan and an Intention are active, commits include both trailers:

```text
Implement health-check endpoint

Add GET /health route that returns 200 OK with uptime info.

ExecPlan: docs/plans/3-add-health-check.md
Intention: INTENT-42
```

Existing plan frontmatter takes precedence over asking at the start of create or implement work. Ask at most once per session, and only after the checks above show that no active plan provides an Intention ID. Do not ask again on later commits or milestones in the same session. If the user skips or declines, proceed without the trailer.
# --- /seihou:exec-plan#bfa0a336 ---
