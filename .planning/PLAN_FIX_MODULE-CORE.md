**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

When a store temporarily fails, SDaaS-CE can send an update twice or mix
an error message into valid query results. Some commands also report success
after a failed operation. Fix how `core` and its callers retry requests and
report failures first. Then make module loading, command dispatch, graph
identifiers and diagnostics predictable so users can trust the data and
exit codes their scripts receive.

## Detailled description

Use the [core review](REVIEW_MODULE_CORE.md) at `865bc01` as the baseline.
The reviewed code and tests still match that revision. Work in the order
below, adding the failing Bats case before each fix. Exercise the public
`sd` command as well as the helper when the failure crosses modules.

1. **H1 — Prevent automatic retries of writes.** In [`sd_curl`](../modules/core#L152),
   keep the signature, redirects, compression and argument forwarding. Move
   the existing retry options into a read helper used by `sd_curl_rdf`,
   `sd_curl_sparql` and [`sd_w3c_query`](../modules/w3c#L34).
   In `sd_w3c_update`, explicitly select `--retry 0` and keep the error body
   available to the logger. Both operations use POST. Select the policy by
   operation and leave graph loads and erasure on the update path.

   Add `tests/unit/w3cTest.bats` with a disposable loopback HTTP fixture
   and real curl. Set `STORE` to the fixture URL and `STORE_TYPE=w3c` in
   each test. Count complete request bodies, respond with 503 on the first
   attempt and 200 on any repeat. For `sd sparql update`, a nonempty
   `sd sparql graph` and `sd store erase`, assert one request per case,
   status 1, empty stdout and an error on stderr. Run the fixture on a fresh
   port per test and stop it in teardown. A failed response leaves the
   store's commit outcome unknown.

2. **H2 — Keep failed responses out of query results.** In
   `sd_w3c_query`, replace `--fail-with-body` with
   `--fail --silent --show-error`. Preserve the query body, Accept header
   and streaming path through `sd_driver_query` and `sd_sparql_query`.
   Reuse the fixture from step 1 with a 503 body of `temporary error\n`
   followed by a 200 body of `subject,object\nurn:a,urn:b\n`.

   Check two requests with identical query bodies and status 0. Compare
   redirected stdout files byte for byte. Expect just the 200 body for
   `-o csv` and `urn:a\n` for `-o csv-f1`. Repeated 503 responses must
   end with nonzero status, empty stdout and a diagnostic on stderr.
   Keep recovery of interrupted 200 responses separate from this HTTP
   error test.

3. **H3 and M8 — Preserve the first failing pipeline status.** Give
   [`sd_return_first_non_zero`](../modules/core#L117) a dedicated local
   loop variable, quote the returned status and explicitly return 0 after
   the loop. Call `sd_return_first_non_zero "${PIPESTATUS[@]}"` immediately
   after the final pipelines in [`sd_w3c_size`](../modules/w3c#L74) and
   [`sd_view_ontology`](../modules/view#L115). Keep shell options local
   to the caller.

   In `coreTest.bats`, cover empty and all-zero lists, `0 7 9` returning
   7, and a caller's read-only `element` retaining its value. In the W3C
   and view tests, let the consumer succeed while injecting the failures
   from the review. Require status 23 for failed `sd store size`, status
   2 for the aborted ontology producer, and status 0 with output `0` for
   an empty store.

4. **M1 and M2 — Validate module names and cache successful loads.**
   Require a nonempty name that makes `__module_${module}` a valid Bash
   identifier. Share this check between `sd`, help, `sd_include` and
   `sd_view_modules` before constructing paths, inspecting cache variables
   or clearing them with `-f`. Preserve the separate function-name
   grammar. Replace the two cache-related uses of `eval` in
   [core](../modules/core#L138) and [view](../modules/view#L36) with checked
   indirect lookups and a literal comparison to `1`. Clear invalid markers
   before sourcing because the built-in guards skip any set marker.

   Source in the current shell, keeping `$HOME/modules` first. On failure,
   clear the marker and return the source status. Require a valid marker
   on success. Propagate `sd_include driver` failure immediately at the top
   of [store](../modules/store#L4) and [sparql](../modules/sparql#L4).
   In [`sd_driver_validate`](../modules/driver#L26), log an invalid
   configured driver and return a failure so the calling shell can continue.

   In one Bats helper with a temporary home, make a module return 19 after
   setting its marker, repair it, retry, then verify a cache hit skips
   initialization. A driver returning 41 must fail both dependent includes
   with 41. Test direct and forced include, help, dispatch and driver
   configuration with `local-view`. Require a clean failure and a working
   subsequent command. Exercise `w3c`, `testdriver` and a local override.

   **Compatibility proposal.** Reject hyphenated module names under the
   existing marker scheme. Document `-f` as redefinition of functions in
   the current shell. Verify the redefined handler runs and use a fresh
   shell for removed functions. Supporting hyphenated names or unloading
   removed handlers would require explicit cache keys or ownership tracking.

5. **M3, M4 and optional arguments — Make dispatch predictable.** Skip
   [core initialization](../modules/core#L1) only when the marker equals
   `1` and `sd` is defined. In [`sd`](../modules/core#L197), guard missing
   positional arguments before expanding them, check the constructed name
   with `declare -F` and forward `"$@"` verbatim. Capture failures in a
   conditional so a standalone call under `set -e` reaches the abort policy.
   Compare `SD_ABORT_ON_FAIL` as data. Accept `true`/`false` and `1`/`0`,
   and diagnose invalid values before dispatch.

   **Proposed compatibility policy.** Keep status 1 for invalid options or
   modules, 2 for invalid function syntax and 3 for load failures, including
   under `-A`. Once loaded, a missing handler returns 127 and a failing
   handler returns its own status. With `-A` or the enabled environment
   setting, both dispatch failures call `sd_abort` and exit 2.

   Replace the uppercase-only [abort test](../tests/unit/coreTest.bats#L122)
   with child-shell cases. For `sd -A view config extra`, require CRITICAL
   output, exit 2 and no following sentinel, including under `set -e`.
   Test the environment equivalents, ordinary failures, a missing handler,
   stale markers, help, arguments containing spaces and `sd view` under
   `set -u`. Check the early return codes separately with abort mode enabled.

6. **M5 and default context — Resolve the intended store.** In
   [`sd_validate`](../modules/core#L96), `sd` and the affected driver
   call chain, prefix conflicting internal locals with `_sd_` and guard
   missing indirect references. Preserve the letter-only store-ID grammar,
   the default `sid=STORE` and the order of `-s` and `-D` assignments.
   Add the missing status assertion after the final validation in
   [`coreTest.bats`](../tests/unit/coreTest.bats#L93). In driver, store and
   SPARQL tests, use `testdriver` to verify `var`, `regexp`, `module` and
   `MYSTORE` reach the selected driver. Missing endpoints must fail.
   Keep both existing option-order tests.

7. **M6 — Generate identifiers only on success.** In
   [`sd_uuid`](../modules/core#L239), read and validate the UUID before
   printing the prefix and value together. Check the assignment to
   `AGENT_ID` and abort startup on failure. In
   [`sd_sparql_graph`](../modules/sparql#L74), separate declaration from
   assignment and generate a default only after resolving context and
   explicit arguments. On failure return before calling `sd_driver_load`.
   In core and SPARQL tests, simulate a failed and an empty read. Expect
   no prefix-only ID, startup exit 2 and zero load calls on generation
   failure. Check distinct successful IDs and verify a supplied graph
   bypasses generation after initialization.

8. **M7 and log attachments — Keep diagnostics literal and bounded.**
   In [`sd_log`](../modules/core#L35), use a fixed `printf` format on
   stderr, quote values and default missing caller names. Parse positive
   decimal sizes before slicing the message and normalize numeric and
   named priorities consistently. Resolve paths with `readlink -f --`,
   require readable regular files, check `stat` separately and cap every
   read at 1,024 bytes. Emit the continuation message only after a
   successful truncated read.

   In `coreTest.bats`, use `$BATS_TEST_TMPDIR` and assert empty stdout,
   literal wildcards, repeated spaces and newlines, `-S 08` truncating to
   eight characters, controlled rejection of `2+3` and correct filtering
   with `SD_LOG_PRIORITY=ERROR`. Cover top-level logging under `set -u`,
   missing files, directories, dash-prefixed names and attachments at
   1,024 and 1,025 bytes. Retain the existing 1,026-byte fixture.

9. **URL encoding, error status and CLI startup.** Feed `jq` with
   `printf '%s' "$1"` in `sd_url_encode` and keep the pipeline check.
   Have `sd_error` log and return a validated decimal status from 1 through
   255, defaulting to 1. Test literal `-n`, `-e`, `-E`, `-ne`, empty input,
   embedded newlines and a failed `jq`. Verify 3 and 255 pass through and
   missing, zero, nonnumeric or 256 statuses yield 1.

   Quote the init-file path in [`bin/sdaas`](../bin/sdaas#L4). Document
   explicit sourcing for batch use in the [development guide](../docs/development/DEVELOPMENT.md).
   Exercise an interactive shell with a spaced installation path and the
   batch command below. Both must expose `sd` and report `$SDAAS_VERSION`.

**Decisions for follow-up.** Retain streaming for H2. If interrupted
successful responses also require atomic delivery, decide whether to buffer
each attempt or disable retries for streams. Defer a per-transfer time limit
until long-running query requirements are known. Test any future timeout
against a stalled fixture. Before replacing the default context parser in
store and SPARQL, inventory supported keys and quoting rules, including
values with spaces. The existing tests establish precedence for `sid` only.

**Verification after implementation.** From the repository root, run the
affected Bats files after each step and the complete unit suite at the end.
Rebuild after changes to installed core or the entry point.

```bash
for file in bin/sdaas modules/{core,driver,sparql,store,view,w3c}; do
    bash -n "$file" || exit 1
done
shellcheck --shell=bash --format=gcc bin/sdaas modules/{core,driver,sparql,store,view,w3c}
docker compose run --build --no-deps --rm -T cli bats tests/unit
docker compose run --no-deps --rm -T cli -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view version'
```

Expect clean Bash syntax, all unit cases passing and the configured version
alone on stdout. Compare ShellCheck diagnostics with the pre-change baseline
and resolve new warnings. For end-to-end W3C verification, use a fresh
Compose project with a disposable `kb` because the functional suites erase
the store. Once the endpoint is ready, run
`docker compose exec -T cli sdaas bats tests/functional` in that project.
Require all cases to pass, including the existing PUT and POST graph counts,
then tear down that project.
