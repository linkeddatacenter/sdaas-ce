---
name: sdaas-module-review
description: Perform a deep code review of one SDaaS-CE Bash module. Use when asked to review a named module, trace its callers and tests, and publish prioritized findings with fix hints and regression checks in .planning.
---

# Review an SDaaS-CE module

Take one module argument, e.g. `$sdaas-module-review sparql` or
`$sdaas-module-review modules/w3c`. From the repository root, match the name
exactly against regular source files directly under `modules/`. Strip only
the optional `modules/` prefix. If the argument is missing, ambiguous or
invalid, list the available names and ask for one before writing anything.

Write the review in English to `.planning/REVIEW_MODULE_<NAME>.md`, using
the uppercase basename (`w3c` becomes `REVIEW_MODULE_W3C.md`). Limit edits
to that report unless the user requests implementation. Check `git status`
first. When refreshing an existing report, preserve user notes and recheck
prior findings against the current source.

## Trace the behavior

Record the branch, short commit and relevant working-tree differences.
Read the complete module with line numbers. Use the architecture and
development guides from `AGENTS.md` to locate the entry point, configuration,
callers, dependencies and applicable Bats suites.

Trace public commands through `sd MODULE FUNCTION`, `sd_include`, and the
selected driver where applicable. Search for direct helper calls as well.
Dynamic dispatch can hide callers from a literal function-name search.
Check what the tests actually assert, including the status after Bats `run`.

Follow data and exit status across module boundaries. Select cases relevant
to the target, such as option precedence, quoting and globbing, indirect
variables and Bash local scope, cached overrides, pipeline failures, or
partial and retried transfers. Identify which module owns the defect and
how it affects the reviewed path.

## Verify the findings

Run `bash -n "modules/$module"` and, when available,
`shellcheck --shell=bash --format=gcc "modules/$module"` with `module` set
to the validated basename. Check lint diagnostics against actual behavior.

Use the smallest relevant Compose Bats suite. These commands exercise
`view` through both Bats and the public CLI.

```bash
docker compose run --build --no-deps --rm -T cli bats tests/unit/viewTest.bats
docker compose run --no-deps --rm -T cli -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view version'
```

Adapt both commands to the target. Where a matching unit file is absent,
use tests of the callers and focused probes. Noninteractive Bash needs the
explicit source above. Verify which copy runs when it matters. The image
installs core under `$SDAAS_INSTALL_DIR`, while `sd_include` prefers
`$HOME/modules` on the mounted workspace.

Reproduce significant findings with a passing control and a failing case.
Record exact inputs, stdout, stderr, status and relevant side effects.
Check whether a diagnostic on stderr still leaves a successful status.
Distinguish a missing argument from a supplied name that cannot be found.
Use a child shell for `exit` and keep cache or state transitions in one
shell. Separate Bats `run` calls isolate state. Use temporary fixtures,
`testdriver`, or a loopback HTTP stub to isolate writes and retries.
Store-backed suites can erase data, so use a disposable store for them.
Check proposed fixes with temporary overrides when practical.

## Publish the review

- Lead with scope, revision and the most consequential behavior. Order
  findings by impact and likelihood. Prioritize data loss, wrong results
  and silent success over cosmetic issues.
- For each finding, link the responsible source lines relative to the
  report (e.g. `../modules/view#L71`). Explain the trigger, observed versus
  expected behavior, consequence, focused fix and a regression check with
  a clear pass condition. Distinguish reproduced outcomes, source-based
  conclusions and unresolved assumptions. Report the outcome of any
  temporary fix tested.
- Include verification commands, environment details that affect results,
  test outcomes and gaps with reasons. If no defects are supported, say so
  and describe remaining coverage gaps.
- Check the rendered Markdown structure, link targets, line numbers and
  examples against the checkout. Review the final diff and untracked files.
  Return a link to the report, top findings and verification status.
