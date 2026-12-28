**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

The `store` module currently evaluates context declarations as shell code, continues after malformed declarations, and ignores unexpected operands. Replace evaluation with strict, non-executing `sid` parsing, fail before driver dispatch on invalid context, and reject leftover operands for both `erase` and `size`. These changes will prevent injected commands, variable disclosure, and accidental operations on the default store while preserving valid store selection and option precedence.

## Detailled description

Source review: [REVIEW_MODULE_STORE.md](REVIEW_MODULE_STORE.md). Implement only the changes below in `modules/store` and `tests/unit/storeTest.bats`; the defects occur before the `driver`/`w3c` boundary, so those modules do not require fixes for STORE-1 through STORE-3.

1. **Add isolated regression coverage for STORE-1 and STORE-2 before changing the implementation.**
   - **Files/functions:** extend `tests/unit/storeTest.bats` for both `sd_store_erase` and `sd_store_size`; cover both `-D` and `SD_DEFAULT_CONTEXT` at the four evaluation sites identified in the review.
   - Use `$BATS_TEST_TMPDIR` for marker and driver-call files. Replace the two driver entry points with distinguishable stubs for these tests: a valid call should record `erase` or `size` plus the selected SID, while an invalid call must leave the call file absent. Keep the existing `testdriver` interface tests, which separately cover validation and normal selection.
   - Add command-separator and command-substitution payloads. Pass payload text as data without evaluating it in the test harness. Assert nonzero status, no marker file, no driver-call file, and no driver stdout. Exercise at least one malicious case through public `sd store ...` dispatch as well as the direct-function matrix.
   - Add malformed (`bad-name`) and empty (`''`) declarations for both functions. Include malformed `SD_DEFAULT_CONTEXT` in a child shell that sources core and loads `store`; when testing an empty default context, set it after sourcing core so core's `:-` default initialization does not replace it. Assert nonzero status and no driver invocation.
   - Set a recognizable dummy secret and assert that empty declarations do not print it or dump shell variables to stdout/stderr. Use Bats `run --separate-stderr` where output streams must be distinguished, and check `status` after every `run`.
   - Retain valid `sid=STORE` and `sid=MYSTORE` controls and assert exactly one requested operation with the expected SID. **Pass condition:** the new tests fail on the reviewed implementation for the intended reasons (marker creation, variable output, or an unexpected driver call), and the valid controls pass.

2. **Replace context evaluation with safe parsing for STORE-1 and STORE-2.**
   - **File/functions:** change `sd_store_erase` and `sd_store_size` in `modules/store`; a small private helper local to this module may be added to avoid duplicating validation.
   - Remove all four `eval "declare ..."` statements. Validate one complete `sid=<identifier>` declaration, using the same alphabetic identifier grammar accepted by `sd_driver_validate` (`^[a-zA-Z]+$` for the value), and assign the extracted value without evaluating declaration text. Reject empty, malformed, option-like, multi-declaration, and unsupported-variable input with an `sd_log` error and nonzero status before `sd_driver_erase` or `sd_driver_size` is called.
   - Do not replace `eval` with unchecked `declare`, and do not assume `eval ... || return` is sufficient: injected command sequences can succeed, while empty `declare` prints variables and succeeds. Avoid passing arbitrary declaration text to assignment builtins with subscript or option semantics; extract and assign the validated scalar SID instead.
   - Preserve existing behavior for valid input: default `sid=STORE`, `-s NAME`, `-D sid=NAME`, left-to-right last-option-wins precedence, missing-store rejection by the driver, and propagation of the final driver status. Keep `store` responsible only for parsing; do not duplicate driver validation or W3C operations.
   - **Compatibility/open decision:** all in-repository examples and tests use exactly one `sid=name` declaration, which is the safe contract this plan implements. A maintainer must explicitly identify any external requirement for generic variable names, multiple declarations, or shell expansion; if such a requirement exists, define a non-evaluating whitelist/grammar before implementation rather than retaining `eval`.
   - **Regression pass condition:** every STORE-1/STORE-2 test from step 1 passes, including no marker, no secret/variable dump, and no driver call on invalid input; all valid selection and precedence controls still invoke the expected operation exactly once.

3. **Reject remaining operands for STORE-3.**
   - **File/functions:** in both functions in `modules/store`, shift the options consumed by `getopts` and require zero remaining arguments. Log a clear unexpected-argument error and return nonzero before driver validation or dispatch.
   - Add a parameterized Bats case in `tests/unit/storeTest.bats` for both functions with one operand, multiple operands, and an operand followed by `-s MYSTORE`. Use the driver-call stub from step 1 to prove that no operation occurs. Include `sd store erase MYSTORE` or an equivalent public-dispatch case so the test demonstrates that a positional store name can no longer fall back to erasing `STORE`.
   - Preserve valid no-operand calls and valid `-s`/`-D` calls. **Pass condition:** every leftover-operand case returns nonzero with no driver-call file and no driver stdout; valid no-operand and option-only controls still succeed.

4. **Run focused verification without touching the shared RDF store.**
   - Run the following future verification from the repository root, using the already-running Compose CLI service and no image build:

     ```bash
     bash -n modules/store
     shellcheck --shell=bash --format=gcc modules/store
     docker compose exec -T cli bats tests/unit/storeTest.bats
     docker compose exec -T cli bats --filter 'w3c (erase|size)' tests/unit/w3cTest.bats
     docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && STORE=http://dummy.example.org/sparql && STORE_TYPE=testdriver && sd store size'
     docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && STORE=http://dummy.example.org/sparql && STORE_TYPE=testdriver && sd store erase unexpected'
     ```

   - Expected results: `bash -n` returns `0`; ShellCheck reports no new diagnostics (the reviewed line-1 `SC2236` style note may remain unless separately cleaned); every store unit test passes; the three selected W3C loopback/stub tests remain passing; valid public size returns `0` with the testdriver output; and public erase with an operand returns nonzero without driver output.
   - Run `git diff --check` and review the final diff. Confirm that only the intended module and unit test changed for implementation, with no changes to `core`, `driver`, `w3c`, or unrelated planning documents.
   - **Deferred live coverage:** do not run `tests/functional/storeTest.bats` against shared `kb` during parallel module work because it erases and writes that store. If live W3C success coverage is required, run it later against a disposable store or with exclusive ownership, and disclose any remaining gap. No open decision other than the context-compatibility question in step 2 is required for the isolated fixes.
