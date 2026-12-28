**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

Learn should finish preparing RDF before it replaces or appends to a graph.
It also needs to keep the selected store and provenance settings through VoID
discovery and report any failed fetch, query or child load. Small CE fixtures
will make these behaviors testable without the former EE service.

## Detailled description

Source review · [Review of Learn](REVIEW_MODULE_LEARN.md)

1. **Finish producing RDF before writing (L1).** In
   [`sd_learn_rule`, `sd_learn_file` and `sd_learn_resource`](../modules/learn#L15-L119),
   put a completion boundary between the existing producer stages and
   `sd sparql graph`. Stage the annotated N-Triples in a private temporary
   file so large inputs can be prepared with bounded memory. Check the
   producer pipeline's statuses before opening any write request, including
   download, parser, query and metadata generation. Clean up the staging
   file on success, command failure and interruption without replacing the
   caller's EXIT handler. Preserve rule POST, file and resource PUT, explicit
   accrual options and the successful empty-stream no-op. On update failure,
   return the appropriate public command failure and keep source and target
   context in diagnostics.
   - Add `tests/unit/learnTest.bats` with producer stubs that emit one valid
     record and then fail. Assert a nonzero command result, zero update
     requests, and removal of the temporary file. Cover each producer stage,
     successful empty input, and valid PUT and POST. In
     `tests/functional/learnTest.bats`, seed an existing graph and use the
     malformed Turtle from L1. Assert that the original triple survives and
     the partial triple is absent. A valid replacement should produce the
     intended data and KEES metadata.

2. **Initialize dependencies and pass options as data (L4, L5).** Propagate
   failure from [`sd_include kees`](../modules/learn#L1-L9). Coordinate
   context parsing, the `sd_kees_metadata` option contract and shell exit
   handling with [K2, K4 and K8 in the KEES plan](PLAN_FIX_MODULE-KEES.md).
   Replace evaluations in all five Learn entry points with allowlisted
   assignments. Preserve the supported defaults and last-option precedence.
   Pass each metadata setting and graph as its own quoted argument.
   Distinguish a missing operand from a supplied path that cannot be read,
   and preserve supported defaults such as a generated rule graph or a
   source supplied through context. Validate store names, accrual methods
   and IRIREFs before HTTP or RDF operations. Handle a resource URL as a
   single URL end to end, including accepted characters that curl interprets
   as glob syntax. Check path canonicalization and derive an escaped absolute
   `file:` IRI for metadata and the default file graph. Pass the original
   resolved filesystem path to the parser. Check UUID and clock results
   where defaults are generated.
   - Verify failed include and successful retry in one shell with a controlled
     KEES override. Verify that a failing CLI command exits nonzero after the
     KEES cleanup change. Test a valid filename with spaces, a normal path
     retaining its old graph IRI, an explicit graph, metadata with a literal
     `=` in an allowed IRI value, missing input, missing file, bad context,
     an invalid IRIREF and failing identifier or clock helpers. The valid
     cases must submit exactly the expected graph and metadata. Rejected
     cases must return nonzero before fetch, query or update.

3. **Make VoID discovery status and routing explicit (L2, L3).** In
   [`sd_learn_dataset` and `sd_learn_datalake`](../modules/learn#L122-L178),
   check discovery fetch and query status directly. Decode result records
   safely, for example by using the existing SPARQL JSON format and reading
   validated IRI bindings with `jq`. Distinguish no rows from a malformed
   response or failed query. Resolve the store once per public request and
   forward it through every discovery, dataset and resource call. Pass
   effective graph, trust, graph and activity types, IDs and timestamps
   end to end. Preserve each fetched resource's URL as its provenance
   source. Preserve discovery PUT and dump POST defaults. Define a coherent
   policy for composite `-a`, which currently leaks a variable and controls
   no write. Prefer fail-fast for a failing child and document that later
   failure can leave earlier successful loads committed. Finish any response
   validation before processing a list, and report which dataset or dump
   failed.
   - Exercise two distinct store references, a valid empty result, a failed
     query with and without partial results, a failed discovery document,
     multiple dumps where the first fails, and a valid IRI containing a
     comma. Assert one child per full IRI, zero default-store writes for
     an alternate selection, preservation of explicit graph type and agent,
     and no accidental caller variable assignment. A failed discovery or
     child must produce nonzero status at the public entry point.

4. **Port the integration fixtures and release notice (L6).** In
   [`tests/functional/learnTest.bats`](../tests/functional/learnTest.bats),
   replace the missing `lp` service and EE fixture paths with small Turtle
   and VoID fixtures and a loopback HTTP fixture within the test environment.
   Use a disposable store and independent setup. Query the actual graph
   contents and provenance for each public command, including datalake, and
   check a failed discovery separately. Confirm the applicable source notice
   with the release owner and update the
   [architecture map](../docs/development/ARCHITECTURE.md) for the Learn entry
   points and their tested prerequisites.

**Open decisions.** Confirm the meaning of `-a` for dataset and datalake and
the status contract for an HTTP 404 on `.well-known/void`. A successful
empty VoID result and a fetch failure should have distinct test coverage.
Confirm the approved notice for the imported source. The staging change,
routing corrections and propagation of operational errors can proceed
independently.

**Verification after implementation.** Use a disposable CE Compose store.
Expect passing Learn tests with local fixtures and rerun KEES unit coverage
for the metadata and dependency contract. The graph after a forced
producer failure must still contain the original data.

```bash
bash -n modules/learn
shellcheck --shell=bash --format=gcc modules/learn
docker compose run --build --no-deps --rm -T cli bats tests/unit/learnTest.bats tests/unit/keesTest.bats
docker compose up -d kb
docker compose run --no-deps --rm -T cli bats tests/functional/learnTest.bats
```
