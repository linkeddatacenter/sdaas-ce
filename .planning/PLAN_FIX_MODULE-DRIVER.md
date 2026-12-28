**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

The `driver` module currently lets a crafted graph name become additional SPARQL update commands, fails to apply the W3C default when a caller has an empty local driver-type variable, and recurses indefinitely when the selected driver is `driver` itself. The fix will validate the complete graph IRI before dispatch, make lazy initialization respect Bash dynamic scope, and reject invalid driver selections promptly. Existing valid URNs and HTTP IRIs, normal custom drivers, argument order, and public status conventions will be preserved. Users will gain protection against unintended store updates and predictable failures instead of missing-function errors or a hung CLI.

## Detailled description

Implement all three findings from [REVIEW_MODULE_DRIVER.md](REVIEW_MODULE_DRIVER.md). No finding is deferred. Limit production changes to [`modules/driver`](../modules/driver) and focused regression changes to [`tests/unit/driverTest.bats`](../tests/unit/driverTest.bats); retain the existing module boundaries and do not change `w3c`, `sparql`, `store`, or `core` behavior for these fixes.

1. **D1 — Reject graph names that can escape the SPARQL IRI reference.**

   - **Files and functions:** Change `sd_driver_load` in
     [`modules/driver`, lines 77-91](../modules/driver#L77-L91), specifically the
     graph check at line 85. Extend
     [`tests/unit/driverTest.bats`](../tests/unit/driverTest.bats) with a graph
     validation matrix and one isolated public-path check.
   - **Implementation:** Keep validation before the indirect
     `sd_${_sd_driver}_load` call. Retain the existing `PUT|POST` validation and
     its status `2`, and retain status `3` for every invalid graph. Continue to
     accept the current `http`, `https`, `ftp`, `file`, and `urn` schemes; do not
     broaden or reorder the public arguments. Replace prefix-only acceptance
     with checks over the complete value: require at least one character after
     the scheme colon and reject raw `<`, `>`, `"`, `{`, `}`, `|`, `^`,
     backslash, backtick, ASCII control characters, and whitespace. These are
     invalid in the SPARQL `IRIREF` context used by `sd_w3c_load`; percent-encoded
     octets and valid non-ASCII IRI characters remain allowed. Emit an ERROR
     diagnostic without calling the concrete loader. Avoid `eval` and do not try
     to sanitize a rejected value for later use.
   - **Compatibility decision:** Apply the same RDF graph-IRI constraints to all
     concrete drivers rather than adding W3C-only behavior in the generic
     dispatcher. Ordinary values already used by tests, including
     `urn:graph:test` and HTTPS graph IRIs, must continue to work. Direct calls
     that bypass `sd_driver_load` are outside this module-boundary fix.
   - **Regression tests:** Use `testdriver` with a validation stub and a load stub
     that records invocations in `$BATS_TEST_TMPDIR`. Exercise the exact D1
     payload plus separate values containing `>`, a quote, each brace, backslash,
     backtick, newline, a space, and a scheme with an empty suffix. For every
     invalid value, assert direct status `3`, an ERROR on stderr, and no recorded
     loader call. Assert that `not-a-graph` remains status `3`. For
     `urn:graph:test` and `https://example.org/graph`, assert status `0` and the
     exact unchanged `sid`, graph, and accrual-method arguments at the stub.
   - **Isolated integration pass condition:** Run the public `sd sparql graph`
      path with `STORE_TYPE=w3c` and `STORE` pointing to
      `tests/unit/httpFixture.pl` on loopback. The D1 payload must return `3`
      with zero captured HTTP requests. A valid URN control must return `0`,
      create exactly one request, and produce an update body containing only the
      intended graph load. Never use shared `kb` for this check.

2. **D2 — Make lazy W3C initialization work in the caller's visible scope.**

   - **Files and functions:** Change the empty-driver branch of
     `sd_driver_validate` in [`modules/driver`, lines 19-40](../modules/driver#L19-L40).
     Keep the operation wrappers' public interfaces and indirect dispatch order
     unchanged. Add scope-focused tests to
     [`tests/unit/driverTest.bats`](../tests/unit/driverTest.bats).
   - **Implementation:** Replace `declare -g "${_sd_driver_type_var}=w3c"` with a
     dynamic-scope-safe assignment using the validated indirect variable name,
     as prototyped by `printf -v "$_sd_driver_type_var" '%s' "$_sd_driver"`.
     This assigns an existing visible caller local and otherwise creates the
     global fallback, matching current no-local behavior. Check the assignment
     status; on failure, log an ERROR and return nonzero before including or
     invoking a driver. Do not use `eval`. Ensure the value used for validation
     dispatch is the initialized `w3c` value, not an empty value reread from a
     shadowing local.
   - **Compatibility constraints:** Preserve the WARNING when fallback occurs,
     lazy selection of `w3c`, successful custom-driver loading, and the existing
     test that observes `MYTEST_TYPE=w3c` after validation. Do not overwrite a
     nonempty configured type. Keep the review's verified `printf -v` behavior;
     no change to `sd_include` or global core configuration is needed.
   - **Regression tests:** For each of `validate`, `update`, `query`, `load`,
     `size`, and `erase`, invoke a helper with a fresh
     `local TEST="http://example.org/sparql"` and `local TEST_TYPE=""`. Preload
     `w3c`, then replace its functions with stubs that record the operation and
     arguments. Each call must return `0`, leave the scoped `TEST_TYPE=w3c`, and
     invoke exactly the expected W3C operation once with unchanged arguments;
     `validate` invokes only `sd_w3c_validate`. Assert that stderr contains no
     `sd__validate` or other empty-driver function name. Repeat fallback without
     a local type and assert that the global value becomes `w3c`. Add a
     read-only/assignment-failure probe and assert a prompt nonzero return with
     no concrete operation call.

3. **D3 — Reject self-dispatch and missing driver validation contracts.**

   - **Files and functions:** Change `sd_driver_validate` around
     [`modules/driver`, lines 29-40](../modules/driver#L29-L40). Add child-shell
     regression tests to
     [`tests/unit/driverTest.bats`](../tests/unit/driverTest.bats).
   - **Implementation:** After resolving the configured/defaulted type and before
     invoking its validator, explicitly reject `_sd_driver=driver` with an ERROR
     and a nonzero status. After `sd_include` succeeds, verify with `declare -F`
     that `sd_${_sd_driver}_validate` exists before executing it; return a clear
     nonzero error if it does not. The explicit self-check is required even with
     the function-existence check because `sd_driver_validate` itself exists.
     Do not call `sd_abort`, do not terminate the caller, and do not restrict
     valid local custom-driver overrides. Keep existing include-failure status
     propagation and argument validation unchanged.
   - **Regression tests:** Run `TEST_TYPE=driver` in a child Bash process under a
     short `timeout`. Save the validation status, run `echo continued`, and exit
     with the saved status. The child must return promptly with the chosen
     nonzero validation status, not `124` and not `0`; stdout must contain
     `continued`, and stderr must identify the invalid driver. Add
     `TEST_TYPE=core` and assert a clean nonzero result without a shell
     `command not found` diagnostic. Add `TEST_TYPE=testdriver` and the normal
     W3C stub as status-`0` controls. Exercise at least one operation wrapper as
     well as direct validation to prove that every public path fails before
     dispatch.

4. **Run focused verification without building images or touching shared store data.**

   - Run these commands from the repository root after implementation:

     ```bash
     bash -n modules/driver
     shellcheck --shell=bash --format=gcc modules/driver
     docker compose exec -T cli bats tests/unit/driverTest.bats
     docker compose exec -T cli bats tests/unit/sparqlTest.bats tests/unit/storeTest.bats tests/unit/w3cTest.bats
     docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && TEST="http://example.org/sparql" && TEST_TYPE=testdriver && sd driver validate TEST'
     ```

   - **Expected results:** `bash -n` returns `0`; ShellCheck reports no new
     diagnostics (SC2236 on the unchanged line-1 guard is pre-existing and
     currently makes its status `1`); all Bats tests pass; and public dispatch
     prints `TEST` with status `0`. Repeat the D1 loopback assertion, the six D2
     scoped operations, and the D3 timeout probe as needed to demonstrate their
     observable pass conditions. Use the already-running Compose `cli` service
     and do not start an image build.
   - Do not run destructive functional/system tests against shared `kb` as part
     of this focused fix. If a later disposable-store run is desired, treat it
     as additional verification and report the store's parser acceptance of the
     captured D1 payload separately; it is not required to establish that the
     driver now rejects the input.
   - Finish with `git diff --check` and review the final diff. The implementation
     diff should contain only the focused driver and driver-test changes plus
     any intentionally updated documentation; this planning task itself changes
     no source or tests.

**Open decisions:** None. D1 retains the five existing schemes and applies
SPARQL-safe IRI validation at the driver boundary; D2 uses the scoped assignment
approach already exercised in the review; D3 includes both an explicit self-check
and a validation-function existence check.
