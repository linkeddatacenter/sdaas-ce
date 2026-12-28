# Module review: `driver` (post-fix)

## Scope and revision

- Reviewed the complete current [`modules/driver`](../modules/driver) module (140
  lines), its working-tree changes, concrete drivers, direct callers, and the
  applicable unit tests.
- Branch: `dev/4.3.0`; short commit: `c7820e7`.
- The reviewed working-tree changes are limited to `modules/driver` and
  `tests/unit/driverTest.bats`. The `.planning` reports and plans are untracked.
- This refreshes the earlier pre-fix review and rechecks D1, D2, and D3 against
  the current source. No separate user notes were present in the earlier report.
- This review changed only this report; it did not change source code or tests.

## Verdict

The implementation is good enough for the requested D1-D3 fix. No new regression
or blocking correctness/security defect was reproduced in that scope. All three
prior findings are fixed and have regression coverage. The remaining limitations
below are either outside the approved change scope or coverage caveats, not
reasons to reject this fix.

## Prior findings rechecked

### D1 — Fixed: graph names are validated as complete SPARQL-safe IRI references

[`sd_driver_load`, lines 100-113](../modules/driver#L100-L113) now uses an anchored
regular expression at line 108. It retains the five existing lowercase schemes,
requires at least one character after the scheme colon, and rejects `<`, `>`,
`"`, `{`, `}`, `|`, `^`, backslash, backtick, ASCII controls, and whitespace.
`sd_validate` supplies the ERROR diagnostic and `|| return 3` preserves the public
status. Validation remains before indirect loader dispatch.

Regression coverage in
[`tests/unit/driverTest.bats`, lines 251-346](../tests/unit/driverTest.bats#L251-L346)
checks the exact original injection payload, each required delimiter class,
`not-a-graph`, empty scheme suffixes, and unchanged valid arguments. The isolated
public-path test starts `httpFixture.pl` on loopback with `STORE_TYPE=w3c`:

- the D1 payload returned status `3`, logged ERROR, and captured zero HTTP
  requests;
- the valid URN control returned `0`, captured exactly one request, and its body
  matched only the intended `INSERT DATA` graph load.

No request was sent to shared `kb`.

### D2 — Fixed: lazy W3C initialization respects dynamic scope and handles failure

[`sd_driver_validate`, lines 22-41](../modules/driver#L22-L41) now assigns the
validated indirect variable name with `printf -v`, so an empty visible caller
local is updated and an unset variable falls back to a global. Lines 26-36
preserve the caller's `errexit` state while capturing assignment failure; lines
37-40 log ERROR and return before module inclusion or driver invocation.
Validation dispatch at lines 57-63 uses the resolved `_sd_driver`, not an empty
reread.

The regression helper in
[`tests/unit/driverTest.bats`, lines 61-110](../tests/unit/driverTest.bats#L61-L110)
stubs all six W3C entry points and records operations and arguments. For
`validate`, `update`, `query`, `load`, `size`, and `erase`, a fresh empty local
`TEST_TYPE` became `w3c`, status was `0`, and the expected W3C calls and arguments
were exact. No `sd__*` or `command not found` diagnostic occurred. Separate tests
cover global fallback and read-only assignment failure.

A focused read-only probe returned `readonly-status=1 continued`; no concrete W3C
validation function ran. The WARNING is still emitted before the assignment
failure ERROR, which is consistent with entering the fallback branch.

### D3 — Fixed: self-dispatch and missing validation contracts fail cleanly

[`sd_driver_validate`, lines 43-46](../modules/driver#L43-L46) explicitly rejects
`driver` before inclusion. After successful inclusion,
[lines 57-63](../modules/driver#L57-L63) require `sd_${_sd_driver}_validate` with
`declare -F` before invoking it.

The child-shell tests at
[`tests/unit/driverTest.bats`, lines 403-458](../tests/unit/driverTest.bats#L403-L458)
show that direct validation and the update wrapper return status `1`, not `124`
or `0`, print `continued`, and identify the invalid driver. `TEST_TYPE=core`
returns cleanly without `command not found`. `testdriver` and W3C controls return
`0`.

A separate local custom-driver override was also exercised with the current
workspace `driver` copied into the temporary module home. It printed
`custom-validate:TEST` and `custom-update:TEST`; validation and update both
succeeded, so valid local overrides are not restricted.

## Residual limitations and non-blocking observations

1. **Only the validation entry point has an existence contract.** This is a
   pre-existing limitation outside the requested D3 change, which explicitly
   kept operation-wrapper dispatch unchanged. A temporary custom driver with
   only `sd_validateonly_validate` produced `validate-status=0`, followed by
   `sd_validateonly_update: command not found` and `update-status=127` from
   [`sd_driver_update`, line 78](../modules/driver#L78). If a complete driver
   contract is desired later, check each selected operation function before
   invocation and add missing-operation regression tests. This is not a
   regression introduced by the current fix.
2. **The `errexit` guard is intentionally non-obvious.** Lines 26-36 temporarily
   disable `errexit` because a failed `printf -v` assignment to a read-only
   variable can otherwise terminate a `set -e` shell before its status is
   handled. The guard is behaviorally justified by the read-only Bats probe. A
   short source comment would help prevent a future cleanup from removing it.
3. **Graph validation is a safety check, not a complete IRI semantic parser.**
   That matches the fix plan. It deliberately allows percent-encoded octets and
   non-ASCII IRI characters without validating percent-encoding syntax or host
   semantics. The security property required here is that raw `IRIREF`
   delimiters and whitespace cannot escape into additional SPARQL text.

## Verification

All Compose commands used the already-running `cli` service; no image build was
started. The container reported GNU Bash 5.3.9 and Bats 1.13.0. By default
`$HOME/modules` resolved to `/workspace/modules`, so Bats and public dispatch
loaded the working-tree module. The installed `/opt/sdaas/driver` differed from
the modified workspace copy, as expected for an uncommitted fix; temporary-HOME
probes copied the workspace module explicitly when testing that module.

| Command or probe | Result |
| --- | --- |
| `bash -n modules/driver` | Passed, status `0`. |
| `shellcheck --shell=bash --format=gcc modules/driver` | Only pre-existing SC2236 at line 1; status `1` because a diagnostic was emitted. |
| `docker compose exec -T cli bats tests/unit/driverTest.bats tests/unit/sparqlTest.bats tests/unit/storeTest.bats tests/unit/w3cTest.bats tests/unit/coreTest.bats` | All 98 tests passed: 24 driver tests plus 74 caller/core tests. |
| `docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && TEST="http://example.org/sparql" && TEST_TYPE=testdriver && sd driver validate TEST'` | Printed `TEST`, status `0`. |
| Local custom-driver validate/update probe | Passed and preserved custom-driver dispatch. |
| Read-only scoped-type probe | Returned nonzero promptly, logged ERROR, printed `continued`, and did not invoke W3C validation. |
| Validate-only custom-driver probe | Confirmed the residual missing-operation status `127`; this is outside the requested validation-contract fix. |
| `git diff --check` | Empty before this report was written. |

No functional or system suite was run. Those suites use shared `kb`; this review
used unit tests, temporary module homes, stubs, and the loopback HTTP fixture
instead.

## Coverage gaps

- The loopback fixture captures HTTP requests but does not execute SPARQL on a
  real store. Rejection before HTTP is proven; store-side parser acceptance is
  intentionally not part of this fix.
- Only repository `w3c` and `testdriver`, plus temporary focused custom drivers,
  were exercised. Third-party driver contracts remain an integration concern.
- Ordinary string-valued configuration variables were tested. Exotic Bash
  variable attributes such as integer/case-conversion attributes or namerefs were
  not part of the supported configuration probes.
- Live store-backed update, query, load, size, and erase behavior was not
  exercised; caller suites used stubs and loopback HTTP.
