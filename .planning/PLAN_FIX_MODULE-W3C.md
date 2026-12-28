**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

The `w3c` driver can turn a graph name into unintended SPARQL operations, silently skip a valid final N-Triples line, and report a successful store size when no numeric count was returned. The plan validates graph identifiers, fixes EOF handling without leaking a global helper function, and validates size results before emitting them. These changes will prevent unintended updates and silent data loss while giving scripts trustworthy output and exit statuses.

## Detailled description

Source review: [REVIEW_MODULE_W3C.md](REVIEW_MODULE_W3C.md), based on `c7820e7`; the reviewed module and tests still match that revision. Add each regression case before its fix and exercise the public `sd` path where the finding crosses `sparql`, `driver` or `store`. Keep the implementation scoped to `modules/w3c` and `tests/unit/w3cTest.bats`; do not change driver-wide validation or query retry policy in this fix set.

1. **H1 — Treat the graph argument as data, not SPARQL source.**
   - **Files/functions:** `modules/w3c`: `sd_w3c_load`; `tests/unit/w3cTest.bats` and its existing loopback HTTP fixture.
   - Before reading stdin or constructing `stream_data`, validate that `_sd_graph` can be represented as exactly one SPARQL `IRIREF`. The recommended narrow fix is to reject IRIREF delimiters, backslashes, whitespace and control characters with one controlled `sd_log -p ERROR` and a nonzero return. Do not silently percent-encode an invalid value, because that changes graph identity. Keep the existing absolute-scheme behavior and valid percent-encoded and non-ASCII graph identifiers. This W3C-boundary guard is required even though `sd_driver_load` already checks the scheme prefix, and it must also protect direct helper calls.
   - Preserve the existing POST and PUT update bodies for valid graphs and the write path through `sd_w3c_update`; do not add retries or execute a compensating update after rejection.
   - **Regression tests:** pass the review's injection value `urn:g> { <urn:old> <urn:p> <urn:o> } }; DROP SILENT ALL; INSERT DATA { GRAPH <urn:g2` through `sd sparql graph` for both POST and PUT. Require nonzero status, empty stdout, an ERROR diagnostic and zero fixture requests. Exercise the same invalid value through a direct `sd_w3c_load` call. Add table-driven rejection cases for each delimiter class selected by the implementation, plus valid `urn:g`, an HTTP IRI, a percent-encoded IRI and a non-ASCII IRI controls. For every valid control, require status 0 and the exact expected request body with no extra operation.
   - **Pass condition:** no invalid graph can reach HTTP or inject `DROP SILENT ALL`, while every accepted control retains its current graph identity and update semantics.

2. **H2 and L1 — Recover the unterminated last line without creating a global producer function.**
   - **Files/functions:** `modules/w3c`: the first-line `read` and `stream_data` producer in `sd_w3c_load`; `tests/unit/w3cTest.bats`.
   - Change the input condition to accept either a successful `read -r` or a nonzero read that nevertheless left a nonempty `_sd_first_line`. Preserve `read -r`, the existing zero-byte-stream informational message and its status-0/no-request behavior. Do not treat whitespace-only input as zero-byte input or otherwise change empty-document semantics in this step.
   - Remove the global `function stream_data` declaration. Produce the same bytes with an anonymous group or subshell on the left side of the existing `... | sd_w3c_update "$_sd_sid"` pipeline so the module's local variables remain visible through Bash dynamic scope. Preserve the PUT drop prefix, POST behavior, first-line placement, remaining-stdin `cat`, closing braces and update failure propagation. Do not introduce an unrelated retry or empty-PUT policy change.
   - **EOF regression tests:** for both POST and PUT, send one `<urn:s> <urn:p> <urn:o> .` triple with and without its final newline. Each form must return 0, produce empty stdout/stderr on a 200 response, send exactly one request and generate equivalent update bodies. Add a zero-byte control requiring status 0 and zero requests. Retain the existing 503 test as the failing-update control: one request, status 1, empty stdout and an ERROR diagnostic.
   - **Scope regression tests:** in one child shell, explicitly `sd_include sparql` and `sd_include w3c` before installing stubs, so late module loading cannot replace them. Predefine `stream_data` to print `caller-owned`, stub `sd_w3c_update` to consume stdin, and call the public graph command with a here-string or file redirection. Require status 0 and `caller-owned` afterward. In a second case with no initial helper, require `declare -F stream_data` to fail after the load. Keep a pipeline invocation as a control, but do not rely on its subshell to pass the redirection test.
   - **Pass condition:** newline-terminated and unterminated valid triples both load, zero-byte input retains its current behavior, and no graph-load invocation creates or replaces a caller-visible `stream_data` function.

3. **M1 — Return a size only for one valid numeric count.**
   - **Files/functions:** `modules/w3c`: `sd_w3c_size`; `tests/unit/w3cTest.bats`.
   - Keep the current COUNT query, `sd_w3c_query` call and `csvtool drop 1 -` stage. Add a private validating final stage that consumes the complete result, retains at most the candidate count rather than an unbounded response, and emits stdout only at EOF when there is exactly one result row matching a nonnegative decimal integer. Reject empty, nonnumeric, negative and multi-row results with a useful error. An awk or private Bash stage is suitable; avoid arithmetic conversion so large counts remain exact strings.
   - Move the existing `sd_return_first_non_zero "${PIPESTATUS[@]}"` immediately after the expanded pipeline and include every stage. Do not mask a query, curl or `csvtool` failure with validator success. Do not change the graph scope of the COUNT query or the accepted CSV header shape as part of this content-validation fix.
   - **Regression tests:** retain the existing injected status-23 case and valid-zero fixture. Add separate HTTP 200 fixtures for an empty body, `ntriples\nnot-a-number\n`, `ntriples\n-1\n`, and `ntriples\n0\n1\n`; each must return nonzero with empty stdout and one request. Require exact `0\n` output/status 0 for the zero control and byte-exact output/status 0 for a count larger than the shell or awk integer range. Keep stderr nonempty for malformed responses.
   - **Pass condition:** malformed 200 responses cannot produce false success or a valid-looking output prefix, valid counts are unchanged, and upstream failures retain their original nonzero status.

4. **Run focused verification after implementation.**
   - From the repository root, use the already-running Compose CLI without an image build when that environment remains available:

     ```bash
     bash -n modules/w3c
     shellcheck --shell=bash --format=gcc modules/w3c
     docker compose exec -T cli bats tests/unit/w3cTest.bats
     docker compose exec -T cli bats tests/unit/w3cTest.bats tests/unit/driverTest.bats tests/unit/sparqlTest.bats tests/unit/storeTest.bats
     docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd w3c validate STORE'
     ```

   - Run `tests/unit/w3cTest.bats` after each step and the combined caller suite after all steps. Require successful `bash -n`, every old and new Bats test passing, and the public validation smoke command returning 0 with no output. ShellCheck must introduce no new diagnostics; the existing SC2236 note on the line-1 include guard is cosmetic and need not be mixed into these behavior fixes.
   - Do not run the W3C, SPARQL or store functional suites against shared `kb`: their setup and cases erase or mutate it. In an exclusive environment with a disposable store, run `tests/functional/w3cTest.bats`, `tests/functional/sparqlTest.bats` and `tests/functional/storeTest.bats`, including PUT and repeated POST controls. Otherwise disclose live-store coverage as pending. No system-suite run is required for these localized changes.

**Decisions and deferrals.** Preserve the current zero-byte skip and blank-input behavior until the maintainer defines whether a zero-triple PUT should clear or leave the old graph. Preserve the current COUNT graph scope until the maintainer decides whether `sd store size` means default-graph size or all-store size and a second endpoint establishes portable expected behavior. Preserve streamed query retries; atomic delivery of interrupted 200 responses is a separate requirement needing a buffering policy. The review also records two accidental POST loads of `<urn:s> <urn:p> <urn:o> .` into shared `urn:test:graph`; do not delete that triple automatically. Cleanup requires the store owner to establish that it was not present before the review.
