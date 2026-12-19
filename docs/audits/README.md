# Audits

An audit is an outside report on Shadetree: a QA pass, a UX, accessibility or performance
review, a security review. It never becomes issues directly. It's **triaged against `main`**,
and what still holds becomes **specs**. Issues are then generated from those specs by
`script/plan/sync_issues`, like every other spec. The one exception is a defect, where the app
doesn't do what its spec says: it's filed as a bug (step 7).

```
Report ──▶ Triage (docs/audits/) ──▶ Specs + requirements ──▶ Owner merges the PR ──▶ sync_issues ──▶ Issues
                                 └─▶ Bugs, filed after the merge
```

[`314-triage.md`](314-triage.md) is the worked example: 64 findings, 12 already fixed, the rest
grouped into PLT-14 to PLT-22 under [01-platform](../plans/01-platform.md) R23–R28. It predates
this guide, so where they differ (status names, markers), follow this guide.

## Security findings

The repository is public. A finding that's still true and could be exploited is never written
in the triage, a spec or an issue. Report it through **Security → Report a vulnerability**
(see [CONTRIBUTING.md](../../CONTRIBUTING.md)), and give its row only the status
`Handled privately`, with no detail and `—` for the spec. Fixed security findings can be
recorded normally once the fix is deployed.

## 1. Triage against `main`

Check every finding yourself. The report may be old, from another environment, or wrong.

- Run the app (`bin/dev`) with the dev seeds. Check as `owner@example.com`, and as
  `tech@example.com` where roles matter. Use the password in [AGENTS.md](../../AGENTS.md#commands).
- Look at 1280 px and 360 px. 360 px is the narrowest width every page must work at.
- Use the bars in [the vision](../plans/00-vision.md) for accessibility and performance
  findings: WCAG 2.1 AA on client pages, and keyboard and screen-reader use on staff pages;
  300 ms p95 server render, and Lighthouse mobile ≥ 90 on client pages. Record the tool and the
  measured value as evidence.
- Split compound findings into lettered items (1a, 1b, …). Give a finding of your own the next
  free letter in its group (8e), or the next number if it fits no group, and start its text with `New:`.
- Give each item one status and its evidence: a file and line at the commit you checked, or
  what you saw, on which screen and as which role.

| Status | Means |
| --- | --- |
| `Fixed (#PR)` | Already fixed on `main`. |
| `Fixed (not reproducible)` | It was already right; say what you checked. Counts as Fixed. |
| `Still true` | Holds as written. Add `(suggestion)` when it's an idea rather than a defect. |
| `Partly true` | Some of it holds, or it holds somewhere else; say which part. |
| `Conflicts with a decision` | Asks for what the owner already decided against; cite the decision. |
| `Handled privately` | A security finding; see above. |

## 2. Check what's already decided and specified

Before planning a change, look for a decision that covers it, in this order:
1. the specs' **Decisions** sections;
2. the domain's requirements (`docs/plans/NN-<domain>.md`) and its Decisions table;
3. [ADRs](../adr/);
4. the owner's comments on the related issues, for example #274.

Then:
- **A recorded decision covers it:** don't plan a change. Mark the row
  `Conflicts with a decision` and cite where the decision is. Add an open question only if the
  finding is a good reason to reopen it.
- **An open spec covers it:** add acceptance criteria to that spec. `sync_issues` updates its
  issue.
- **The covering spec has shipped (issue closed):** write a new spec that lists it in
  `depends_on`. A closed issue isn't reopened, so criteria added to it would go unseen.
- **A real defect:** a bug, not a spec (step 7).

## 3. Group what's still true into specs

Each spec is one shippable outcome that takes one PR or a few.

- **System-wide over per-page.** The same friction on several screens is one spec, not one per page.
- **Foundations first.** Tokens, layout, navigation and shared components come before page
  polish. Record the order in `depends_on`. A spec can only depend on specs in its own milestone
  or an earlier one.
- **Quick wins on their own.** Keep low-risk copy and visual fixes apart from changes to
  workflows, state or the backend, so they can ship first.
- **Neither tiny nor sprawling.** No one-line specs. No spec spanning unrelated areas.

## 4. Write the specs and requirements

Follow [the rules for writing specs](../README.md#rules-for-writing-specs), starting each one
from [`specs/_template.md`](../specs/_template.md).

- **Domain and ID:** the domain whose screens or behavior change, with findings spanning
  domains going to `platform`. The ID is that prefix with the next free two-digit number. Check
  `docs/specs/<domain>/`.
- **Milestone:** ask the owner in the PR (step 6). Until then, use the milestone of the work
  being fixed.
- **Requirements:** link each spec to requirements. When none fits, add the next `R` number to
  the domain's plan, under a heading naming the audit (`### Design system (admin audit #314)`).
  Add the spec to the plan's **Specifications** table too; lint checks it.
- **Content:**
  - 30–60 lines, 100 at most.
  - Outcomes, not implementation: no class, table, gem or file names. Evidence stays in the triage.
  - The Summary links the triage file.
  - Acceptance criteria a user can observe. Cover empty, error and 360 px states, plus role
    rules and the cross-tenant check where data is involved.
  - **Out of scope** for what a reader might assume is included.

## 5. Leave product decisions to the owner

Where a finding needs the owner to choose, such as which action is primary, what something is
called, or whether a behavior should change at all, write it in the spec's **Open questions**
and don't answer it. Mark it **(blocking)** if work can't start without the answer.

In the triage's Spec column, write the spec with `(question)`. Once the owner answers:
1. move the answer into the spec's **Decisions** as "… (owner, YYYY-MM-DD)";
2. remove the question;
3. change the marker to `(decision)`.

A spec that changes how screens look gets mockups in [`docs/mockups/`](../mockups/README.md)
before it's built. That happens in a separate mockup PR when the spec is picked up, not in the
triage PR. List these specs in the PR body. The owner approves each mockup PR before it merges.

## 6. Open the PR

1. **Write `docs/audits/<issue-or-name>-triage.md`:**
   - an intro naming the report, its date and environment, the commit you checked against,
     how you checked (widths, roles, tools), and the specs it produced;
   - the status key;
   - a **Summary** table of counts by status;
   - a **Findings** table with columns `# | Finding | Status | Evidence | Spec`, using `—` where
     no spec is needed.
2. **Run `script/plan/lint`**, then
   `script/plan/sync_issues --dry-run | grep -v '] link '`.
   - Dry-run lists every dependency link as new, which is why the grep drops those lines.
   - Expect one `create` line per new spec and one `update` line per changed spec.
   - An `update` for a spec you didn't touch is drift from an earlier merge. List it in the PR
     body; don't fix it here.
3. **Open one PR** with the triage file, the new and changed specs, and the requirement
   changes. It's docs only, so the code PR size guideline doesn't apply. The PR body lists:
   - the specs in dependency order;
   - which ones need mockups;
   - the milestone question;
   - any drift found in item 2;
   - the open questions for the owner, grouped by spec.
4. **Get it an [independent review](../../AGENTS.md#independent-review)** and address the findings.

## 7. After the owner merges it

1. Run `script/plan/sync_issues`, or ask the owner to. Don't run it before the merge: the
   issues link to the specs on `main`, and those links would break.
2. **File each bug with `gh api` (REST):**
   - labels `bug` and `area:<domain>`, never `spec`;
   - name the triage row, linking the file on `main` (for example "314-triage.md, row 8c");
   - name the spec it breaks, if there is one.

   Then put the issue number in that row's Spec column.

## Handing a report to an agent

> Triage the attached report following `docs/audits/README.md`, with `docs/audits/314-triage.md`
> as the example. Check every finding against `main` yourself, plan nothing a recorded decision
> rules out, and report exploitable security findings privately, not in the repo. Put every
> product choice in Open questions without answering it. Don't run `sync_issues` for real, or
> file bugs, until I've merged the PR.
