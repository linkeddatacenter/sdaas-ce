# Code review of `modules/w3c`

Reviewed the complete [W3C driver](../modules/w3c) at `c7820e7` on
`dev/4.3.0`, including dynamic dispatch through `sd`, `sd_include`, the driver,
SPARQL and store callers, and the applicable Bats tests. The working tree was
clean at the start of the review. Line references refer to this revision.

**Make graph loading safe first.** A graph argument can become additional
SPARQL update operations, and a final N-Triples line without a newline is
silently discarded. Then make `sd store size` reject responses that do not
contain a count. The lower-priority cleanup is to stop graph loading from
replacing a caller-owned Bash function.

## High priority — unintended updates and silent data loss

### H1. A graph name can inject additional SPARQL updates

[`sd_w3c_load`](../modules/w3c#L52-L73) interpolates `_sd_graph` directly into
SPARQL source at [lines 61 and 63](../modules/w3c#L59-L64). The public caller's
only graph check is a scheme-prefix match in
[`sd_driver_load`](../modules/driver#L83-L90), so a value beginning with `urn:`
can also contain IRI delimiters and update syntax.

The isolated POST probe used this graph argument:

```text
urn:g> { <urn:old> <urn:p> <urn:o> } }; DROP SILENT ALL; INSERT DATA { GRAPH <urn:g2
```

With stdin `<urn:s> <urn:p> <urn:o> .\n`, the public command returned **0**,
stdout and stderr were empty, and the loopback fixture received one request
with this syntactically valid update sequence:

```sparql
INSERT DATA{ GRAPH <urn:g> { <urn:old> <urn:p> <urn:o> } }; DROP SILENT ALL; INSERT DATA { GRAPH <urn:g2> {
<urn:s> <urn:p> <urn:o> .
}}
```

The fixture returned 200 without executing SPARQL, so no destructive update was
performed during this reproduction. A real store would be asked to insert a
triple, drop all graphs, and perform the final insert. The ordinary graph
`urn:g` was the passing control: status 0, empty stdout/stderr, one request,
and only the expected `INSERT DATA` operation.

This is not a privilege escalation for an interactive user who can already run
`sd sparql update`. It is unsafe data serialization when graph names come from
another process or user, and invalid IRIs can cause unintended operations
instead of a validation error. PUT has an additional interpolation point and is
affected by the same missing boundary check.

**Reject or safely encode the graph as exactly one SPARQL `IRIREF` before
constructing the update.** A narrow fix in `sd_w3c_load` can reject `IRIREF`
delimiters, whitespace and control characters, log an error, and return
nonzero before consuming stdin or sending HTTP. Do not rely on the driver's
prefix-only validation. Preserve valid absolute HTTP, HTTPS, FTP, file and URN
graph identifiers.

**Regression check:** use a real-curl loopback fixture for both POST and PUT.
The injection input above must produce nonzero status, an error on stderr,
empty stdout and **zero requests**. Ordinary graphs must still produce the
expected update. Add cases for every character the chosen guard rejects and
for valid percent-encoded and non-ASCII IRIs that must remain accepted.

A temporary in-memory override with a delimiter/whitespace guard changed the
injection probe to **status 2**, an `Invalid graph IRI` error and no request.
The ordinary graph still succeeded. This was a probe, not a source change.

### H2. An unterminated final N-Triples line is treated as an empty stream

The condition at [`modules/w3c:66`](../modules/w3c#L66-L72) uses only the status
of `read`. Bash `read` returns nonzero at EOF when the final line has no newline
even though it assigns the bytes it read. The code therefore discards a
nonempty `_sd_first_line` and takes the successful empty-stream branch.

The public POST graph command received exactly this stdin, with no final
newline:

```text
<urn:s> <urn:p> <urn:o> .
```

Observed result:

| Input | Status | Stdout | Stderr | Requests |
| --- | ---: | --- | --- | ---: |
| One triple, no final newline | 0 | Empty | `INFORMATIONAL ... No data stream, load skipped` | **0** |
| Same triple plus `\n` (control) | 0 | Empty | Empty | 1 |

The control request contained the expected graph insert. RDF 1.1 N-Triples
permits an optional final EOL, so the unterminated input can be valid. The
current behavior silently reports a successful load without transferring any
data. The existing graph test uses `printf "%s\n"` and cannot detect this case
([`tests/unit/w3cTest.bats:71`](../tests/unit/w3cTest.bats#L71-L81)).

**Distinguish EOF with no bytes from EOF after a partial last line.** Use the
usual `read ... || [[ -n "$_sd_first_line" ]]` condition, while retaining the
existing deliberate skip for a truly zero-byte stream. Keep `read -r` and send
the recovered first line through the same update path.

**Regression check:** give POST and PUT identical single-triple inputs with
and without the final newline. Both forms must send one request and equivalent
bodies. A zero-byte stream must retain its current status-0/no-request behavior;
a failed HTTP update must still return nonzero. The temporary override using
this condition loaded the unterminated triple with status 0, empty
stdout/stderr and one correct request.

## Medium priority — false successful results

### M1. `sd store size` accepts an empty or nonnumeric count

[`sd_w3c_size`](../modules/w3c#L77-L80) now preserves query and `csvtool`
statuses, but it never validates the response content. A SPARQL `COUNT` query
has exactly one solution with a nonnegative integer value. Empty output or a
nonnumeric value therefore indicates an invalid endpoint response, not a
successful size.

Each loopback case returned HTTP 200 and received one query request. Stderr was
empty in all three cases:

| Response body after the HTTP headers | Status | Stdout |
| --- | ---: | --- |
| Empty | **0** | Empty |
| `ntriples\nnot-a-number\n` | **0** | `not-a-number\n` |
| `ntriples\n0\n` (control) | 0 | `0\n` |

The first two outcomes can make automation believe a size was obtained when it
was not. A command substitution can silently receive an empty value, while a
later numeric consumer may fail far from the endpoint error. The current tests
cover a failed query status and a valid zero, but not malformed 200 responses
([`tests/unit/w3cTest.bats:142`](../tests/unit/w3cTest.bats#L142-L162)).

**Validate exactly one CSV result record and a nonnegative decimal integer
before publishing stdout.** Preserve the existing first-nonzero pipeline
status handling. A validating final stage can buffer only the single expected
count; it must not emit a valid-looking prefix before rejecting extra rows.
Log a useful error for malformed responses.

**Regression check:** retain the existing status-23 and valid-zero tests. Add
empty, nonnumeric, negative and multi-row 200 responses; each must return
nonzero with empty stdout. Require exact output and status 0 for `0` and a
large nonnegative count. No temporary size fix was tested in this review.

## Lower priority — caller shell state

### L1. Graph loading globally replaces `stream_data`

The nested declaration at [`modules/w3c:59`](../modules/w3c#L57-L64) still
defines a global Bash function with the generic name `stream_data`. When the
public command receives stdin by redirection rather than through a pipeline,
it runs in the caller's current shell and leaves that function replaced.

With the W3C module explicitly loaded and `sd_w3c_update` stubbed to consume
stdin, a caller-owned `stream_data` printed `caller-owned` before this command:

```bash
sd sparql graph -a POST urn:test:graph <<< "<urn:s> <urn:p> <urn:o> ."
```

It returned 0, after which `stream_data </dev/null` printed the driver's
`INSERT DATA{ GRAPH <> { ... }}` body instead of `caller-owned`. The pipeline
control `printf ... | sd sparql graph ...` preserved the caller function only
because this noninteractive Bash ran the final pipeline segment in a subshell;
that accident of invocation does not make the global definition safe.

**Build the producer in an anonymous group or subshell on the left side of the
existing update pipeline.** This avoids adding any global function and keeps
the module's dynamically scoped locals available to the producer. Merely
renaming the helper reduces collisions but still leaks module state.

**Regression check:** predefine `stream_data`, call the public command with a
file or here-string, and assert that the caller function is unchanged. Also
verify that no `stream_data` function appears when none existed and that PUT,
POST and failure statuses are unchanged. The temporary anonymous-producer
override preserved `caller-owned` after redirected input.

## Integration boundaries and open decisions

- **Meaning of store size across named graphs.** The query at
  [`modules/w3c:78`](../modules/w3c#L78) evaluates `?s ?p ?o` in the SPARQL
  default graph. The functional tests insert into a named graph and expect a
  total of one ([`tests/functional/storeTest.bats:25`](../tests/functional/storeTest.bats#L25-L30)),
  which matches the configured Blazegraph behavior. A standards-based endpoint
  whose default graph excludes named graphs can return a different total. This
  was not reproduced against a second store. Decide whether `sd store size`
  means default-graph size or all-store size before changing this query.
- **Zero-triple PUT semantics.** The zero-byte branch deliberately skips the
  update, whereas a blank first line reaches the PUT `DROP SILENT GRAPH` path.
  The intended behavior for replacing a graph with an empty document is not
  specified in the local documentation. Keep that decision separate from the
  narrow final-line fix.
- **Atomic query delivery.** The passing retry tests establish that HTTP error
  bodies are excluded. They do not establish all-or-nothing output for an
  interrupted 200 response; streamed stdout can already have reached a caller
  when curl reports an error. No requirement for atomic query output is
  assumed by this review.

## Verification and coverage

The already-running Ubuntu 26.04 Compose CLI used Bash 5.3.9 and curl 8.18.0.
`HOME` was `/workspace`, so repository modules took precedence through
`sd_include`. The installed and checkout copies of both `core` and `w3c` also
matched byte for byte (SHA-256 `a5d9348d…c5dcca6` and `d6130bae…915b4823`,
respectively). Host ShellCheck was version 0.9.0.

```bash
bash -n modules/w3c
shellcheck --shell=bash --format=gcc modules/w3c
docker compose exec -T cli bats tests/unit/w3cTest.bats
docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd w3c validate STORE'
```

- Bash syntax validation passed with status 0.
- ShellCheck returned 1 only for SC2236 at the include guard (style: use `-n`
  instead of `! -z`); it reported no diagnostic supporting the defects above.
- **All 8 W3C unit tests passed**, including the real-curl retry controls and
  size failure/zero cases. Each existing Bats `run` case checks `$status`.
- Public `sd w3c validate STORE` returned 0 with no output. The public SPARQL
  and store paths were exercised by the Bats suite and focused probes.
- Defect reproductions used disposable shells, function stubs and the existing
  Perl loopback HTTP fixture on random `127.0.0.1` ports. No image build was
  started and no functional or system suite was run: those suites erase or
  modify the shared `kb`, which other module agents may be using. Live-store
  redirect behavior, named-graph portability, interrupted 200 responses and
  PUT failure atomicity remain coverage gaps.

**Shared-store disclosure.** One shell-state probe omitted an isolated `STORE`
and also defined its update stub before late-loading `w3c`; module loading
replaced that stub. The probe consequently issued two successful POST graph
loads of `<urn:s> <urn:p> <urn:o> .` into `urn:test:graph` on the shared `kb`.
A subsequent read-only query confirmed that this triple is present. No erase,
DROP or PUT was issued by that probe. No cleanup was attempted because the
pre-probe ownership of an identical triple cannot be established. All reported
finding tables above come from the isolated fixtures or the later correctly
stubbed probe, not from that accidental write.
