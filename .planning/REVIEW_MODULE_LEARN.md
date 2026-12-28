# Review of `learn` for Eraclito

## Scope and revision

Reviewed all of [`modules/learn`](../modules/learn) on `dev/4.3.0` at
`13b648b`, including the untracked module and functional suite. The most
consequential finding is a reproduced destructive partial load. A malformed
Turtle file replaced an existing graph even though `sd learn file` returned
an error.

[`sd` dispatch](../modules/core#L310-L367) loads `learn`, which
[includes KEES](../modules/learn#L9). Rules use
[`sd_sparql_rule`](../modules/sparql#L153-L155), files pass through
[`sd_rapper`](../modules/core#L284-L301), and resources use
[`sd_curl_rdf`](../modules/core#L258-L271) and `sd_rapper`.
Each path appends RDF provenance via [`sd_kees_metadata`](../modules/kees#L335-L401)
before running [`sd sparql graph`](../modules/sparql#L116-L147), which
[dispatches through the driver](../modules/driver#L100-L113).
The CE W3C driver implements PUT by submitting a drop and insert in a
[SPARQL update](../modules/w3c#L51-L75).
Datasets and datalakes discover VoID relations using
`sd_sparql_list` and call the lower-level ingestion functions. No production
caller outside this imported module was found in the checkout.

## Findings

### L1 · High · A failed producer can overwrite a graph with partial data

Rule, file and resource stream into the graph loader while upstream work
is still running. Once the downstream driver sees a record, it can send a
store update before the producer's status is known. The pipeline status is
checked after the write. A curl transfer that yields parseable partial
data, a late query failure, or a metadata writer failure can reach the same
boundary. The malformed file case was reproduced on the live CE store.
[`rule` pipeline](../modules/learn#L33-L40) ·
[`file` pipeline](../modules/learn#L73-L80) ·
[`resource` pipeline](../modules/learn#L105-L118)

Seeded `urn:test:replacement` with `<urn:existing> <urn:p> <urn:o> .` using
`sd sparql graph -a PUT urn:test:replacement`. Then called
`sd learn file -D graph=urn:test:replacement "$temp_file"` with these bytes,
including a final newline.

```text
<urn:partial> <urn:p> <urn:o> .
this is malformed Turtle
```

The command returned 1, with empty stdout and a rapper syntax error on
stderr. The follow-up SELECT returned:

```csv
s
urn:partial
```

The original triple disappeared. A host capture also recorded a PUT update
containing a graph drop, the valid prefix triple and metadata on both the
valid-file control and the malformed-file case. An empty input yielded zero
outbound updates in the capture and returned 0.

Prepare and check the complete N-Triples and metadata stream before calling
the graph loader. Use bounded-memory staging suitable for large RDF and
close the gap between a failed producer and a submitted write. This change
belongs in `learn`, where producer status is available. Preserve normal PUT,
POST, and the empty-input no-op unless the public contract changes.
Regression tests should seed a graph and confirm zero update requests and
unchanged triples after a parser, query, transfer, or metadata failure that
occurs after valid partial output.

### L2 · High · VoID discovery and child failures can return success

Both loops consume command substitution via word splitting and pathname
expansion. The loop can succeed with zero iterations after a failed query, or
return the status of the last successful child after an earlier failure.
`datalake` also returns 0 when its discovery resource fails. The current
list formatter emits CSV and the loop does not decode it as records.
[`sd_learn_dataset`](../modules/learn#L141-L148) ·
[`sd_learn_datalake`](../modules/learn#L164-L178) ·
[CSV list shortcut](../modules/sparql#L99-L112)

| Probe | Stdout and side effects | Stderr | Status |
| --- | --- | --- | --- |
| `sd learn dataset urn:dataset`, empty successful list | Empty, zero children | Stub logged `list:-s STORE` and SELECT | 0 |
| Same invocation, list returned 37 | Empty, zero children | Same list and SELECT trace | 0 |
| Same invocation, two URLs with child statuses 1 and 0 | `child:https://source.example/first` then `child:https://source.example/second` | Empty | 0 |
| `sd learn datalake http://source.example/`, fetch returned 22 | Testdriver logged `load:STORE http://source.example/ PUT`, no dataset lookup | Fetch trace, rapper error and `Error loading` | 0 |

Check each discovery query before iterating. Read validated IRI records with a
format that preserves one full value per record, including comma-bearing IRIs.
Propagate discovery, listing, and child failure. Specify a fail-fast or
continue-with-failures policy and document earlier committed loads on a later
failure. Test empty success separately from a query failure, validate one
child per IRI, and test multiple children with an early failure.

### L3 · High · Alternate-store and provenance settings are lost in nested loads

Dataset discovery uses its own `sid`, then calls `resource` without it.
Datalake discovery has the same gap. The next call passes `sid` to
`dataset`, but omits `graph_type` and `agent_id`.
Both functions accept `-a` into a variable they have not declared locally
and then hard-code the chosen accrual method in calls.
[`dataset` options and dispatch](../modules/learn#L122-L145) ·
[`datalake` options and dispatch](../modules/learn#L151-L175)

`sd learn dataset -s ALT urn:dataset` returned 0 with the fixture trace
`list:-s ALT` on stderr and `load:STORE urn:dataset POST` on stdout.
`sd learn datalake -s ALT -D graph_type=Axiom -D agent_id=urn:agent:explicit http://source.example/`
returned 0, loaded discovery into `STORE`, queried `ALT`, and passed neither
metadata override to the dataset stub. In a separate shell with
`accrual_policy=ORIGINAL`, `sd learn dataset -a PUT urn:dataset` returned 0
for an empty list and changed the caller-visible value to `PUT`.

Pass the same resolved store to every lookup and write and preserve the
effective metadata options. Keep the actual fetched URL as source provenance
for each child. Use the existing discovery PUT and dump POST defaults.
Resolve whether a composite `-a` should control a documented operation or be
rejected. Add a two-store test with distinguishable fixtures and assert zero
writes to the default store, exact nested options, and an unchanged caller
variable after the composite command.

### L4 · High · Shell evaluation and eager argument handling alter or accept invalid input

All five public functions evaluate context as shell syntax. Three paths
reassemble metadata assignments into one evaluated string for KEES. Graph
operands are unquoted. A file path is canonicalized without checking the
result, and its raw path is embedded in a `file:` IRI. Empty resource and
file inputs proceed to producers. The dataset and datalake queries also
interpolate identifiers after scheme or shape checks only.
[Rule arguments](../modules/learn#L15-L40) ·
[File arguments](../modules/learn#L46-L80) ·
[Resource arguments](../modules/learn#L85-L111) ·
[VoID inputs](../modules/learn#L134-L175)

A valid Turtle file named `two words.ttl` failed with status 1. Its stderr
reported an unexpected graph argument and invalid `declare` identifiers
for `words.ttl`. A parameterless `sd learn file` called rapper with an
empty name and reached the stub loader as `file://localhost`, then returned
1. Parameterless `sd learn resource` invoked the fetch stub with an empty
value and reached a testdriver load via SPARQL's generated fallback graph,
also returning 1. These fixture calls establish the input handling issue.
Use of shell execution for parsing and the SPARQL IRIREF boundary are
source-based findings. See [K4 in the KEES review](REVIEW_MODULE_KEES.md).

Use inert option parsing. Pass metadata values and graph operands as
individual arguments, validate required operands before I/O, and check RDF
identifier syntax before SPARQL interpolation. Canonicalize readable file
paths and derive a correctly escaped absolute file IRI without changing
ordinary established identifiers. Keep the local path used by rapper
separate. Reuse shared helpers for generation failures where appropriate.
Regression tests should exercise filenames containing spaces, an explicit graph
and context precedence, missing input, an unreadable or nonexistent path,
and one invalid RDF identifier rejected before I/O. Verify that required
overrides survive delegation as data and rejected options produce no
fetch, query or load.

### L5 · Medium · A failed KEES include is cached and successful module load alters shell exit behavior

`sd_include learn` ignores failure to initialize KEES. A temporary KEES
override returning 43 left Learn's marker set and returned 0 from
`sd_include learn`. Calling `sd learn rule urn:test:graph` then returned 127
with missing `sd_kees_metadata` and `sd_sparql_rule` errors. The testdriver
still printed a load trace. The normal dependency chain ran the rule in the
copied functional suite. Through the real KEES dependency, a separate shell
running `sd learn file /missing.eraclito` printed the inner command's status 5,
then exited 0 after explicit `exit 42`. The latter issue belongs to KEES
and is covered by [K2](REVIEW_MODULE_KEES.md).
[Learn initialization](../modules/learn#L1-L9) ·
[KEES initialization](../modules/kees#L9-L26)

Propagate dependency failure before Learn can cache a successful load. Verify
that a failing KEES override leaves Learn uncached and that a corrected override
can be loaded in the same shell. Also verify the final CLI process status for
a failing Learn command once KEES cleanup is fixed.

### L6 · Integration · Copied fixtures, assertions and release notices need CE equivalents

The copied functional tests expect an `lp` service and RDF and VoID files
from an absent directory tree. Compose defines `kb` and `cli`. The datalake
test asserts status only, so it passes when discovery fails silently.
The imported source header specifies a commercial-only license.
[Learn suite](../tests/functional/learnTest.bats#L3-L52) ·
[Compose services](../docker-compose.yaml#L1-L19) ·
[Learn header](../modules/learn#L2-L7) · [Root license](../LICENSE)

Use small local RDF and VoID fixtures, a loopback RDF HTTP fixture and a
disposable RDF store. Assert actual RDF and metadata in the chosen graph,
and isolate state per test. Confirm the applicable source notice with the
release owner and record the shipped module path and dependencies in the
development guide.

## Verification

- `bash -n modules/learn` passed. ShellCheck 0.9.0 returned 1 with diagnostics
  for unquoted arguments, assignment status and the module guard, among others.
- Built the CE CLI and ran the Learn test using the same
  [disposable Compose project setup](REVIEW_MODULE_KEES.md#verification).

  ```bash
  "${review_compose[@]}" run --no-deps --rm -T cli -c \
      'timeout -k 2s 40s bats --print-output-on-failure tests/functional/learnTest.bats'
  ```

  Bash 5.3.9 used the mounted Learn copy, which compared equal to
  the installed file. Bats 1.13.0 passed 2 of 5. Rule passed, datalake passed
  its status-only assertion, and resource, file and dataset failed. The
  dataset setup returned 5 on the missing file. Separate curl checks for
  both `lp` URLs timed out resolving the service.
- Used host Bash 5.2 function fixtures for routing, failure propagation,
  dependency failure and request capture. The actual W3C store confirmed
  the L1 graph replacement. A full multi-dump retry and failure recovery
  sequence still needs tests with deterministic fixtures.
