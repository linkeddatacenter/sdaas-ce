**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

The `view` module can publish incomplete ontology data after a directory-scan
error, fail when more than one RDF file is present, and turn a configured agent
signature into unintended RDF. The planned changes make discovery atomic before
conversion, encode the signature as one literal, reject nonexistent or unsafe
module names, print configuration values without interpreting them, preserve
the caller's shell state, and reject ignored operands. Users should receive
complete and structurally correct RDF, truthful exit statuses, and predictable
CLI output without changes to the supported output formats or normal commands.

## Detailled description

The mandatory [source review](REVIEW_MODULE_VIEW.md) contains the reproductions,
controls, temporary-override results and coverage gaps at revision `c7820e7`.
The module and its unit test were unchanged when this plan was written. Limit
implementation to [`modules/view`](../modules/view) and regression tests in
[`tests/unit/viewTest.bats`](../tests/unit/viewTest.bats); do not change core,
store drivers or the destructive system suite for these fixes.

1. **Fix H1, “Ontology discovery can silently omit files and cannot iterate
   multiple files,” and the ontology-helper part of L1.**

   **Implementation:** Rework `sd_view_ontology` at
   [`modules/view:103-124`](../modules/view#L103-L124). After option validation,
   quote `"$SDAAS_ETC"` and discover all `.rdf`, `.nt` and `.ttl` regular files
   before emitting any RDF. Capture `find`'s status separately from every local
   declaration and stop with that nonzero status on a discovery failure. Use
   NUL-delimited paths and a real Bash array, or an equivalent approach that
   preserves both filenames and the `find` status; a process substitution whose
   producer status cannot be checked is not sufficient. The reviewed temporary
   manifest approach is a valid starting point. If a temporary manifest is
   used, remove it on success and every error return without installing a
   persistent caller trap.

   Replace the global `get_triples` definition with a grouped producer in the
   pipeline. Keep `file` and the file array local, convert each discovered file
   exactly once with the existing `sd_rapper -g -I urn:sdaas:tbox -o ntriples`
   arguments, then call `sd_view_agent`. Preserve
   `sd_return_first_non_zero "${PIPESTATUS[@]}"` immediately after the pipeline
   and retain the existing converter failure behavior. Do not start conversion
   when discovery failed, because already-streamed partial RDF cannot be
   recalled.

   **Compatibility:** Keep `ntriples`, `turtle` and `rdfxml`, their base URIs,
   agent generation and successful triple content unchanged. Do not broaden
   this step to store writes. Zero-match behavior is an open decision below;
   until decided, preserve a nonzero result rather than silently changing an
   empty RDF directory into successful agent-only output.

   **Regression tests:** In isolated child shells, point `SDAAS_ETC` at
   temporary fixtures and use a deterministic agent stub. Require status 0 and
   every expected triple for one file, two files and a filename containing
   spaces. Require nonzero status and empty stdout for one readable file plus
   an unreadable subtree; run this permission case as the Compose `sdaas` user
   and restore permissions in test cleanup. Keep and pass the existing failed
   producer test, including status 2 and CRITICAL. Confirm that no generic
   `get_triples` function is created.

2. **Fix H2, “`SDAAS_SIGNATURE` is inserted as Turtle source, not as a literal.”**

   **Implementation:** In
   [`sd_view_agent`](../modules/view#L78-L99), encode the complete signature as
   a Turtle-compatible string before the here-document. The reviewed approach
   is `jq -cn --arg value "$SDAAS_SIGNATURE" '$value'`, using the already
   required `jq` dependency. Assign `signature_literal` separately from its
   local declaration, check the encoder status, and insert the complete encoded
   value—including its quotes—as `foaf:name $signature_literal .`; do not add a
   second pair of quotes. This keeps quotes, backslashes, tabs and newlines
   inside one literal instead of making them Turtle syntax. Preserve the fixed
   `AGENT_ID` subject behavior and the existing `cat | sd_rapper` pipeline
   status check. Do not add network access or a new RDF library.

   **Compatibility:** Plain default signatures must produce the same RDF as
   before in all three formats. An encoding failure must return nonzero before
   any normal RDF stdout. `sd_view_ontology` must inherit the same behavior via
   `sd_view_agent` without a second implementation.

   **Regression tests:** With a fixed test `AGENT_ID`, cover plain text,
   `ACME "Community"`, backslashes, tabs, newlines and the exact multiline
   injection input from the review. Require status 0, exactly one `foaf:name`
   value equal to the original string, no `<urn:injected>` triple and no
   truncation to `"ACME"`. Exercise every output format and parse Turtle and
   RDF/XML back to N-Triples for the same value assertion. Repeat the injection
   case through `sd_view_ontology`. Stub an encoder failure and require nonzero
   status with empty stdout. Retain the valid default-agent control.

3. **Fix M1, “A nonexistent module is reported with status 0, and paths bypass
   module validation,” and localize L1's `command` variable.**

   **Implementation:** In
   [`sd_view_module`](../modules/view#L54-L69), preserve the separate empty-name
   diagnostic, then call `sd_validate_module_name` before constructing a path.
   Require the selected `$SDAAS_INSTALL_DIR/$MODULE` target to be a readable
   regular file and return a logged nonzero error when it is absent or invalid.
   Keep module inspection restricted to that installed path. Replace the
   unscoped `command` loop variable with a local, module-specific variable.

   Retain the current recognized function declaration syntax and output
   `name()` lines, but do not let extraction failures disappear through command
   substitution or a pipeline. A single `awk` matcher with its output and status
   captured before printing is a focused way to remove the `grep | awk | sed`
   pipeline; another construction is acceptable only if it propagates tool
   errors and preserves an existing module with no matching declarations as a
   distinct case from a nonexistent file.

   **Compatibility:** Valid modules must list the same commands in the same
   order. Missing arguments and empty names remain errors. This plan does not
   switch the command to active `$HOME/modules` overrides; that separate
   semantic question is recorded below.

   **Regression tests:** Through public `sd view module` dispatch, require the
   six current `sd_view_*()` names and status 0 for `view`. Require nonzero
   status, empty stdout and a useful diagnostic for `does-not-exist` and
   `../../workspace/modules/view`. Keep separate missing-argument, empty-name
   and extra-argument cases. Add an existing temporary module with no matching
   functions and require the current empty-success behavior: status 0 with
   empty stdout and stderr, clearly distinct from a missing file. In the
   same-shell L1 test
   below, verify that a caller's `command` sentinel survives.

4. **Fix M2, “Configuration values are interpreted as `printf` format
   strings,” and localize L1's `var` variable.**

   **Implementation:** In
   [`_view_config_compgen`](../modules/view#L17-L25), declare `var` local and use
   a constant format with explicit arguments:
   `printf '%s="%s"\n' "$var" "${!var}"`. Keep the existing `compgen` prefixes,
   order and `NAME="value"` display convention. A `while IFS= read -r` loop is
   suitable for variable names. Do not use the value as a format string and do
   not introduce `%q` as part of this defect fix.

   **Compatibility:** Ordinary values must remain byte-for-byte identical.
   Percent conversions and backslash sequences must now be displayed literally.
   Real newlines, quotes and shell round-trip serialization are not redefined by
   this step; see the open decision below.

   **Regression tests:** With unique `SDAAS_REVIEW_*` variables, compare helper
   output byte for byte for `100%s/%d/%%/\n` and an ordinary control. Assert
   status 0 and empty stderr. Include several percent conversions in one value
   so a fixed first conversion cannot hide later corruption. Verify that a
   pre-existing caller `var` retains its value after `sd_view_config`.

5. **Complete L1, “Public commands overwrite caller variables and a generic
   function,” with same-shell regression coverage.**

   The source changes are intentionally distributed across steps 1, 3 and 4 so
   each finding is fixed at its owner. Do not add a parallel state-management
   mechanism. Confirm there are no remaining unscoped `var`, `command`, `file`
   or generic `get_triples` writes in the reviewed paths.

   **Regression test:** In one child Bash process, source core and `view`, set
   `var`, `command` and `file` sentinels, and define a sentinel `get_triples`
   function. Sequentially invoke `sd_view_config`, `sd_view_module view` and
   `sd_view_ontology`, redirecting their normal payloads to files. Require all
   statuses to be successful, all variable sentinels to remain unchanged, and
   the sentinel function to produce its original output afterward. This must be
   one shell: separate Bats `run` calls would hide the defect by isolating
   state.

6. **Fix L2, “`version`, `agent` and `ontology` silently ignore operands.”**

   **Implementation:** Add the existing `sd_log -p ERROR "extra parameters
   found"` convention and a nonzero return to
   [`sd_view_version`](../modules/view#L73-L75). In
   [`sd_view_agent`](../modules/view#L80-L88) and
   [`sd_view_ontology`](../modules/view#L104-L112), require zero remaining
   arguments immediately after `shift $((OPTIND-1))` and before encoding,
   discovery or RDF output. Preserve existing `getopts` handling and
   `sd_validate` for `output_format`.

   **Compatibility:** Valid no-operand calls and all valid `-o` forms remain
   unchanged. Unknown options and invalid formats still fail through their
   existing paths. Any positional operand, including one followed by text that
   looks like an option, is rejected rather than ignored.

   **Regression tests:** Through public dispatch, require nonzero status, an
   ERROR diagnostic and no normal payload for one and multiple operands on all
   three functions. Include `sd view agent unexpected -o invalid` to ensure the
   leftover operand is not silently accepted. Retain controls for no operands,
   each valid output format and `sd view agent -o invalid`.

**Verification for the coding agent after implementation:** Run the following
from the repository root, using the already-running Compose service and no
image build:

```bash
bash -n modules/view
shellcheck --shell=bash --format=gcc modules/view
docker compose exec -T cli bats tests/unit/viewTest.bats
docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view version'
docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view agent -o ntriples >/dev/null'
docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view ontology -o ntriples >/dev/null'
git diff --check -- modules/view tests/unit/viewTest.bats
```

Require `bash -n`, every Bats test, all three public CLI probes and
`git diff --check` to pass. `sd view version` must print `4.3.0`; the two RDF
probes must return 0 with empty stderr. ShellCheck must no longer report the
addressed SC2059, SC2013, SC2155 or SC2086 diagnostics; the unrelated SC2236
module-guard note may remain unless separately cleaned up. Inspect the final
diff to ensure only the module and its unit tests implement this plan.

Do not run `tests/system/gettingStartedCETest.bats` against shared `kb`: it
executes `DROP ALL` and needs external DBpedia access. If an end-to-end
ontology-to-graph check is required, use a disposable store and report its
fixture and triple counts separately. Otherwise disclose that live store
coverage remains untested; the unit and public CLI checks above do not contact
`kb`.

**Open decisions and explicit boundaries:**

- **Zero RDF files:** The checkout does not specify whether an empty ontology
  directory should produce only the agent or fail. Preserve nonzero behavior
  for now. A maintainer must approve agent-only success before adding it as a
  feature or test expectation.
- **Configuration serialization:** This plan fixes the demonstrated formatting
  corruption but preserves human-readable `NAME="value"` output. If callers
  require output that Bash can source losslessly, specify quoting for real
  newlines, quotes, dollar signs and backticks in a separate change.
- **Installed versus active modules:** `view module` remains an inspector of
  the installed path after validation. Resolving `$HOME/modules` overrides or
  reporting both installed and active implementations needs a product decision
  and must not be bundled into M1.

No reviewed finding is otherwise deferred, and no implementation or new test
execution has been performed by this planning step.
