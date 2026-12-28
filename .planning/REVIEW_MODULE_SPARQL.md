# Code review of `modules/sparql`

## Scope and revision

Reviewed [the complete SPARQL module](../modules/sparql) at `c7820e7` on
`dev/4.3.0`, including command dispatch through `sd`, the `driver`, `w3c` and
`testdriver` boundaries, direct and dynamic callers, and the applicable unit,
functional and system Bats tests. Line references refer to that revision. The
original review began with a clean checkout. The follow-up security refresh
found only untracked planning documents from parallel module work; the SPARQL
source and applicable tests still had no staged or unstaged differences.

**Remove shell evaluation from context parsing before touching a store.** All
six `eval "declare …"` sites execute command separators and command
substitutions with status 0, after which the driver still runs. Empty
declarations also dump shell variables, and malformed declarations fall back to
`STORE`; for `update`, that can turn configuration text into code execution,
information disclosure or a write to the default store. These are distinct from
the later first-row CSV defect, where a large successful `csv-1` or `csv-f1`
query prints the requested result but returns 141.

## High priority — context code execution, fail-open behavior and wrong status

### H1. Context declarations execute arbitrary shell commands

The default-context evaluations at [`update:16`](../modules/sparql#L16),
[`query:34`](../modules/sparql#L34) and [`graph:80`](../modules/sparql#L80), and
the `-D` evaluations at [`update:20`](../modules/sparql#L20),
[`query:39`](../modules/sparql#L39) and [`graph:85`](../modules/sparql#L85),
interpolate caller-controlled text into `eval "declare …"`. This is shell
execution, not declaration-value parsing. Public dispatch through
[`sd`](../modules/core#L310) reaches the same functions.

Two literal payload families were tested through **every function and both
context sources**:

```bash
# Command separator
sid=STORE; printf separator > "$MARKER"

# Command substitution
sid=STORE$(printf substitution > "$MARKER")
```

For `-D`, the payload was one quoted argument before the graph operand, for
example `sd sparql graph -a PUT -D "$payload" urn:test:graph`. For the default
path, the same literal was assigned to `SD_DEFAULT_CONTEXT` for the public `sd`
invocation. Fresh sanitized child shells used a temporary marker and replaced
`sd_driver_update`, `sd_driver_query` and `sd_driver_load` with successful
sentinel stubs; no RDF store was contacted.

| Function | Context source | Status | Stdout for either payload | Separator marker | Substitution marker | Driver calls |
| --- | --- | ---: | --- | --- | --- | ---: |
| update | `-D` | **0** | `DRIVER:update:STORE\n` | `separator` created | `substitution` created | 1 |
| update | `SD_DEFAULT_CONTEXT` | **0** | `DRIVER:update:STORE\n` | `separator` created | `substitution` created | 1 |
| query | `-D` | **0** | `DRIVER:query:STORE:application/sparql-results+xml\n` | `separator` created | `substitution` created | 1 |
| query | `SD_DEFAULT_CONTEXT` | **0** | `DRIVER:query:STORE:application/sparql-results+xml\n` | `separator` created | `substitution` created | 1 |
| graph | `-D` | **0** | `DRIVER:load:STORE:PUT:urn:test:graph\n` | `separator` created | `substitution` created | 1 |
| graph | `SD_DEFAULT_CONTEXT` | **0** | `DRIVER:load:STORE:PUT:urn:test:graph\n` | `separator` created | `substitution` created | 1 |

Stderr was empty in all 12 execution cases. Valid `sid=STORE` controls through
both sources returned the same function-specific stdout with one driver call
but no marker. Invalid-option (`-x`) controls for all three functions returned
1, produced no stdout or marker, and made **zero** driver calls, confirming that
the no-driver assertion is observable. Thus successful command execution is not
a marker-harness false positive and is not dependent on a driver failure.

**Expected:** context declarations select values without executing commands.
**Observed:** arbitrary shell side effects run with the CLI user's privileges,
and the successful driver result conceals them. A caller or service that forwards
untrusted context text therefore crosses a code-execution boundary. These probes
do not establish a remote entry point; deployment exploitability depends on who
can influence `-D` or runtime configuration. The declaration-only contract does
not, however, make such execution acceptable.

**Focused fix:** replace all six evaluations with a non-evaluating context
parser. Accept only explicitly supported keys, split a single declaration into
key and literal value without shell expansion, validate nonempty values with
conservative per-key grammars, and assign directly. Invalid or unsupported input
must return before driver validation or dispatch. Merely adding
`eval … || return` is **not** a fix for H1: both injected forms complete with
status 0 after creating the marker.

A temporary override tested a parser allowing `sid` for all commands,
`output_format` and the documented `out_format` alias for query, and
`accrual_method` for graph. It split on the first `=`, rejected unsupported keys
and unsafe value characters, and used direct `printf -v` assignment only after
key allowlisting. All 12 injected cases returned 1 with empty stdout, no marker
and zero driver calls. Valid SID declarations through both sources still called
the stub once; `output_format=csv`, `out_format=csv`, an unusual URI-like SID and
`accrual_method=PUT` controls also passed. An earlier literal-assignment-only
probe prevented marker creation but incorrectly reached the driver with the
payload as a literal SID; it was rejected as insufficient and is not the basis
for this proposed fix.

**Regression check:** parameterize all three functions over both context sources
and both payload families. Require nonzero status, no marker, empty stdout and
zero driver calls. Keep valid controls for every supported key and option-order
precedence. If undocumented generic or multi-declaration strings are external
compatibility requirements, specify and safely parse them separately; do not
retain `eval` for compatibility.

### H2. Malformed and empty declarations fail open, including variable disclosure

The same six evaluations discard declaration status. A Bash syntax/identifier
failure does not stop the later driver calls at
[`update:26`](../modules/sparql#L26), [`query:61–73`](../modules/sparql#L61) and
[`graph:101`](../modules/sparql#L101). This differs from H1: H1 concerns
successful injected commands, while H2 concerns rejected or empty declarations
that still permit an operation.

The refreshed matrix used `1sid=MYSTORE` through each source. All six cases
returned **0**, created no marker and invoked the default-store stub once:

| Function | Source | Stdout | Stderr |
| --- | --- | --- | --- |
| update | `-D` | `DRIVER:update:STORE\n` | Invalid identifier at line 20 |
| update | `SD_DEFAULT_CONTEXT` | `DRIVER:update:STORE\n` | Invalid identifier at line 16 |
| query | `-D` | `DRIVER:query:STORE:application/sparql-results+xml\n` | Invalid identifier at line 39 |
| query | `SD_DEFAULT_CONTEXT` | `DRIVER:query:STORE:application/sparql-results+xml\n` | Invalid identifier at line 34 |
| graph | `-D` | `DRIVER:load:STORE:PUT:urn:test:graph\n` | Invalid identifier at line 85 |
| graph | `SD_DEFAULT_CONTEXT` | `DRIVER:load:STORE:PUT:urn:test:graph\n` | Invalid identifier at line 80 |

The original `testdriver` control using valid `sid=MYSTORE` selected `MYSTORE`;
the malformed form selected `STORE`. A comma is not used as malformed-declaration
evidence: Bash accepts `sid=MYSTORE,` as an assignment whose value contains the
comma, after which driver validation rejects that store ID.

Empty declarations are independently harmful because `eval "declare "` runs
`declare` with no arguments, which prints shell variables and returns success.
With sanitized environments containing only required CLI variables and the
planted value `SPARQL_REVIEW_SECRET=do-not-disclose`, all six empty-context cases
returned **0**, emitted that exact variable line in stdout, emitted no stderr,
created no marker and still called the driver once:

| Function | Source | Observed stdout bytes, including driver trace |
| --- | --- | ---: |
| update | `-D ''` | 18,203 |
| update | Empty `SD_DEFAULT_CONTEXT` at invocation | 18,196 |
| query | `-D ''` | 18,246 |
| query | Empty `SD_DEFAULT_CONTEXT` at invocation | 18,247 |
| graph | `-D ''` | 18,241 |
| graph | Empty `SD_DEFAULT_CONTEXT` at invocation | 18,232 |

Byte counts depend on shell state; the invariant reproduced behavior is the
variable dump, planted secret and subsequent driver trace. For an initially
empty process environment, core's `${SD_DEFAULT_CONTEXT:-sid=STORE}` default
would replace the empty value during startup. The empty-default reproduction
sets it empty for invocation after core has loaded, as can happen in an
interactive shell or runtime configuration update. Nonempty malicious defaults
are retained by core and reach the same evaluation path directly.

**Expected:** malformed or empty context returns nonzero, emits no variable
contents and performs no driver operation. **Observed:** syntax errors fall back
to `STORE`, and empty input can disclose configuration or credentials in command
output/logs before the operation. With the real W3C driver, the update path can
write to the default store; no live-store operation was attempted.

**Focused fix:** have H1's non-evaluating parser reject empty, malformed and
unsupported declarations and return immediately. Checking `eval` status alone
would address only some malformed inputs: injected commands can return 0, and
empty `declare` both returns 0 and dumps variables.

The final temporary parser probe rejected all 12 empty/malformed cases with
status 1, empty stdout, no planted-secret output, no marker and zero driver
calls, while valid controls succeeded once. **Regression check:** combine these
12 cases with H1's 12 execution cases. Assert no default-store fallback and no
secret text in stdout or stderr; retain valid default/`-D` controls and the
existing [`test_sid`](../tests/unit/sparqlTest.bats#L20) precedence cases.

### H3. `csv-1` and `csv-f1` turn intentional early consumption into status 141

The [`csv-1` and `csv-f1` pipelines](../modules/sparql#L63) insert
`csvtool head 2 -` before selecting the first data row. Once that process has
read two CSV records, it exits and closes its input. A producer with more data
than the pipe buffer receives SIGPIPE. The final
[`PIPESTATUS` handling](../modules/sparql#L73) correctly reports that producer
failure, but this pipeline created the failure itself.

An isolated test driver emitted one header plus 200,000 rows (3,800,000 bytes):

```text
subject,object
urn:s:000000,urn:o
...
```

The original and refreshed probes observed:

| Format | Stdout | Bytes / lines | Final status | Raw `PIPESTATUS` |
| --- | --- | --- | ---: | --- |
| `csv-1` | `urn:s:000000,urn:o\n` | 19 / 1 | **141** | `141 0 0` |
| `csv-f1` | `urn:s:000000\n` | 13 / 1 | **141** | `141 0 0 0` |
| `csv-h` control | All 200,000 data rows, header removed | 3,800,000 / 200,000 | **0** | Not separately captured |

There was no stderr output. The small fixtures in the
[current unit test](../tests/unit/sparqlTest.bats#L111) pass because the complete
producer output fits before the early close becomes visible. With a large
result, callers receive the correct requested value and a failure status, which
can trigger misleading error handling or retries.

**Focused fix:** ensure that early selection does not leave the upstream writer
with an unread pipe. One approach is a small pipeline helper that captures the
`csvtool head 2` status, drains its remaining stdin, and returns the head/drain
status while the outer function continues to check every `PIPESTATUS` element.
Spooling before selection is another option, with an explicit disk/memory and
cleanup trade-off. Do not silently discard all 141 statuses, because that would
also hide genuine producer failures.

A temporary function override tested the drain approach without editing the
module. Both large cases returned **0** with byte-identical expected stdout. In
a failure control, a producer emitted a valid result and returned 23; the
modified pipeline statuses were `23 0 0` and the final status remained **23**.
This was a probe only, not a committed implementation.

**Regression check:** use output substantially larger than the pipe buffer, not
just three lines. Require exact stdout and status 0 for both formats, retain the
small fixtures and `csv-h` control, and inject producer status 23 to prove that
the fix does not mask a real failure. Also exercise malformed CSV so a
`csvtool` error still propagates.

## Medium priority — accepted inputs and output selection

### M1. Every string beginning with `csv` is accepted as a supported format

The media-type case uses [`csv*`](../modules/sparql#L47), while the processing
case recognizes only the four documented variants at
[lines 62–64](../modules/sparql#L62). Any other `csv…` value falls through to
the [unprocessed driver call](../modules/sparql#L71).

With `testdriver`, `sd_sparql_query -o csv-unsupported` returned **0** and
selected `text/csv`; stdout was `STORE\nSTORE text/csv`. The `csv` control also
returned 0, while the non-CSV unknown value `yaml` returned **1**, emitted
`format yaml not supported`, and did not reach the driver. The refreshed public
probe with a direct driver sentinel likewise returned 0 and printed
`DRIVER:query:STORE:text/csv`. The documented
[format list](https://linkeddata.center/sdaas/reference/sd_sparql_query) does
not include arbitrary `csv…` names.

This makes typos silently return a different representation—for example, an
unknown `csv-h…` spelling retains the header instead of applying the requested
transformation.

**Focused fix:** replace `csv*` with the exact alternatives
`csv|csv-h|csv-1|csv-f1`. **Regression check:** cover all four valid variants
and reject at least `csv-unsupported`, `csv-hx` and `csv-2` with status 1, no
stdout and no driver invocation.

### M2. The documented `out_format` context key does not select the output format

The implementation declares [`output_format`](../modules/sparql#L33), but the
public reference documents `-D "out_format=csv"` in both the option description
and an example. Because arbitrary declaration names are accepted, the
documented spelling succeeds without affecting the query.

The isolated media-type controls returned:

| Call | Status | Selected media type in test-driver stdout |
| --- | ---: | --- |
| `sd_sparql_query -D 'out_format=csv'` | 0 | `application/sparql-results+xml` |
| `sd_sparql_query -D 'output_format=csv'` | 0 | `text/csv` |

The refreshed public sentinel probe reproduced the same two media types. Thus
the documented invocation silently produces the default XML result instead of
CSV. This is a reproduced implementation/documentation mismatch, not proof of
which spelling must be canonical.

**Focused fix:** decide and test the public key. Prefer accepting the documented
`out_format`; retaining `output_format` as a compatibility alias avoids breaking
existing callers. H1's allowlisted parser provides a safe place to normalize the
alias. If the implementation spelling is declared canonical instead, correct
the public reference and examples. Define precedence when either key is combined
with `-o` and when both keys are present.

**Regression check:** assert the driver media type for the chosen key through
`-D` and `SD_DEFAULT_CONTEXT`, with `-o csv` as a passing control. Include the
precedence decision and reject an unsupported value regardless of which valid
key supplied it.

## Low priority — argument validation

### L1. Unexpected positional arguments are silently discarded

The public synopses accept no positional statement for `update` or `query`, and
at most one graph URI for `graph`. The implementation does not enforce those
arities: [`update`](../modules/sparql#L17) does not even shift parsed options,
[`query`](../modules/sparql#L42) shifts but never checks `$#`, and
[`graph`](../modules/sparql#L89) reads only `$1`.

Isolated calls produced:

| Call | Status | Effect shown by stdout |
| --- | ---: | --- |
| `sd_sparql_update unexpected` | 0 | Default-store update invoked |
| `sd_sparql_query -o csv unexpected` | 0 | Default-store CSV query invoked |
| `sd_sparql_graph -a PUT urn:graph:first urn:graph:second` | 0 | Only `urn:graph:first` loaded |

The refreshed public sentinel probes reproduced all three outcomes. A typo can
therefore perform an operation while appearing to accept an argument that was
ignored. The current query SID test also passes an unused
[`"STATEMENT"` argument](../tests/unit/sparqlTest.bats#L67), although the public
contract supplies the statement on stdin and the driver never receives that
argument. The initial follow-up harness also demonstrated why options after the
graph operand are outside the parsed option sequence; those invalid probe rows
were discarded rather than treated as context-test negatives.

**Focused fix:** shift options in `update`, then reject remaining operands for
`update` and `query` and more than one for `graph` before any driver call. If a
positional statement is intended for compatibility, define and implement it
instead of discarding it.

**Regression check:** require nonzero status, a usage diagnostic and zero driver
calls for each extra-argument case. Retain valid explicit-graph and stdin
controls; adjust the SID helper so it no longer treats an ignored query operand
as required behavior.

## Verification and coverage

The already-running Compose `cli` service was used without an image build. It
ran Bash 5.3.9 and Bats 1.13.0 on Ubuntu 26.04. `$HOME` was `/workspace/`, so
`sd_include` preferred the mounted checkout; `modules/sparql` and
`$SDAAS_INSTALL_DIR/sparql` also compared byte-for-byte equal. Host ShellCheck
was version 0.9.0.

Commands run in both the original review and the follow-up refresh included:

```bash
bash -n modules/sparql
shellcheck --shell=bash --format=gcc modules/sparql
docker compose exec -T cli bats tests/unit/sparqlTest.bats
docker compose exec -T cli bash -c \
  'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd sparql query -o csv'
```

For the last command, the shell set `STORE=http://dummy.example.org/sparql` and
`STORE_TYPE=testdriver` before dispatch. It returned 0 and printed the expected
validation/query trace (`STORE`, then `STORE text/csv`). All **12 of 12** tests in
`tests/unit/sparqlTest.bats` passed again in the refresh. `bash -n` passed.
ShellCheck returned 1 for one style diagnostic, SC2236 on the module guard at
line 1 (`Use -n instead of ! -z`); no additional diagnostics were reported for
this module.

The corrected original-behavior matrix contained 33 cases: six valid context
controls, three invalid-option no-driver controls, and 24 injection, empty or
malformed cases covering every function/source combination. It reproduced 12
command-execution markers, six variable disclosures and six malformed-context
default-store operations. A harness version that placed graph `-D` arguments
after the graph URI was discarded; the final matrix placed every option before
that operand.

The final non-evaluating temporary-override matrix contained 37 cases. All 24
injected, empty or malformed cases returned 1 with no marker, no variable dump
and no driver call; all valid and invalid-option controls met their expected
status and driver-count assertions. Temporary files were created under
`/tmp/opencode` inside the Compose container and removed afterward. Sanitized
`env -i` child environments prevented unrelated host or container variables from
appearing in disclosure output. The initial literal-only parser probe was not
counted as a passing fix because it allowed malicious text as a literal SID and
reached the driver; the final per-key validation closed that path.

Other focused probes ran in disposable Bash processes in the same Compose
service, using driver sentinels, `testdriver`, function stubs and generated CSV
only. They did not contact `kb`. A media-type matrix confirmed the existing
`xml`, `csv`, `csv-h`, `tsl`, `json`, `ntriples`, `turtle` and `rdfxml` mappings
through the stub; the ASK/test mappings are exercised by the passing unit suite.
The refresh also reproduced H3, M1, M2 and L1 without changing their expected
outputs.

The functional SPARQL suite was deliberately **not run**: its
[`setup` erases `STORE`](../tests/functional/sparqlTest.bats#L21), and later
cases mutate that shared store while other module reviews run in parallel. The
system getting-started suite was not run for the same store-safety reason and
because it requires external DBpedia access. Consequently, live-store content
negotiation, update/graph effects and retry interactions remain outside this
review's dynamic coverage. The three shortcut functions at
[lines 108–110](../modules/sparql#L108) were traced through `sd sparql query`
but have no direct unit coverage. Existing unit tests do not cover command
execution, empty declarations, variable disclosure or no-driver failure paths.
No source or test files were modified.
