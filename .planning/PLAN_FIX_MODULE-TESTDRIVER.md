**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Implementation result

- **L1** is implemented with fixed-format printing. The default stub writes
  one argument per line and writes one blank line when called without arguments.
- **M1** is implemented by discarding validation stdout while forwarding the
  validation arguments, stderr, and exit status. The operation wrappers still
  forward stdout from the common stub.
- The dedicated and caller suites passed all 58 Bats tests in the existing
  Compose CLI. Bash syntax and ShellCheck passed. The dummy-endpoint CSV probe
  printed `STORE`, `text/csv`, and `status=0` on separate lines with empty
  stderr. Verification used no live RDF store.

## Rationale

`testdriver` is the no-op driver behind the unit suites, but its validation
currently adds synthetic bytes to query results and its `echo`-based helper
loses argument information. Replace that helper with fixed-format `printf`,
make only validation stdout silent while preserving overrides and statuses, and
strengthen the affected caller tests. This will make unit tests more trustworthy
and let simple SPARQL response stubs work without special validation guards,
without changing the production W3C driver or store behavior.

## Detailled description

The mandatory [source review](REVIEW_MODULE_TESTDRIVER.md) contains the
reproductions, controls, and temporary-override results. Preserve finding IDs
**L1** and **M1**. Apply the coordinated source changes before expecting the
new regressions to pass; putting the operation SID on its own line allows M1 to
remove validation output without breaking the existing first-line SID checks.

1. **Add focused regression coverage for L1 and M1.** Create
   `tests/unit/testdriverTest.bats`, following the existing unit-test startup
   pattern: source `$SDAAS_INSTALL_DIR/core` with `NO_SPLASH`, set `STORE` to a
   dummy HTTP name and `STORE_TYPE=testdriver`, then load `sparql` and
   `testdriver`. Do not contact a store.
   - For **L1**, exercise [`sd_testdriver_stub`](../modules/testdriver#L8)
     directly with ordinary arguments, no arguments, `-n`, `-e`, `-E`, literal
     backslashes, empty strings, embedded spaces, and the review's two distinct
     vectors that currently produce identical output. Compare stdout byte for
     byte, including final newlines (for example with `od`), and assert status
     and empty stderr. The required new format is one argument per line;
     no arguments must produce exactly one blank line.
   - For **M1**, require the default
     [`sd_testdriver_validate`](../modules/testdriver#L10) to return 0 with
     empty stdout and stderr. Redefine the common stub to write stdout, write a
     marker to stderr, and return 37; validation must suppress only stdout,
     preserve the marker, and return 37. Also check that a non-validation
     wrapper still forwards its arguments and propagates an overridden status.
   - Add a regression using `tests/data/ask-true.xml` with an unguarded
     `sd_testdriver_stub() { cat "$result_file"; }`. Calling
     `sd_sparql_query -o boolean` must emit exactly `true` and return 0, rather
     than returning 4 with empty output. Add the analogous CSV case and require
     exactly one response, with no validation bytes.

2. **Implement L1 first, then M1, in `modules/testdriver` only.**
   - For **L1**, replace `echo "$@"` with `printf '%s\n' "$@"` in
     `sd_testdriver_stub`. Keep the function as the single redefinable
     observation point and keep all six public driver wrappers. Fixed-format
     printing must handle leading dashes and backslashes as data, preserve empty
     arguments, and propagate output failures.
   - For **M1**, change only `sd_testdriver_validate` to invoke
     `sd_testdriver_stub "$@" >/dev/null`. Do not replace it with an unconditional
     `return 0`: custom stubs must still observe validation and control its exit
     status, and stderr must remain visible. Query, update, load, size, and erase
     must retain their stdout forwarding.
   - The intentional compatibility change is the default trace shape: multiple
     arguments now occupy separate lines, and validation contributes no stdout.
     No documented machine-readable `testdriver` output contract exists. The
     review's temporary combined override passed all 29 existing caller tests,
     but the persistent tests in steps 1 and 3 are still required.
   - Resolve the review's nonbehavioral SC2236 note on
     [line 1](../modules/testdriver#L1) by using the equivalent `[[ -n ... ]]`
     guard form. Do not otherwise alter module caching or initialization.

3. **Remove caller workarounds and close the dispatch assertion gap from M1.**
   - In [`tests/unit/sparqlTest.bats`](../tests/unit/sparqlTest.bats#L71), remove
     the validation-only `[[ "$#" -eq 2 ]] || return 0` guards from the ASK,
     test-result, and CSV stub definitions. Leave each fixture and expected
     result unchanged. Their existing assertions must now pass with response
     generation on every stub invocation because validation stdout is discarded.
   - Add focused operation-specific spies in
     [`tests/unit/driverTest.bats`](../tests/unit/driverTest.bats#L66) and
     [`tests/unit/storeTest.bats`](../tests/unit/storeTest.bats#L54). For example,
     make update, query, load, size, and erase emit distinct operation labels,
     then assert the complete stdout and status of each caller. A query test
     must prove that its MIME argument reaches query, and store tests must prove
     that size and erase cannot be swapped without failing.
   - Where the shared SID helpers remain, retain their precedence and unusual-ID
     coverage but add exact full-output assertions for representative update,
     query, graph, size, and erase calls. Any extra validation line, duplicated
     response, missing operation call, or wrong argument list must fail. Avoid a
     broad rewrite of unrelated caller tests.

4. **Keep the documented boundaries and record decisions.**
   - Keep `testdriver` a successful no-op test double. Do not add stdin
     consumption, SPARQL parsing, HTTP retries, network access, or real store
     side effects; the review identified those as emulation limits, not defects
     to fix in this change.
   - Do not add an operation name to the default stub output. Use the targeted
     spies in step 3 to test operation identity without another trace-format
     change.
   - Do not change `modules/driver`, `modules/sparql`, `modules/store`, or
     `modules/w3c`; their role here is limited to caller regression tests.
   - **Open decisions: none.** The proposed one-argument-per-line format and
     silent validation were exercised together by the review's temporary fixture
     with 29/29 passing caller tests. Functional and system suites are not
     needed for this test-only change and must not be used for destructive tests
     on the shared `kb` service.

5. **Run the focused verification without rebuilding the image.** Use the
   already-running Compose CLI service. All syntax checks and Bats tests must
   pass; Shellcheck should emit no diagnostics after the guard cleanup.

   ```bash
   bash -n modules/testdriver
   shellcheck --shell=bash --format=gcc modules/testdriver
   docker compose exec -T cli bats \
     tests/unit/testdriverTest.bats \
     tests/unit/driverTest.bats \
     tests/unit/sparqlTest.bats \
     tests/unit/storeTest.bats
   ```

   Expected results: both syntax/lint commands return 0, and every listed Bats
   test passes. In particular, the unguarded ASK regression returns `true` with
   status 0, validation returns the injected 37 without stdout, and the
   argument-vector tests produce distinct byte-exact output.

   Finish with a dummy-endpoint public CLI probe, not a shared-store test:

   ```bash
   docker compose exec -T cli sdaas -c '
     source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
     STORE="http://dummy.example.org/sparql"
     STORE_TYPE=testdriver
     printf "SELECT * WHERE {}\n" | sd sparql query -o csv
     printf "status=%s\n" "${PIPESTATUS[1]}"
   '
   ```

   Expected stdout is `STORE`, `text/csv`, and `status=0` on separate lines,
   with no validation-only leading `STORE`, no query payload on stdout, and no
   stderr. Review the final diff to confirm that only `modules/testdriver`, the
   focused unit tests, and the two requested planning documents changed.
