**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

The `sparql` module currently evaluates context as shell code, allowing command execution, variable disclosure and default-store operations after invalid input. The first required change is a non-evaluating, allowlisted parser for every default and `-D` context path; this security work is not deferred or dependent on later compatibility decisions. The plan then preserves the earlier fixes for large first-row CSV results, misspelled formats, the documented output-format key and excess operands, giving users safer store selection, predictable output and reliable exit statuses.

## Detailled description

Source review: [REVIEW_MODULE_SPARQL.md](REVIEW_MODULE_SPARQL.md). Complete steps 1 and 2 together before considering the context work finished. H1 and H2 are reproduced high-severity defects and must not be deferred while waiting for the medium/low compatibility decisions in steps 5 and 6. Do not change driver or store behavior for these module-owned findings.

1. **H1 — Remove all context shell evaluation with a non-evaluating parser.**
   - **Files/functions:** `modules/sparql`: `sd_sparql_update`, `sd_sparql_query` and `sd_sparql_graph`, plus a private context helper; `tests/unit/sparqlTest.bats`.
   - Replace all six `eval "declare …"` calls—default context and `-D` in each command—with one non-evaluating parser. Do not retain an `eval` fallback, and do not treat `eval … || return` as a security fix because both reproduced injection forms return 0.
   - Parse one nonempty `key=value` declaration without shell expansion: split on the first `=`, allowlist keys per command, validate the literal value and return nonzero on empty, malformed or unsupported input. The reviewed safe starting surface is `sid` for all three commands, `output_format` for query and `accrual_method` for graph; the temporary probe also safely normalized documented `out_format` to `output_format`. Step 5 owns the final alias/documentation decision, but must not delay secure parsing.
   - Use conservative per-key value validation before driver dispatch. The tested controls support SID names and URI-like IDs matching `^[a-zA-Z][a-zA-Z0-9_.:/-]*$`, lowercase output-format tokens matching `^[a-z0-9][a-z0-9-]*$` before the existing format whitelist, and `PUT|POST` for accrual method. Reject whitespace, command separators, substitutions and other shell syntax rather than accepting them as literal store IDs. Keep direct `-s`, `-o` and `-a` behavior unchanged.
   - Assign only after validation, using explicit case assignments or the probe's `printf -v` approach with a constant, allowlisted destination name. Never pass an unvalidated key to `printf -v`, `declare`, `eval` or another assignment builtin. Check helper-local names so dynamic Bash scope updates the intended command local. Preserve left-to-right precedence for valid default context, repeated `-D` and explicit options.
   - **Regression tests:** use fresh child shells and `$BATS_TEST_TMPDIR` markers for all three functions × two context sources × these two literal payloads, 12 cases total: `sid=STORE; printf separator > "$MARKER"` and `sid=STORE$(printf substitution > "$MARKER")`. Place every option before the graph URI. Require nonzero status, no marker, empty stdout and zero driver-sentinel calls. Keep valid `sid=STORE` controls through both sources with exactly one driver call and no marker, plus invalid-option controls proving that zero-driver assertions are observable.
   - **Pass condition:** no injection reaches a shell or driver, all valid context controls retain their value and precedence, and no `eval` remains in the context paths.

2. **H2 — Reject malformed and empty declarations without fallback or disclosure.**
   - **Files/functions:** the same parser and three public commands from step 1; `tests/unit/sparqlTest.bats`.
   - Make the parser return before driver validation/operation for malformed declarations, empty declarations, empty values and unsupported keys. Do not invoke bare `declare`, and do not copy environment or shell variables into output. A status check around the old evaluation is insufficient because empty `declare` succeeds after dumping variables.
   - Unsupported generic or multi-declaration strings must fail safely under the conservative parser. If compatibility later requires them, inventory the actual grammar and extend the non-evaluating parser with dedicated tests; this is a compatibility extension, not permission to retain H1/H2.
   - **Regression tests:** for every function and both context sources, cover `1sid=MYSTORE` and an empty declaration, 12 cases total. Require nonzero status, no default-store driver call, no marker and no output containing a planted `SPARQL_REVIEW_SECRET=do-not-disclose`. Capture stderr as well as stdout. For the empty-default case, source core first and then set `SD_DEFAULT_CONTEXT=` for the invocation, matching the reviewed runtime path rather than assuming an initially empty process environment survives core startup.
   - Retain valid default/`-D` controls, existing `test_sid` option-order cases, valid `output_format` and `accrual_method` declarations, and the URI-like SID control. Assert operation count, not only the first output line.
   - **Pass condition:** all 12 malformed/empty cases fail before dispatch with no variable dump, while valid declarations continue to select the requested store, format and accrual method exactly once.

3. **H3 — Drain first-row CSV input without masking producer or consumer errors.**
   - **Files/functions:** `modules/sparql`: the `csv-1` and `csv-f1` branches of `sd_sparql_query`, plus a private helper if used; `tests/unit/sparqlTest.bats`.
   - Replace the bare middle `csvtool head 2 -` stage with the review's tested drain approach. The helper must run `csvtool head 2 -`, capture its status immediately, consume the remaining helper stdin with `cat >/dev/null`, capture that status, and return the first nonzero head/drain status. Keep the final `sd_return_first_non_zero "${PIPESTATUS[@]}"` immediately after the outer case so every pipeline stage remains checked.
   - Preserve exact CSV selection and output bytes. Draining intentionally consumes the complete query response even though only one row is emitted; do not instead ignore all status 141 values, which would conceal genuine producer failures. Declare locals separately from commands whose statuses must be captured.
   - **Regression tests:** extend the existing stub to emit one header and at least 200,000 rows so output exceeds the pipe buffer deterministically. For `csv-1`, require status 0 and exactly `urn:s:000000,urn:o\n`; for `csv-f1`, require status 0 and exactly `urn:s:000000\n`. Keep the small-result and `csv-h` controls. Add a producer control that emits valid CSV and returns 23, requiring final status 23. Add a consumer-failure control using malformed CSV confirmed to fail with the installed `csvtool`, or a focused `csvtool` stub, and require its nonzero status to survive draining.
   - **Pass condition:** both large successful cases return 0 with byte-identical expected stdout, and the injected producer/consumer failures remain nonzero.

4. **M1 — Accept only the four supported CSV format names.**
   - **Files/functions:** `modules/sparql`: the media-type case in `sd_sparql_query`; `tests/unit/sparqlTest.bats`.
   - Replace `csv*` with exact `csv|csv-h|csv-1|csv-f1` alternatives. Leave the processing branches and their media type unchanged. Unknown values must follow the existing unsupported-format error path before any driver call.
   - **Regression tests:** verify media type/output controls for all four valid names. Reject at least `csv-unsupported`, `csv-hx` and `csv-2`; require status 1, empty stdout, an unsupported-format diagnostic and no driver invocation.
   - **Pass condition:** valid CSV behavior is unchanged, while near-miss spellings fail instead of silently returning unprocessed CSV.

5. **M2 — Resolve the `out_format`/`output_format` contract and precedence safely.**
   - **Files/functions:** the non-evaluating query context parser from steps 1–2; `tests/unit/sparqlTest.bats`; the public `sd_sparql_query` reference if documentation is selected for correction.
   - **Decision still required for the public contract:** the recommended compatible behavior is to accept documented `out_format` and retain `output_format` as an alias, with the last applicable assignment winning across `SD_DEFAULT_CONTEXT`, ordered `-D`/`-o` options and both spellings. Confirm that contract with the maintainer. If only one spelling is chosen, migrate the public examples and record the compatibility impact. This decision does **not** block removal of `eval`: unsupported spellings must fail safely in the interim rather than being evaluated.
   - Normalize any accepted alias inside the allowlisted parser, never with evaluation. Do not add post-processing that gives one key unconditional priority over later command-line options. Preserve unsupported-format validation regardless of which key supplied the value.
   - **Regression tests:** assert driver media type for the documented key through `-D` and `SD_DEFAULT_CONTEXT`, using `-o csv` as a control. Cover any retained alias, both keys together and each key combined with `-o` in both orders. Require invalid values and injection-shaped values to return nonzero before the driver.
   - **Pass condition:** the documented invocation selects the promised representation, tests encode the confirmed precedence, and all context handling remains non-evaluating.

6. **L1 — Validate positional arity without silently discarding operands.**
   - **Files/functions:** `modules/sparql`: all three public commands; `tests/unit/sparqlTest.bats`.
   - **Compatibility decision:** the recommended action is to follow the public stdin/zero-operand contract for `update` and `query` and allow at most one graph URI for `graph`. Confirm that no caller relies on a positional query statement before changing this behavior. If such an operand is supported, implement and document its delivery to the driver instead; do not keep silently ignoring it.
   - Under the recommended contract, add `shift $((OPTIND-1))` to `update`, then reject any remaining operands for `update` and `query` and more than one for `graph`. Return nonzero with a usage diagnostic before driver validation or execution. Keep a single explicit graph and `--` handling intact.
   - **Regression tests:** cover `update unexpected`, `query -o csv unexpected` and `graph -a PUT urn:graph:first urn:graph:second`; require nonzero status and no driver invocation. Retain valid stdin and one-graph controls. Remove the unused `"STATEMENT"` operand from the query SID helper, or replace it with an explicit supported-operand assertion if the compatibility decision changes.
   - **Pass condition:** excess operands cannot trigger store operations, while existing valid invocation forms continue to pass.

7. **Run focused verification and retain the store-safety boundary.**
   - Run these future implementation checks from the repository root, using the already-running Compose CLI without an image build when that environment remains available:

     ```bash
     bash -n modules/sparql
     shellcheck --shell=bash --format=gcc modules/sparql
     docker compose exec -T cli bats tests/unit/sparqlTest.bats
     docker compose exec -T cli bats tests/unit/sparqlTest.bats tests/unit/w3cTest.bats
     docker compose exec -T cli bash -c '
       source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
       STORE=http://dummy.example.org/sparql
       STORE_TYPE=testdriver
       printf "%s" "SELECT * WHERE { ?s ?p ?o }" | sd sparql query -o csv
     '
     ```

   - Require successful `bash -n`, all old and new Bats tests passing, and the public CLI smoke query returning 0 with the expected `testdriver` validation/query trace. The new security suite must show all 24 H1/H2 attack/error cases with no marker, no disclosure and no driver call, in addition to valid controls. ShellCheck must introduce no new diagnostics; the review's SC2236 style note on the line-1 guard is cosmetic and may remain if not deliberately cleaned up.
   - Do not run `tests/functional/sparqlTest.bats` or the getting-started system suite against shared `kb`: their setup/cases erase or mutate it. Run the functional suite only in an exclusive environment with a disposable store, and disclose that live-store coverage remains pending otherwise.
   - **Explicit deferral boundary:** only the unspecified generic/multi-declaration grammar and the M2/L1 compatibility decisions remain open. Neither permits retaining the reproduced H1/H2 defects: unknown declarations must be rejected safely from step 1 onward, and no high-severity context finding is deferred.
