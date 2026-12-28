# Code review of `modules/view`

Reviewed [the complete view module](../modules/view) at `c7820e7` on
`dev/4.3.0`, including public dispatch, direct callers and the applicable Bats
tests. The working tree was clean before this report; there were no relevant
source or test differences. Line references refer to this revision.

**Fix ontology discovery and RDF literal generation first.** A directory scan
can currently succeed after omitting an unreadable subtree, and a configured
agent signature can become additional RDF triples rather than one literal.
Both cases can make a consumer accept data that does not represent the intended
ontology. Multiple input files also make `sd view ontology` fail altogether.

## High priority — wrong or incomplete RDF

### H1. Ontology discovery can silently omit files and cannot iterate multiple files

[`sd_view_ontology`](../modules/view#L103-L124) stores newline-separated `find`
output in a scalar named `files_array`. Expanding that scalar as
`"${files_array[@]}"` still produces **one** word, so two valid paths become one
nonexistent filename at [the conversion call](../modules/view#L115-L118).
The unquoted `$SDAAS_ETC` also permits word splitting and glob expansion.

The `local ...=$(find ...)` declaration masks `find`'s status. If `find` prints
one accessible file and then fails on another subtree, conversion proceeds with
only the accessible file. The final pipeline succeeds and the command returns
0 despite incomplete discovery.

Isolated fixtures used absolute Turtle triples and replaced only
`sd_view_agent` with the deterministic triple `<urn:agent> <urn:p> <urn:o> .`.
No store was contacted.

| Fixture | Current status | Exact stdout, one triple per line | Stderr |
| --- | --- | --- | --- |
| One file containing `<urn:one>` | 0 | `<urn:one> <urn:p> <urn:o> .`<br>`<urn:agent> <urn:p> <urn:o> .` | Empty |
| Two files containing `<urn:two:a>` and `<urn:two:b>` | 2 | Empty | Rapper tried to resolve the two newline-separated paths as one URI, then `sd_abort` logged CRITICAL |
| One readable `<urn:partial>` file plus an unreadable directory containing `<urn:hidden>` | 0 | `<urn:partial> <urn:p> <urn:o> .`<br>`<urn:agent> <urn:p> <urn:o> .` | `find: '$tmp/partial/locked': Permission denied` |

The first case is the passing control. In the second case the expected result
is both input triples plus the agent triple with status 0. In the third, a
caller must receive a nonzero status rather than an apparently complete partial
ontology; streaming already-emitted bytes cannot be recalled, but conversion
must not begin before discovery has succeeded.

**Fix discovery before entering the RDF pipeline.** Quote `"$SDAAS_ETC"`,
capture and check `find`'s real exit status, and read NUL-delimited paths into
an actual array (or use an equivalent status-preserving iteration). Declare the
loop filename local. Process every discovered file exactly once, retain the
existing `PIPESTATUS` check, and do not hide discovery errors behind `local` or
process substitution. Avoid changing output-format behavior.

**Add same-shell Bats probes with temporary directories.** Require one and two
files to emit their respective triples and status 0. Include spaces in a
filename. Make a subtree unreadable when running as an unprivileged user and
require nonzero status with no RDF stdout. Restore permissions during cleanup.
Also retain the existing failed-converter test. The default image has only one
RDF input (`/etc/sdaas/kees.rdf`), so current happy-path tests cannot expose the
iteration defect.

A temporary function override using a NUL-delimited temporary manifest passed
the one-file control and emitted `<urn:two:a>`, `<urn:two:b>` and the agent with
status 0. For the unreadable subtree it returned 1, emitted no stdout and kept
the `find` diagnostic on stderr. This override existed only in a child shell.

### H2. `SDAAS_SIGNATURE` is inserted as Turtle source, not as a literal

[`sd_view_agent`](../modules/view#L78-L99) interpolates `SDAAS_SIGNATURE`
directly between double quotes in an unquoted here-document.
[`SDAAS_SIGNATURE` is configurable](../modules/core#L33), but quotes,
backslashes and newlines are not escaped. `sd_view_ontology` inherits this
behavior through [its `sd_view_agent` call](../modules/view#L119).

With `AGENT_ID=urn:review:agent`, the passing control
`SDAAS_SIGNATURE='ACME Community'` returned 0 and this literal, with no stderr:

```text
<urn:review:agent> <http://xmlns.com/foaf/0.1/name> "ACME Community" .
```

`SDAAS_SIGNATURE='ACME "Community"'` returned 1 with empty stdout and:

```text
rapper: Error - URI urn:review:agent:5 - syntax error at 'C'
rapper: Failed to parse file <stdin> turtle content
```

More seriously, this input returned **0 with empty stderr**:

```bash
SDAAS_SIGNATURE=$'ACME" .\n<urn:injected> <urn:p> <urn:o> .\n<urn:tail> <urn:p> "end'
sd_view_agent
```

In addition to the normal type and label triples, stdout contained exactly:

```text
<urn:review:agent> <http://xmlns.com/foaf/0.1/name> "ACME" .
<urn:injected> <urn:p> <urn:o> .
<urn:tail> <urn:p> "end" .
```

The supplied value must remain one `foaf:name` literal; it must not change the
RDF graph structure. The same injection can therefore enter ontology output
without a failing status.

**Encode the value as an RDF/Turtle string literal.** A focused implementation
can use the already-required `jq` runtime to JSON-encode the string; JSON's
string escapes used by `jq` are valid Turtle escapes. Keep the encoded quotes
in the generated Turtle and check encoding failure before starting the RDF
pipeline. Preserve all three output formats and pipeline status propagation.
`AGENT_ID` is generated by core in the normal startup path, so this review does
not claim that its normal value is attacker-controlled; validate it separately
if it becomes configurable.

**Regression-check content, not just status.** Cover plain text, quotes,
backslashes, tabs and newlines in every output format. Parse the result back
and require exactly the original literal. Reuse the injection input above and
require no `<urn:injected>` triple and no successful truncation to `"ACME"`.
Run the same cases through `sd view ontology`.

A temporary override using `jq -cn --arg value "$SDAAS_SIGNATURE" '$value'`
returned 0 for all three inputs above. Quotes and newlines remained inside one
N-Triples literal and the injected-triple count was zero in every case.

## Medium priority — incorrect command results

### M1. A nonexistent module is reported with status 0, and paths bypass module validation

[`sd_view_module`](../modules/view#L54-L69) checks only argument count and an
empty string. It neither validates the module name nor checks that the selected
file exists before executing `grep` inside command substitution. The `for`
loop performs no iterations after failed `grep`, and the function then returns
0. Path separators are also accepted, so this is not restricted to names under
`$SDAAS_INSTALL_DIR`.

| Public command | Status | Stdout | Stderr |
| --- | --- | --- | --- |
| `sd view module view` | 0 | The six expected `sd_view_*()` names | Empty |
| `sd view module does-not-exist` | **0** | Empty | `grep: /opt/sdaas/does-not-exist: No such file or directory` |
| `sd view module ''` | 1 | Empty | `No module name specified (try 'sd view modules')` |
| `sd view module ../../workspace/modules/view` | **0** | The six `sd_view_*()` names read outside `/opt/sdaas` | Empty |

The existing-module and empty-name cases are controls. A supplied name that
cannot be found must fail, just as a missing argument does; accepting traversal
also makes the command inspect an arbitrary readable path for matching text.
The probe demonstrates function-name disclosure only, not arbitrary file
content disclosure or code execution.

**Validate before extraction.** Apply `sd_validate_module_name`, construct the
installed-module path only after validation, and require a readable regular
file. Return a logged, nonzero error for an absent file. Then extract command
names without discarding unexpected tool failures. Keep the distinction
between an existing module with no matching functions and a nonexistent module
explicit in the implementation.

**Regression-check public dispatch.** Require status 0 and all six names for
`view`; nonzero status, empty stdout and a clear diagnostic for a nonexistent
name; and rejection of `../../workspace/modules/view`, empty input and extra
arguments. Keep the missing-argument test separate from the nonexistent-name
case.

### M2. Configuration values are interpreted as `printf` format strings

[`_view_config_compgen`](../modules/view#L17-L25) expands both the variable name
and value into `printf`'s first argument. Percent conversions and backslash
escapes in the value are therefore executed as formatting directives. This is
the behavior behind ShellCheck SC2059, not merely a style diagnostic.

With these exact shell values:

```bash
SDAAS_REVIEW_PLAIN='plain'
SDAAS_REVIEW_FORMAT='100%s/%d/%%/\n'
sd_view_config
```

the function returned 0 with empty stderr. The plain control was printed as
`SDAAS_REVIEW_PLAIN="plain"`, but the other value became two lines:

```text
SDAAS_REVIEW_FORMAT="100/0/%/
"
```

The required literal-preserving output for the current display convention is:

```text
SDAAS_REVIEW_FORMAT="100%s/%d/%%/\n"
```

**Use a constant format string**, for example
`printf '%s="%s"\n' "$var" "${!var}"`, and make `var` local. A temporary helper
override with that change printed both test values exactly as required and
returned 0 with empty stderr.

**Compare selected output byte for byte** for `%s`, `%d`, `%%`, backslash
sequences and an ordinary control value. Assert status 0 and empty stderr.
The current tests assert only that configuration has more than one output
line, so they cannot detect corruption.

No repository documentation says whether `sd view config` must be re-sourceable
by Bash. The minimal fix above preserves its current human-readable convention;
if round-trip shell serialization is required, escaping quotes, dollar signs
and real newlines needs a separately specified format rather than an incidental
change to `%q`.

## Low priority — shell state and interface consistency

### L1. Public commands overwrite caller variables and a generic function

The loops in [`sd_view_config`](../modules/view#L17-L25) and
[`sd_view_module`](../modules/view#L54-L69) use undeclared `var` and `command`.
In a single sourced shell, `var=KEEP_VAR` became `STORE_TYPE` after
`sd_view_config`, and `command=KEEP_COMMAND` became `sd_view_ontology` after
`sd_view_module view`.

Every ontology call also defines a global function named
[`get_triples`](../modules/view#L114-L120). A pre-existing `get_triples` that
printed `ORIGINAL` was replaced by the ontology producer after
`sd_view_ontology`. The producer's `file` assignment occurs in the pipeline
subshell in the observed default Bash execution, so this probe did **not**
reproduce a parent-shell `file` change.

This state leakage matters because the CLI is also an interactive sourced Bash
environment. Bats `run` isolates each current test and cannot detect these
cross-call effects.

**Declare loop variables local and avoid a generic global producer.** A grouped
producer inside `sd_view_ontology`, with outer local state, preserves pipeline
handling without redefining `get_triples`. At minimum, namespace helpers and
localize every temporary variable.

**Test several calls in one child shell.** Set sentinel variables and a
sentinel `get_triples` function, invoke all three commands sequentially, and
require the sentinels to remain unchanged. Keep output redirections outside the
assertions so failures cannot be hidden by later commands.

### L2. `version`, `agent` and `ontology` silently ignore operands

[`sd_view_version`](../modules/view#L73-L75) performs no argument check.
[`sd_view_agent`](../modules/view#L80-L88) and
[`sd_view_ontology`](../modules/view#L104-L112) shift parsed options but never
require that no operands remain.

`sd view version unexpected`, `sd view agent unexpected` and
`sd view ontology unexpected` each returned 0 with their normal stdout and
empty stderr. Thus a misplaced argument, or options following that argument,
can be ignored. The control `sd view agent -o invalid` correctly returned 1 and
logged the invalid `output_format`.

**Reject leftover operands.** Require `$# -eq 0` in `version` and immediately
after option parsing in `agent` and `ontology`, using the existing `sd_log`
error convention. Apply the same count check to zero and multiple operands.

**Add public CLI tests** requiring nonzero status, an ERROR diagnostic and no
normal payload for extra operands. Retain valid-option and invalid-option
controls so the new count check does not mask option validation.

## Dispatch, dependencies and existing coverage

- [`bin/sdaas`](../bin/sdaas#L7-L14) sources core for noninteractive commands.
  [`sd`](../modules/core#L310-L368) validates the public module/function names,
  loads `view` through `sd_include`, dynamically constructs `sd_view_*`, and
  returns the handler status. The reviewed commands were exercised through
  this public path as well as by direct function calls.
- [`sd_include`](../modules/core#L209-L255) prefers `$HOME/modules/view` and
  falls back to `$SDAAS_INSTALL_DIR/view`. In the running container those were
  `/workspace/modules/view` and `/opt/sdaas/view`; their SHA-256 hashes were
  both `50a045998fd6e495b3d6f80d2c89d9041e6efb3557268f72497340a6ac5ab0a4`.
  Probes therefore exercised the reviewed source regardless of that choice.
- `view` depends on core logging, validation, module-name checks, abort and
  pipeline-status helpers, plus `sd_rapper` and external `find`, `grep`, `awk`
  and `sed`. It does not call a store driver. The only non-test downstream
  caller found is the ontology-to-graph pipeline in
  [`gettingStartedCETest.bats`](../tests/system/gettingStartedCETest.bats#L34-L42).
- [`viewTest.bats`](../tests/unit/viewTest.bats) covers ordinary output shapes,
  missing `module` arguments, extra arguments for `config`/`modules`, all
  ontology output formats, and failed ontology producer propagation. It does
  not cover any H1, H2, M1, M2, L1 or L2 trigger. The current
  [`PIPESTATUS` check](../modules/view#L123) correctly returned the injected
  producer status 2, and unit test 12 passed; the earlier cross-module concern
  about losing that particular status is not reproduced at this revision.

## Verification

All Compose commands used the already-running `cli` service; no image build or
concurrent build was started. The container was Ubuntu 26.04.1 LTS with Bash
5.3.9, Bats 1.13.0 and rapper 2.0.16. Host ShellCheck was 0.9.0.

| Command | Result |
| --- | --- |
| `bash -n modules/view` | Passed, status 0 |
| `shellcheck --shell=bash --format=gcc modules/view` | Status 1: SC2236 at line 1, SC2059 at line 19, SC2013 at line 66, and SC2155 plus SC2086 at line 115 |
| `docker compose exec -T cli bats tests/unit/viewTest.bats` | **12/12 passed** |
| `docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view version'` | Status 0, stdout `4.3.0`, empty stderr |
| Focused child-shell fixture probes | H1, H2, M1, M2, L1 and L2 reproduced with the controls described above |
| Temporary child-shell overrides | H1, H2 and M2 candidate approaches produced the recorded expected results; no repository source was changed |

The destructive system suite was deliberately **not run**: it executes `DROP
ALL` and downloads DBpedia data, while other module agents share `kb`.
Consequently this review did not measure store side effects or revalidate the
live ontology-to-graph load. No functional suite specifically targets `view`.
The probes covered local stdout, stderr and status only. Temporary overrides
were not a substitute for adding the regression tests or implementing fixes.

The behavior for an ontology directory containing no RDF files is unspecified
in the checkout and was not used to classify a finding. Likewise, whether
`view module` should describe installed modules or an active `$HOME/modules`
override remains a separate product question; M1 requires only safe validation
of the currently selected installed path.
