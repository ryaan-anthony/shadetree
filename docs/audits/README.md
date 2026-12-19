# Audits

An audit is an outside report on Shadetree: a QA pass, a UX or accessibility review, a security
or performance review. It never becomes issues directly. It's **triaged against `main`**, and
what still holds becomes **specs**. Issues are then generated from the specs by
`script/plan/sync_issues`, the same way as for every other spec.

```
Report ──▶ Triage (docs/audits/) ──▶ Specs + requirements ──▶ Owner approves the PR ──▶ sync_issues ──▶ Issues
```

[`314-triage.md`](314-triage.md) is the worked example: 64 findings, 12 already fixed, the rest
grouped into PLT-14 to PLT-22 under [01-platform](../plans/01-platform.md) R23–R28.

## 1. Triage against `main`

Check every finding yourself, in the code and the dev seeds, in a browser at 1280 and 390 px.
The report may be old, from another environment, or wrong.

- Split compound findings into lettered items (1a, 1b, …). Number your own new findings
  after the report's, and mark them **New**.
- Give each item one status, with evidence: a file and line at a named commit, or what you saw
  on which screen.

| Status | Means |
| --- | --- |
| **Fixed** | Already fixed on `main`; name the PR. |
| **Not reproducible** | The markup or behavior was already right; say what you checked. |
| **Still true** | Holds as written. |
| **Partly true** | Some of it holds, or it holds somewhere else; say which part. |
| **Conflicts with a decision** | It asks for something the owner already decided against; cite the decision. |

## 2. Check what's already decided and specified

Before planning any change, read the domain's requirements (`docs/plans/NN-<domain>.md`,
especially **Decisions**) and the specs that already cover the area.

- A finding that goes against a recorded decision isn't planned as a change. Its row says so,
  and it becomes an open question only if it's worth reopening.
- A finding an existing spec covers is added to that spec, as acceptance criteria or a
  follow-up, rather than given a new spec.
- A real defect, where the app doesn't do what its spec says, is a **bug**, not a spec (see
  step 6).

## 3. Group what's still true into specs

Each spec is one shippable outcome that takes one PR or a few.

- **System-wide over per-page.** The same friction on several screens is one spec, not one per page.
- **Foundations first.** Tokens, layout, navigation and shared components come before page
  polish. Record the order in `depends_on`.
- **Quick wins on their own.** Keep low-risk copy and visual fixes apart from changes to
  workflows, state or the backend, so they can ship first.
- **Neither tiny nor sprawling.** No one-line specs. No spec spanning unrelated areas.

## 4. Write the specs and requirements

Follow [the rules for writing specs](../README.md#rules-for-writing-specs) and
[`specs/_template.md`](../specs/_template.md):

- 30–60 lines, 100 at most.
- Outcomes, not implementation: no class, table, gem or file names. Evidence stays in the triage.
- Link each spec to requirements. When none fits, add one to the domain's plan, under a
  heading naming the audit (for example `### Design system (admin audit #314)`).
- Acceptance criteria a user can observe, including empty, error and mobile states, and role
  rules where data is involved.
- **Out of scope** for what a reader might assume is included.

## 5. Don't make product decisions

Where a finding needs a choice from the owner, such as which action is primary, what something
is called, or whether a behavior should change at all, write it in the spec's **Open questions**
and leave it open. Mark it **(blocking)** if work can't start without the answer. Mark it
`(question)` in the triage's Spec column, or `(decision)` once the owner has answered it.

A spec that changes how screens look starts with a mockup in [`docs/mockups/`](../mockups/README.md).
Mockup PRs aren't merged until the owner approves them.

## 6. Finish

1. Write `docs/audits/<issue-or-name>-triage.md`:
   - an intro naming the report, its date and environment, and the commit you checked against;
   - the status key;
   - a **Summary** table of counts by status;
   - a **Findings** table with columns `# | Finding | Status | Evidence | Spec`, using `—` for
     items that need no spec.
2. Run `script/plan/lint`, then `script/plan/sync_issues --dry-run` and check that it shows
   exactly the issues you expect. Pipe it through `tail` for a large batch.
3. Open **one** PR with the triage file, new and changed specs, and requirement changes. Its
   body lists the specs in dependency order, which ones need a mockup first, and the open
   questions for the owner, grouped by spec. Then get it an
   [independent review](../../AGENTS.md#independent-review).
4. After the owner approves and merges it, run `script/plan/sync_issues` for real.
5. File each bug separately with `gh api` (REST), with the `bug` and `area:<domain>` labels,
   a link to its triage row, and the spec it breaks.

## Handing a report to an agent

> Triage the attached report following `docs/audits/README.md`, with `docs/audits/314-triage.md`
> as the example. Check every finding against `main` yourself, and plan nothing a recorded
> decision rules out. Put every product choice in Open questions. Don't pick an answer, and
> don't run `sync_issues` for real until I've approved the PR.
