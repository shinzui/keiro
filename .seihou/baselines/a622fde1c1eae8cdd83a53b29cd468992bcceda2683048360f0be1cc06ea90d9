---
name: master-plan
description: >
  Create, implement, review, or update a MasterPlan coordinating multiple ExecPlans.
  Use when an initiative needs cross-plan dependencies, shared interfaces, or integration tracking.
argument-hint: <create|implement|status|update|discuss|review> [plan-name-or-path]
user-invocable: true
---

# MasterPlan Skill

A MasterPlan coordinates an initiative that spans several ExecPlans. It owns the decomposition, the dependencies between child plans, the shared interfaces, and each child's status. Child ExecPlans own implementation detail and milestone progress, so keep the MasterPlan focused on coordination.

The MasterPlan and its child plans are the durable state of the initiative. Anyone should be able to resume from those files and the working tree alone, including you in a later session or after your context has been compacted. That is why the registry is kept current as children complete, and why the length of a run is never a reason to stop.

Read the guidance the task needs:

- [MASTERPLAN.md](MASTERPLAN.md) is the specification for a MasterPlan.
- [ExecPlan specification](../exec-plan/PLANS.md) is the specification for child ExecPlans.
- [ExecPlan skill](../exec-plan/SKILL.md) is the implementation protocol for a child plan. Its Carrying a Plan Through section sets the rules this skill extends across plans.
- [ADR workflow](../exec-plan/ADR.md) covers discovering, citing, creating, updating, and validating Architecture Decision Records (ADRs).
- [Friction log workflow](../exec-plan/FRICTION.md) covers recording and triaging friction met while implementing.
- [Runtime model discovery](../exec-plan/PROVENANCE.md) covers resolving your exact model identifier before a script records it.

What the user asks for in the conversation takes precedence over this skill's defaults.


## Plan Files

MasterPlans live in the `docs/masterplans/` directory at the repository root. Each master plan is a single Markdown file named with a sequential number prefix followed by a slug derived from its title (e.g., `docs/masterplans/1-kafka-consumer-pipeline.md`). Each plan begins with a YAML frontmatter block (`id`, `slug`, `title`, `kind: master-plan`, `created_at`, optional `intention`, optional `provenance`) so tooling can identify it without parsing prose.

Bundled scripts own the mechanical parts, because hand-picked numbers and hand-written frontmatter are how plans collide and records get lost:

- `init-masterplan.ts` creates a MasterPlan. It picks the next sequential number, derives the slug from the title, writes the frontmatter and skeleton, and refuses to overwrite an existing file (see Mode: create).
- The exec-plan skill's `init-plan.ts` creates each child ExecPlan in `docs/plans/`, following the standard ExecPlan naming convention. Pass `--master-plan <path-to-this-masterplan>`; the script records the parent in the child's `master_plan` frontmatter field, so no body reference line is needed.
- The exec-plan skill's `record-provenance.ts` appends authorship entries to a MasterPlan or a child plan (see Provenance).

Use the scripts for these steps instead of picking numbers, writing skeletons, or authoring frontmatter by hand.


## Carrying an Initiative Through

A request to implement a MasterPlan covers the whole initiative: every child ExecPlan in dependency order, every integration gate, and the close-out. The MasterPlan is the approval, so no child plan needs a fresh go-ahead. Keep working until the initiative is complete, unless the user named a narrower scope such as one child plan or "stop after EP-2".

Completing a child plan is not a stopping point. Update the registry, close out the child, and start the next eligible child in the same turn. The same holds between the milestones of a child. The exec-plan skill's Carrying a Plan Through applies to every child: the routine steps that need no approval, the ordinary obstacles to work through, the short list of reasons to pause for the user, and what to do when the user questions the cost or direction of the work.

Two things are specific to coordinating several plans:

- Restructuring the decomposition is coordination work, not a reason to pause, as long as every acceptance obligation survives. When implementation shows that a child should be split, merged, or reordered, update the MasterPlan first, cascade the change to the affected children, record it in the Decision Log, and continue. Dropping a child's work without a replacement, or adding, dropping, or weakening an outcome of the initiative, changes its scope, and that is the user's decision.
- A blocked child does not block the initiative. A child is blocked when a hard dependency is unmet or when it has reached one of the exec-plan skill's reasons to pause; difficulty alone is not a block. Continue with other work that is ready in dependency order. The exception is a child that paused because evidence contradicts a premise other children also rest on: those children are blocked with it, whatever the registry says, so continue only with work that does not depend on that premise. Pause only when nothing can proceed, and then name the concrete unmet prerequisite.

Before you pause for any reason, finish everything that does not depend on the answer, including other child plans, and record the open question in the MasterPlan so the state survives. Then ask one specific question, give your recommendation, and end the turn on that question.


## Modes of Operation

Determine the mode from the argument or the user's request. Ask only if the intended action cannot be inferred.


### Mode: create

Create a new MasterPlan and all its child ExecPlans. The remaining arguments describe the initiative.

1. Ground the initiative in the repository. Read the code, existing plans, and validation paths relevant to the proposed work streams, and research more deeply where a dependency or interface claim requires it.

2. Follow `agents/skills/exec-plan/ADR.md`. Scan local ADR filenames and headings, search Mori when cross-repository decisions may apply, and read only relevant records. Carry the context into the MasterPlan and affected child ExecPlans, using repository-relative links locally and exact Mori handles across repositories. If no relevant ADR exists, note that explicitly in the MasterPlan.

3. Identify the natural work streams. Group by functional concern, not by file. Each child plan should produce an independently verifiable behavior; do not split or add plans to meet a target count. Introduce phases only when they clarify ordering or handoffs between plans.

4. For each work stream, determine its purpose and scope (what exists after it is complete that did not exist before), the key files and modules it touches, its dependencies on other work streams (hard, soft, or integration per MASTERPLAN.md), and its integration points with other work streams (shared types, interfaces, files, or configurations). Identify any cross-plan decisions likely to deserve ADR records, especially architecture boundaries, durable integration constraints, shared interface ownership, decomposition rationale that will matter later, and deliberate exclusions. Settle the cross-plan decisions now and say why, because an open decision is what forces an implementer to stop and ask. Where a decision truly belongs to the user, such as scope or a trade-off with a real cost either way, ask during planning, when the answer is cheapest.

5. Run the init script to create the MasterPlan file with frontmatter and skeleton:

    ```bash
    bun agents/skills/master-plan/init-masterplan.ts --title "<initiative title>" --model <your-model-id> [--harness <name>] [--intention <id>]
    ```

    Supply your own verified identity with `--model` or a session-file adapter (see Provenance), and add `--harness` when you pass an explicit model and know the harness. The script prints the created file path to stdout. Read the file back and fill in Vision & Scope, Decomposition Strategy, Dependency Graph, and Integration Points. Set a brief initial Progress snapshot. Record only material decomposition decisions in the Decision Log; leave the other living sections empty until they have meaningful content.

6. Create each child ExecPlan by running the exec-plan skill's init script, passing the parent path:

    ```bash
    bun agents/skills/exec-plan/init-plan.ts --title "<child title>" --master-plan <path-to-this-masterplan> --model <drafting-model-id> [--harness <name>] [--intention <id>]
    ```

    Then read each child file back and flesh it out per `agents/skills/exec-plan/PLANS.md`. Each child plan must:

    - Be fully self-contained: an implementer new to the repository, with only the child plan and the working tree, can deliver it end-to-end.
    - Be executable without supervision: it settles the decisions its work depends on, so it can be carried from its first milestone to its last.
    - Reference other child plans only by file path when describing dependencies or integration points, not by assumed shared context.
    - Include the codebase context and assumptions needed to implement that child plan, even when some context overlaps. Link to checked-in sources rather than copying unrelated research.
    - Include any ADR context relevant to that child plan, by repository-relative path.

7. After creating all documents, fill in the MasterPlan's Exec-Plan Registry with each child plan's number, title, path, dependencies, and initial status (Not Started).

8. If the request also asked for the initiative to be implemented, continue into Mode: implement now, without reporting first or waiting for approval of the plans. Otherwise report to the user: the initiative's purpose, the relevant ADRs consulted, the number of child plans created, a one-line description of each with its dependencies, the decisions you made that they may want to revisit, and all file paths.

Independent child plans may be drafted in parallel by subagents when the harness provides them. Each subagent costs a full context of its own, so this pays off for several substantial children, not for two short ones. Give each drafter the relevant context and integration points, then check the returned plans for consistent interfaces, dependencies, and ownership.


### Mode: implement

Implement the child ExecPlans of an existing MasterPlan through to the completion of the initiative. The first argument is the master plan file path. An optional second argument names one child ExecPlan and narrows the scope to it. Carrying an Initiative Through defines the scope and the few reasons to pause.

**Orient.** Read the entire MasterPlan file. Parse the Exec-Plan Registry and any explicit milestone sequence. Check the relevant children's Progress and acceptance evidence against the working tree, and reconcile stale status before selecting work.

**Select the next work.**

- If the user named a child plan, work within that child. Otherwise, follow the MasterPlan's explicit execution order; when none is specified, take the first eligible unfinished child in registry order.
- Verify hard dependencies at their declared granularity per MASTERPLAN.md. A dependency naming a whole child requires that child to be Complete; a dependency naming a milestone requires that milestone's accepted artifact or behavior. Do not weaken a whole-child dependency to start work early.
- An explicit milestone sequence may switch between unfinished children to verify their integration before expanding implementation. Keep a child's whole-child status In Progress until all its acceptance criteria pass.
- If the selected work is blocked, continue with other ready work in dependency order.

**Implement it.** Update the child plan's status to In Progress in the MasterPlan's Exec-Plan Registry and read the child ExecPlan file. Follow `agents/skills/exec-plan/SKILL.md` (Mode: implement) within the selected child or scheduled milestone, recording friction as it occurs with the child plan's path. Use the MasterPlan's integration points to check uncertain shared behavior with its consumer early. Update the plans when a milestone is accepted or a material change appears, and commit at meaningful working boundaries. Every commit carries both the `MasterPlan:` and `ExecPlan:` git trailers. The first time you write to the child plan or to the MasterPlan in a session, record a provenance revision entry on that file with `--mode implement` (see Provenance). When the MasterPlan scheduled a single milestone, return to selecting the next work once that milestone is accepted.

**Close out the child.** When all the child's acceptance criteria pass:

- Finalize the child plan's living sections per the exec-plan close-out (friction triage, Outcomes & Retrospective, ADR distillation, commit). Its report to the user waits until the initiative is done.
- Update the MasterPlan's Exec-Plan Registry: mark the child plan Complete.
- Update the MasterPlan's brief Progress snapshot for the new registry state and any remaining integration gate. Do not duplicate child milestones as checkboxes.
- Record any cross-plan discoveries in the MasterPlan's Surprises & Discoveries section, especially anything that affects other child plans' assumptions, interfaces, or feasibility.
- When the same surface has cost effort under more than one child, record that in the MasterPlan's Surprises & Discoveries with the `FRIC-N` handles and promote it, per `agents/skills/exec-plan/FRICTION.md`.
- Update or create ADRs in `docs/adr/` for durable cross-plan decisions, architecture boundaries, shared interface ownership, integration constraints, or deliberate exclusions revealed by the child plan.
- Check that the provenance revision entries exist: one on the child ExecPlan for the implementation work, and one on the MasterPlan for the coordination edits. Each is recorded at most once per session, even when several child plans are implemented back to back.

Then select the next work and continue in the same turn. Closing out a child is a registry update, not a handoff. If the user narrowed the scope to this one child, report now instead, in the form the initiative's close-out describes.

**Close out the initiative.** When all child plans and integration gates are complete:

1. Triage any friction entries still `logged` under the initiative, per `agents/skills/exec-plan/FRICTION.md`. Decide from the evidence you have, without asking; an entry you cannot decide yet stays `logged`.

2. Fill in the MasterPlan's Outcomes & Retrospective, comparing the result with the original vision and citing recurring friction by handle.

3. Perform the ADR distillation pass across the MasterPlan and all child ExecPlans. Review Decision Logs, Surprises & Discoveries, and Outcomes & Retrospectives, then promote durable project context into `docs/adr/`.

4. Commit the completed MasterPlan. If a later section of this skill adds a close-out step, do it now, before the report.

5. Report to the user. Lead with the outcome in one sentence, then say what each child delivered and how it was verified, anything left unverified or deliberately left out, and which of your decisions they may want to revisit. Write it for a reader who did not watch the work.


### Mode: status

Show the current state of a MasterPlan and all its child plans.

If a master plan path is given:

1. Read the MasterPlan file. Parse the Exec-Plan Registry.

2. Read child Progress sections as needed to identify current milestones and blockers. Treat the registry as the source of truth for child-plan status.

3. Present a summary: the initiative title, child plans completed / total, remaining integration gates, and a table showing each child plan's number, title, status, current milestone, and any blockers. Do not infer effort percentages from checkbox counts. When the repository has a friction-log bundle, note the entries still `logged` under each child, by handle.

4. Highlight dependency bottlenecks: child plans that are blocked and what they are waiting on. If multiple plans can proceed in parallel, note this.

If no path is given, scan `docs/masterplans/` for all `.md` files and show a summary table of each master plan's title and aggregate progress.

Status is read-only: it does not write to a plan or record a provenance entry. When summarizing a single MasterPlan, include its authoring model and the verdict of its most recent review when the `provenance` block has them.


### Mode: update

Revise an existing MasterPlan to reflect new information, changed requirements, or decomposition adjustments. The argument is the master plan file path.

1. Read the entire MasterPlan file.

2. Make the requested changes. Common update scenarios:

   Adding a child plan: create the new ExecPlan in `docs/plans/`, add it to the Exec-Plan Registry, update the Dependency Graph and Integration Points sections.

   Cancelling a child plan: mark it Cancelled in the registry with a brief reason, update dependencies of plans that depended on it (remove or redirect the dependency), record rationale in the Decision Log.

   Splitting a child plan: create the new replacement plans, mark the original Cancelled with a reference to its replacements, redistribute progress items, update all sections.

   Merging child plans: create the merged plan incorporating content from both originals, mark the originals Cancelled with a reference to the merged plan, update all sections.

   Reordering: update the Dependency Graph and Exec-Plan Registry, propagate changed dependency references to affected child plans.

3. Review affected MasterPlan sections, including the living sections, and update what is needed for consistency. Avoid filler in unaffected sections.

4. Cascade changes to affected child ExecPlans when necessary: update dependency references, integration point descriptions, or context sections that reference changed plans.

5. Update or create ADRs in `docs/adr/` when the revision changes durable project context, especially cross-plan boundaries, shared interfaces, integration constraints, or exclusions.

6. For a material coordination revision, append one concise note describing what changed and why. Routine status updates need no revision note.

7. Record a provenance revision entry with `--mode update` on the MasterPlan (see Provenance), and one on each child ExecPlan you edited in the same pass.


### Mode: discuss

Discuss an existing MasterPlan with the user. The argument is the master plan file path.

1. Read the MasterPlan and the child ExecPlans relevant to the discussion. Read further when a proposed change affects their dependencies or interfaces.

2. Engage with the user's questions or proposed changes. Common discussion topics include decomposition alternatives, dependency ordering, scope of individual child plans, integration concerns, risk assessment, and phase planning.

3. Record material decomposition or coordination decisions in the Decision Log with rationale and date.

4. If a decision reached during discussion changes durable project context, update or create the relevant ADR in `docs/adr/`.

5. If the discussion changes the MasterPlan or child plans, update affected sections and documents so they remain consistent. Add one concise MasterPlan revision note for a material coordination change.

6. If you changed any document, record a provenance revision entry with `--mode discuss` on each file you edited (see Provenance). If the user asked for an assessment of the decomposition's quality rather than a conversation about it, use Mode: review instead so the result is recorded as a review.


### Mode: review

Review an existing MasterPlan and its decomposition, then record the verdict. The argument is the master plan file path. Use this mode when an initiative planned by another session, or another model, needs a second pair of eyes before implementation begins.

1. Read the entire MasterPlan file and every child ExecPlan in the Exec-Plan Registry. Read `MASTERPLAN.md` and `agents/skills/exec-plan/PLANS.md` so you audit against the specifications rather than against taste.

2. Read the `provenance` block of the MasterPlan and of each child plan first. Note which model authored each document and which models have already reviewed it, and say so in your report, including any child plan that no model has reviewed. An absent block means the provenance is unknown, not that the document is unreviewed.

3. Audit the coordination layer, which is what a MasterPlan exists to get right. At minimum check that:

    - the decomposition follows the principles in MASTERPLAN.md without artificial child-plan splits;
    - every registry row names a child file that exists at the stated path;
    - hard dependencies are genuinely blocking rather than a preference for ordering, and the graph has no cycles at the declared plan or milestone granularity;
    - any interleaved sequence respects those prerequisites;
    - every shared artifact touched by more than one child plan appears in Integration Points with a single owning plan;
    - no two child plans define the same type, table, or interface incompatibly;
    - the initiative can be carried through without supervision: cross-plan decisions are settled, and any point where the user must act or decide is marked and justified.

4. Audit each child plan for the properties the MasterPlan promises: self-containment, independent implementability once its hard dependencies are complete, observable acceptance per milestone, and ADR citations that resolve per `agents/skills/exec-plan/ADR.md`.

5. Verify claims against the repository rather than trusting the prose. Open the files the plans name, and report anything that no longer matches the working tree.

6. Report your findings to the user, ordered most serious first, separating findings about the decomposition from findings about individual child plans and naming the file and section each applies to.

7. Record the review in frontmatter, with one entry on the MasterPlan plus one on each child plan you reviewed in depth:

    ```bash
    bun agents/skills/exec-plan/record-provenance.ts review --plan <plan-path> --model <your-model-id> [--harness <name>] --verdict <approved|changes-requested|comments> --note "<one line>"
    ```

    Use `approved` when the decomposition is ready to implement as written, `changes-requested` when a finding must be fixed first, and `comments` when your findings are advisory. Your entries are appended after any existing reviews; they do not replace them.

8. Leave the MasterPlan and its children as they are in this mode. If the user wants the findings applied, switch to Mode: update, which records its own revision entries.


## Formatting

When you write commands, transcripts, diffs, or code into a MasterPlan or any child ExecPlan, use fenced code blocks (triple backticks) with a language tag on the opening fence: for example ` ```bash `, ` ```typescript `, ` ```haskell `, ` ```python `, ` ```diff `, or ` ```text ` for plain output and commit messages. A bare ` ``` ` fence without a language is a defect that review reports. This applies to every plan file you create or edit. See MASTERPLAN.md and the ExecPlan PLANS.md for the full formatting rules.


## Git Trailers

Every commit made while working under a MasterPlan includes a `MasterPlan:` git trailer, so the history of an initiative can be read from the log:

```text
MasterPlan: docs/masterplans/<N>-<slug>.md
```

When implementing a specific child ExecPlan, include both trailers:

```text
Implement consumer group rebalance handling

Add consumer group module with cooperative rebalance protocol.
Wire partition assignment into the existing consumer loop.

MasterPlan: docs/masterplans/1-kafka-consumer-pipeline.md
ExecPlan: docs/plans/3-add-consumer-group.md
```


## Provenance

Every MasterPlan and every child ExecPlan records which model wrote it and which models have touched it since, so a reader can judge how much examination each document has had. The frontmatter carries an optional `provenance` block with three parts: `created_by`, a single record written by the init script; `revisions`, an append-only list of models that changed the plan; and `reviews`, an append-only list of models that reviewed it.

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
      note: "EP-2 completed, registry updated"
  reviews:
    - model: "gpt-5"
      at: 2026-02-03T08:05:00Z
      verdict: "changes-requested"
      note: "EP-3 and EP-4 both define the offset store"
```

Record entries with the script installed by the exec-plan dependency. It works on MasterPlans and ExecPlans alike; pass whichever file the entry belongs to:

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

- The script is the only writer of the `provenance` block. Do not edit the block by hand, and do not delete, reorder, or rewrite an existing entry. Because the script only appends, any number of models can review the same MasterPlan without clobbering one another's records. Running the same command twice in one day is a no-op unless you pass `--allow-duplicate`.
- Resolve your exact runtime model before writing provenance. Read and follow `agents/skills/exec-plan/PROVENANCE.md`, the shared Codex and Claude Code discovery procedure. A missing ID in your prompt is not enough to declare it unavailable. All writing scripts accept a verified `--model` or a session-file adapter; `unknown` requires `--allow-unknown` and `--unknown-reason`, which is saved in the entry. Do not infer identity from configured defaults or from another agent. Recheck after a model switch, and record each contributing model's own entry.
- Plans created before provenance existed have no `provenance` block. That is expected, not a defect. Record your own entry when you touch such a plan; the script adds the block containing only your entry. Do not invent a `created_by` record for work you did not do.
- Provenance follows the file that changed. Implementing a child ExecPlan records a revision on that child; the coordination edits you make to the MasterPlan in the same session record one revision on the MasterPlan. Record each at most once per session.
- When child plans are drafted by parallel agents, each agent records its own `created_by` through the init script. Pass `--model` for the model that actually drafted that child plan, not the model coordinating the initiative.


## Architecture Decision Records

ADRs hold durable project context. Before any ADR discovery, citation, creation, update, or validation, read and follow `agents/skills/exec-plan/ADR.md`, the shared contract installed by the exec-plan dependency.

When creating a MasterPlan, use that guide to inspect the local corpus and any relevant Mori-indexed cross-repository decisions. Read only ADRs relevant to the initiative. Carry their context into the MasterPlan and into any child ExecPlans whose work depends on it; use repository-relative links locally and exact canonical Mori handles across repositories.

When implementing or updating a MasterPlan, update or create ADRs in the same change whenever the initiative changes durable project context. MasterPlans should especially identify cross-plan decisions that deserve ADR records: architecture boundaries, decomposition rationale that will matter later, shared interface ownership, durable integration constraints, and deliberate exclusions.

At completion, distill durable context from the MasterPlan and child ExecPlans: review Decision Logs, Surprises & Discoveries, and Outcomes & Retrospectives, then promote project-level decisions or lessons into `docs/adr/`. Leave task-local execution details in the plans.


## Friction Log

Friction met while implementing a child ExecPlan is recorded as it occurs in the repository's friction-log bundle with `agents/skills/exec-plan/record-friction.ts`, naming the child plan in `--plan`; friction met while doing coordination work on the MasterPlan itself names the MasterPlan. Follow `agents/skills/exec-plan/FRICTION.md`, the shared contract installed by the exec-plan dependency, for the threshold, the fields, bootstrap, triage, and citation.

A MasterPlan sees friction across its children. When a child plan completes, triage the entries recorded under it. When the same surface has cost effort under more than one child, record that in the MasterPlan's Surprises & Discoveries with the handles; recurrence is the strongest case for promoting an entry to a bug report or an improvement request. Child plans cite their own entries in their Outcomes & Retrospective; the MasterPlan's retrospective cites only recurring or initiative-level friction.


## MasterPlan Skeleton

The skeleton is owned by `init-masterplan.ts`; the script writes it into every new MasterPlan. Section names and the order they appear in are: Vision & Scope, Decomposition Strategy, Exec-Plan Registry, Dependency Graph, Integration Points, Progress, Surprises & Discoveries, Decision Log, Outcomes & Retrospective. Each generated section carries inline guidance describing what belongs there. Read the file after creation and replace each section's guidance with the plan's content. The Exec-Plan Registry is a table; populate it once all child ExecPlans have been created so the paths are real.
# --- seihou:master-plan ---



## Intention Tracking

An Intention ID links an initiative, its plans, and their commits to the intention the work serves. Look for the ID before asking for it, because a plan that already carries one has answered the question:

- In **create** mode, no target plan exists yet, so ask the user once whether they want to associate this initiative with an intention. Use the `AskUserQuestion` tool when the harness provides it.
- In **implement** mode, read the target MasterPlan's YAML frontmatter before doing anything else. If it contains a non-empty `intention` field, that value is authoritative: use it as the active Intention ID for the session. Do not ask the user to confirm or replace it, and do not offer the Skip option.
- Every child ExecPlan implemented under that MasterPlan inherits the active Intention ID. If a child lacks the `intention` field, add the inherited ID to its YAML frontmatter. A child that already carries its own `intention` keeps it, and commits for that child use the child's ID. Do not ask again when selecting or switching child plans.
- Ask only when the target MasterPlan has no non-empty Intention ID. Ask before the work starts, not in the middle of it, and proceed without an intention when no one is there to answer.

When you ask, provide two options:

- **Yes** — "I have an Intention ID to associate with this initiative"
- **Skip** — "Proceed without linking an intention"

If the user provides an Intention ID, store it for the duration of the session and:

1. **Pass it to the init scripts.** When creating a new MasterPlan, pass `--intention <IntentionId>` to `init-masterplan.ts`; when creating each child ExecPlan in the same session, pass the same `--intention <IntentionId>` to `init-plan.ts`. Both scripts write it into the plan's YAML frontmatter (`intention: <IntentionId>`); do not add a body line for it. When working with an existing plan whose frontmatter does not yet have an `intention` field, add it directly to the frontmatter block.

2. **Include an `Intention:` git trailer on every commit** alongside the other trailers:

    ```text
    Implement consumer group rebalance handling

    Add consumer group module with cooperative rebalance protocol.

    MasterPlan: docs/masterplans/1-kafka-consumer-pipeline.md
    ExecPlan: docs/plans/3-add-consumer-group.md
    Intention: INTENT-42
    ```

Existing plan frontmatter takes precedence over asking at the start of create or implement work. Ask at most once per session, and only after the checks above show that the active MasterPlan provides no Intention ID. Do not ask again on later operations or child ExecPlans in the same session. If the user skips or declines, proceed without the trailer.
# --- /seihou:master-plan ---
