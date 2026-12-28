# SDaaS-CE 4.3.0 (Eraclito) — Release Notes

Branch snapshot: `dev/4.3.0` through commit `0d261bb`, based on `master` at
`865bc01` (17 branch commits, 28 December 2026).

## Tracked issues addressed

- **#31 — Current timestamp helper.** Added `sd_now`, which returns the current
  UTC time as an `xsd:dateTime`-compatible value with millisecond precision.
  Clock failures and malformed values are reported instead of producing invalid
  output.
- **#33 — KEES and Learn in Community Edition.** Added CE implementations of
  KEES store initialization, locking, lifecycle, description and provenance
  commands, together with `sd learn rule`, `sd learn file` and
  `sd learn resource`. Added the Activity module, CE-compatible local test
  fixtures, a KEES system walkthrough, and architecture and development
  documentation. The tests no longer depend on the unavailable EE driver or
  service fixtures.
- **#35 — Python and uv in the standard image.** The image now installs the
  latest stable uv and a uv-managed Python runtime. `python`, `python3`, `pip`,
  `pip3` and `uv` are available on the default `PATH`, with usage documentation
  and installation tests.
- **#39 — Use `sdaas` as a script interpreter.** Direct script and hashbang
  execution now loads the SDaaS core before sourcing the requested script, while
  preserving its arguments. Interactive and documented batch invocation remain
  supported.
- **#40 — Copyright maintenance.** Added the `update-copyright` skill and
  applied the approved LinkedData.Center copyright and LICENSE-reference notices
  to the applicable build, executable, module and test files.
- **QLever test-store support.** Added instructions for running the functional
  and system suites against QLever 0.7.0 through the existing W3C driver.
  `SDAAS_TEST_STORE` optionally selects an alternate endpoint while the default
  remains `http://kb:8080/sdaas/sparql`. The getting-started system
  walkthrough now uses `sd kees boot` and `sd learn resource`, covering KEES
  initialization and provenance without relying on remote `SPARQL LOAD`
  behavior. The same optional endpoint overrides support evaluation of other
  W3C-compatible stores, including a fragment-based secondary endpoint for KEES
  selection tests. QLever's `--no-access-check` option and non-persistent
  updates are documented as settings for disposable local test stores only.

## Security and input-validation fixes

- Replaced shell evaluation of SPARQL, store, KEES and Learn context declarations
  with non-executing, allowlisted parsers. Command separators, substitutions,
  malformed or empty declarations and unsupported keys now fail before driver
  dispatch, preventing command injection, variable disclosure and accidental
  operations on the default store.
- Added strict SPARQL IRIREF validation for graph and Activity identifiers.
  Unsafe identifiers can no longer escape into additional SPARQL operations.
- Preserved valid store-selection and option precedence while adding support for
  the documented `out_format` query key alongside `output_format`.
- SPARQL, store, view, Activity, KEES and Learn commands now reject unsupported
  or surplus operands instead of silently ignoring them.
- Module names are validated before path construction or cache access. Missing,
  unreadable and path-like module names are rejected cleanly.

## Core, CLI and module-loading fixes

- Automatic HTTP retries are now limited to read operations. SPARQL updates,
  graph loads and store erasure make one write attempt, avoiding accidental
  duplicate writes after a transient failure. A failed write can still have an
  unknown commit outcome at the store.
- Failed query responses no longer mix HTTP error bodies into successful query
  output; diagnostics go to stderr and repeated failures return nonzero.
- Pipeline handling now preserves the first failing status, including query,
  conversion and formatting failures that a successful downstream consumer
  previously hid.
- Module loading caches only successful initialization, clears stale markers,
  propagates dependency failures and allows a corrected module to be retried in
  the same shell.
- Command dispatch now handles missing arguments, missing handlers, literal
  argument forwarding, `set -e`/`set -u`, abort mode and handler exit statuses
  consistently.
- UUIDs and default graph identifiers are emitted only after successful
  generation and validation; startup fails if an agent identifier cannot be
  created.
- Logging now treats messages literally, validates priorities and size limits,
  and safely bounds file attachments. URL encoding, error-return validation and
  caller-local variable handling were also hardened.

## SPARQL, store and driver fixes

- Large `csv-1` and `csv-f1` results are drained correctly, avoiding broken-pipe
  failures while retaining producer and consumer errors.
- Only supported CSV format names are accepted; near-miss spellings no longer
  silently return unprocessed CSV.
- Store `erase` and `size` accept only a validated `sid` context and reject
  leftover operands before any operation.
- Driver initialization now respects caller-local store-type variables when
  defaulting to W3C. Recursive self-selection and drivers without a validation
  function fail promptly instead of hanging or producing missing-function
  errors.
- W3C graph loading accepts a valid final N-Triples line without a trailing
  newline and no longer creates or replaces a caller-visible `stream_data`
  function.
- Store size now returns output only for exactly one nonnegative decimal count;
  empty, malformed, negative and multi-row responses fail, and upstream errors
  retain their status.
- The test driver now preserves argument boundaries with fixed-format output,
  and validation output no longer contaminates query fixtures while stderr and
  injected statuses remain observable.

## View and RDF-generation fixes

- Ontology generation now discovers all RDF files before conversion, supports
  multiple files and filenames containing spaces, and stops without partial RDF
  output when discovery fails.
- `SDAAS_SIGNATURE` is encoded as one RDF string literal, so quotes, backslashes,
  tabs and newlines cannot alter the generated graph.
- Configuration output prints percent and backslash sequences literally rather
  than interpreting values as `printf` formats.
- View commands preserve caller variables and functions, report missing modules
  correctly and propagate extraction and conversion failures.

## KEES, Activity and Learn fixes

- KEES boot validates the existing lock-owner query before erasing anything,
  propagates lookup, erase and initialization failures, and preserves a valid
  existing owner during reinitialization.
- Lock acquisition and verification use the same validated owner. Automatic
  cleanup is keyed to the original driver, endpoint and owner, survives later
  variable rebinding or module reloads, and preserves existing EXIT handlers and
  shell exit statuses. Transport and decoding failures are not mistaken for lock
  contention.
- Lifecycle writes now reach the selected store, lifecycle queries correlate
  state with the selected graph, and `stable` checks the same activity-end
  variable that it binds.
- KEES metadata preserves unterminated input records, avoids partial output on
  helper failures, and uses one validated UTC instant for completion and
  modification timestamps.
- Activity `start` and `end` validate their operand before submitting updates;
  regression coverage verifies that repeated calls do not duplicate or overwrite
  the corresponding timestamp.
- Learn stages the complete annotated RDF stream in a private temporary file
  before opening a graph write. Failed queries, downloads, parsing or metadata
  generation therefore cannot replace a graph with partial output. Temporary
  files are cleaned up without disturbing the caller's EXIT handler.
- Learn also propagates dependency failures, preserves store and provenance
  options across nested calls, handles file paths safely and treats resource
  URLs literally with curl globbing disabled.

## Upgrade and operational notes

- Context declarations are data, not shell code. Scripts that relied on shell
  expansion, generic declarations or ignored operands must use the documented
  keys and argument forms.
- Run **`sd kees boot` only with exclusive store access**. Its lookup, erase and
  initialization requests are not atomic; after a partial failure, keep writers
  stopped, inspect the store and follow the documented recovery procedure.
- Learn requires enough temporary-disk space for the full annotated input under
  `$TMPDIR` (default `/tmp`).
- The test driver's default trace now writes one argument per line and emits no
  validation-only stdout.

## Documentation and regression coverage

The branch adds or expands unit, functional and system coverage for the fixes
above, including loopback HTTP failure injection, malicious-input regressions,
large CSV streams, shell-lifetime checks, RDF parsing, lock ownership and
partial-producer failures. Destructive integration tests are documented as
requiring a disposable store. Architecture, batch usage, Python/uv usage, KEES
recovery, Learn staging behavior and the optional QLever setup are documented
in `README.md` and `docs/development/`. The functional and system suites pass
against both Blazegraph 2.2.1 and QLever 0.7.0 (29 functional and 6 system
tests for each engine); all 215 unit tests pass.
