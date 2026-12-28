# Code review of `modules/testdriver`

Reviewed [the testdriver module](../modules/testdriver) at `c7820e7` on
`dev/4.3.0`, including dynamic dispatch through `sd`, driver selection through
`sd_include`, and the `driver`, `sparql`, and `store` callers and unit tests.
The working tree had no relevant differences when the review started. Line
references below refer to that revision.

The implementation resolved **L1**, **M1**, and the module guard's SC2236
diagnostic. The dedicated tests check the argument bytes, validation status and
stderr, and unguarded ASK and CSV responses. Caller tests verify complete
output and operation-specific dispatch. The four focused suites passed all 58
tests in the existing Compose CLI. The observations below describe the
original review baseline.

**No production-store or data-loss path was found.** This module is a no-op
test double. Its main risk is misleading test behavior: validation writes into
result-bearing stdout, and the default observation helper does not preserve its
arguments. The first issue can turn a natural successful result stub into a
failed SPARQL command; the second can make incorrect argument forwarding look
correct.

## Medium priority — test reliability

### M1. Validation contaminates operation output

[`sd_testdriver_validate`](../modules/testdriver#L10) forwards to the same
[echoing stub](../modules/testdriver#L8) as query, update, load, size, and erase.
Every public driver operation first calls
[`sd_driver_validate`](../modules/driver#L12), and query then sends all stdout
through its [result pipeline](../modules/driver#L59). In contrast, the real
[`sd_w3c_validate`](../modules/w3c#L14) returns successfully without output.

With a dummy endpoint and `STORE_TYPE=testdriver`, the observed public-command
results were:

| Command | Stdout (newlines shown explicitly) | Status |
| --- | --- | --- |
| `sd sparql update` | `STORE\nSTORE\n` | 0 |
| `sd sparql query -o csv` | `STORE\nSTORE text/csv\n` | 0 |
| `sd store size` | `STORE\nSTORE\n` | 0 |
| `sd store erase` | `STORE\nSTORE\n` | 0 |

The extra first line is the validation call, not an operation result. This is
particularly disruptive when a test replaces the common stub with a fixed
SPARQL response. Using `tests/data/ask-true.xml` as the fixture:

```bash
sd_testdriver_stub() { cat "$result_file"; }
output="$(sd_sparql_query -o boolean)"
```

returned **status 4 with empty stdout and stderr**. Validation and query each
wrote an XML document, so the XML parser received concatenated documents; its
diagnostic is suppressed by the
[boolean extraction pipeline](../modules/sparql#L65). The passing control used
the guard already present in the unit tests:

```bash
sd_testdriver_stub() {
    [[ "$#" -eq 2 ]] || return 0
    cat "$result_file"
}
```

It returned status 0 and stdout `true`. Equivalent guards appear in the
[ASK tests](../tests/unit/sparqlTest.bats#L71) and
[CSV tests](../tests/unit/sparqlTest.bats#L111), so a natural response stub
currently has to know whether it is handling validation or query.

There is also a source-based false-positive risk. The shared SID helper checks
only the [first output line](../tests/unit/sparqlTest.bats#L27), and the unusual
ID driver test checks only that output
[contains the ID](../tests/unit/driverTest.bats#L101). Validation alone can
satisfy those assertions even if the subsequent operation emits nothing or the
wrong operation emits the same generic arguments. That dispatch regression was
not injected or reproduced.

**Suppress validation stdout while preserving the stub contract.** A focused
implementation is:

```bash
sd_testdriver_validate() { sd_testdriver_stub "$@" >/dev/null; }
```

This still lets a redefined stub observe the validation call and return a
failure; it leaves stderr and the exit status intact. It only removes bytes
that cannot be valid operation results. A temporary function override using
this implementation changed the unguarded ASK probe to **status 0, stdout
`true`**, and reduced the default query output to `STORE text/csv\n`.

**Add regressions at both module and caller levels.** Require direct validation
to return 0 with empty stdout. Redefine the stub to write stdout and return 37;
require validation to return 37 with empty stdout and unchanged stderr. Repeat
the unguarded ASK and CSV fixtures without an arity guard and require one
correct result. Strengthen caller checks to assert complete operation output or
use operation-specific spies, so validation output alone cannot satisfy them.

## Low priority — argument observation

### L1. Bash `echo` changes or erases the arguments being observed

The default [`sd_testdriver_stub`](../modules/testdriver#L8) uses `echo "$@"`.
Although quoting prevents word splitting and glob expansion, Bash `echo` still
parses leading options and joins all arguments into one display string. The
following isolated calls all returned 0 with empty stderr:

| Input to `sd_testdriver_stub` | Observed stdout bytes, rendered |
| --- | --- |
| `alpha beta` (control) | `alpha beta\n` |
| `-n sentinel` | `sentinel` (the `-n` and final newline disappeared) |
| `-e 'first\nsecond'` | `first\nsecond\n` (an actual embedded newline; `-e` disappeared) |
| `'alpha beta' '' gamma` | `alpha beta  gamma\n` |
| `alpha 'beta ' gamma` | `alpha beta  gamma\n` (identical to the preceding, distinct call) |

Thus the helper cannot reliably record option-like arguments, empty arguments,
or argument boundaries. All six wrappers inherit this behavior. Ordinary
validated driver paths currently restrict store IDs and MIME types, which
limits exposure; direct module calls and tests using the stub as an argument
recorder remain affected. This is a test-observation defect, not a demonstrated
production data-path defect.

**Print arguments as data with a fixed format.** The temporary replacement

```bash
sd_testdriver_stub() { printf '%s\n' "$@"; }
```

preserved `-n` as an argument, did not interpret backslashes, retained empty
arguments, and produced different output for the two final cases above. One
argument per line also retains the existing tests' first-line SID assertions
when combined with M1's silent validation. No-argument behavior remains one
blank line, and `printf` failures propagate through the wrappers.

**Add byte-exact tests** for ordinary arguments, no arguments, `-n`, `-e`, `-E`,
literal backslashes, empty strings, spaces, and the two previously ambiguous
argument vectors. Assert both stdout and status. Keep one existing caller test
to confirm that the revised trace format remains compatible with SID handling.

## Verified behavior and boundaries

- The module guard and all six function definitions loaded successfully through
  both `sd_include testdriver` and public `sd testdriver ...` dispatch.
- A temporary stub returning 37 was called with two query arguments and its
  status propagated unchanged through `sd_testdriver_query`.
- The default update stub ignored a `payload\n` stdin stream and returned 0;
  a consuming `cat` control emitted that payload. This was **not classified as
  a defect** because no contract requires the no-op test double to emulate W3C
  streaming. It remains a fidelity boundary: these tests do not verify request
  bodies, backpressure, HTTP behavior, retries, or store side effects.
- The common default stub also does not identify which operation invoked it.
  Tests that must distinguish update from erase, for example, need
  operation-specific spies rather than identical default stdout.
- Shellcheck reports only SC2236 on the
  [module guard](../modules/testdriver#L1) (`Use -n instead of ! -z`). This is a
  readability diagnostic; no guard malfunction was observed.

## Verification and coverage

The already-running Compose CLI provided Ubuntu 26.04, Bash 5.3.9, and Bats
1.13.0. `HOME` was `/workspace/`; `sd_include` therefore selected
`/workspace/modules/testdriver`. That file was byte-identical to
`/opt/sdaas/testdriver`. No image build was started. Probes used dummy HTTP
names only, and no functional or shared-`kb` tests were run.

```bash
bash -n modules/testdriver
# PASS: status 0

shellcheck --shell=bash --format=gcc modules/testdriver
# Status 1: only SC2236 at line 1, as described above

docker compose exec -T cli bats \
  tests/unit/driverTest.bats \
  tests/unit/sparqlTest.bats \
  tests/unit/storeTest.bats
# PASS: 29/29 tests

docker compose exec -T cli sdaas -c \
  'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd testdriver query STORE text/csv'
# PASS: stdout "STORE text/csv", status 0
```

An initial `docker compose exec -T cli -c ...` probe returned 127 before any
product code ran because `exec` treated `-c` as the executable. The corrected
`sdaas -c` invocation above succeeded; this was a command-harness error, not a
module failure.

A temporary module under `/tmp/opencode` combined the two focused replacements:
silent validation stdout and `printf '%s\n' "$@"`. Running the same three Bats
files with that temporary module selected through an isolated `HOME` passed
**29/29 tests**. The fixture was removed afterward. Separate focused probes
confirmed the corrected ASK result and argument bytes. These results support
the proposed direction, but they do not replace persistent regression tests.

There is no dedicated `testdriverTest.bats`. Existing suites exercise normal
SID forwarding and custom result stubs, but do not assert option-like or empty
arguments, silent validation, operation identity, stdin forwarding, or W3C
protocol behavior. The review therefore supports the two test-double fixes
above, not broader claims about production driver correctness.
