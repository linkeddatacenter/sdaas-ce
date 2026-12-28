---
name: plan-module-fix
description: Turn the required existing review of one SDaaS-CE Bash module into a fix plan in .planning. Use when asked to plan module fixes for a human reader and a coding agent before implementation.
---

# Plan fixes for one SDaaS-CE module

Accept one module name, for example `$plan-module-fix core` or
`$plan-module-fix modules/w3c`. Strip the optional `modules/` prefix and
match the exact basename of a regular file directly under `modules/`.
For missing, ambiguous or invalid input, list the available modules and ask
for one before writing anything.

## Read the mandatory review

From the repository root, set `module` to the validated basename and run
this Bash check. The review uses an underscore before the uppercase name.
The plan uses a hyphen.

```bash
review=".planning/REVIEW_MODULE_${module^^}.md"
plan=".planning/PLAN_FIX_MODULE-${module^^}.md"
if [[ ! -f "$review" || ! -r "$review" ]] || ! grep -q '[^[:space:]]' "$review"; then
    printf 'Required review missing, unreadable or empty: %s\n' "$review" >&2
    exit 1
fi
printf 'Review: %s\nPlan: %s\n' "$review" "$plan"
cat -- "$review"
```

Read the entire review, retrieving any truncated portions. If the check or
read fails, or the document reviews a different module, stop before creating
or changing the plan. Report the expected path and suggest the corresponding
`$sdaas-module-review` invocation. Never generate a substitute review.

## Build the plan

Check the findings against the current module, affected callers and Bats
tests. Use the repository's architecture and development guides for module
boundaries and test commands. Group related findings, preserve their IDs or
titles and order the changes by impact and dependencies. Include findings
from tables as well as headings. Explain any deferrals, resolved findings
or decisions that still need input. If no fixes remain, say so in both
sections and give the agent the checks that confirm this.

Write the plan in English. Start with one short sentence identifying both
audiences, immediately followed by exactly these two headings in this
order. Use the opening below and replace the bracketed guidance with
module-specific content.

```markdown
**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

[In a short paragraph, name the module, describe the problems and proposed
changes in plain language, and explain the expected benefit for users.]

## Detailled description

[Link the source review using its relative filename. Give the coding agent
numbered steps. For each step, cite the finding, identify files and functions,
describe the change and compatibility constraints, and specify a regression
test with an observable pass condition. Finish with the relevant verification
commands and expected results.]
```

Keep all details, including open decisions and verification, inside the two
sections. Use lists or bold labels for subdivisions. Preserve the exact
spelling `Detailled description`.

## Publish

Write only the completed plan to `$plan`, for example
`.planning/PLAN_FIX_MODULE-CORE.md`. When updating a plan, preserve user
notes and decisions. Keep implementation and test execution as future work.
Check the filename, review link, opening sentence, two headings and coverage
of the findings. Return a link to the plan and mention any open decisions.
