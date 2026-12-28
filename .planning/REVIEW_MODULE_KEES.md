# Review of `kees` for Eraclito

## Scope and revision

Reviewed all of [`modules/kees`](../modules/kees) on `dev/4.3.0` at
`13b648b`, including the untracked KEES module and its unit, functional and EE
system tests. Fix the destructive boot path and lock cleanup first. Runtime
failures can reach the caller as success, and loading KEES can replace a shell's
existing exit handler.

[`bin/sdaas`](../bin/sdaas#L7-L14) starts the shell. [`sd` and
`sd_include`](../modules/core#L209-L255) dispatch `sd kees COMMAND`. KEES
includes SPARQL and uses its [query and update
paths](../modules/sparql#L40-L112), including the rule, list and test shortcuts.
Boot also calls the driver directly for erase and initialization. The driver
resolves the selected store variable and the corresponding `*_TYPE`. The CE
Compose store uses the [W3C driver](../modules/w3c). Loading
[`learn`](../modules/learn#L9) includes KEES and its three ingestion paths call
`sd_kees_metadata` directly. The `activity` module calls SPARQL directly, and
its PROV facts are relevant to KEES status queries.

## Findings

### K1 · High · Boot can erase data after a failed lock read and report a failed reset as success

Boot captures a lock query with `local name=$(…)`, losing its status, then
runs erase and metadata insertion. Its final conditional can return 0 after
either write failed. If the lock read fails, erase still runs. If initialization
fails after a successful erase, the store can be left empty. A saved lock is
restored by another acquisition through `-a`, whose value `lock` currently
ignores. The separate requests also leave a window for a concurrent writer.
[`sd_kees_boot`](../modules/kees#L101-L136) · [`sd_kees_lock`](../modules/kees#L57-L95)

A scoped fixture ran `sd kees boot -s ALT` with a valid testdriver target and
the EXIT trap removed after loading KEES. The query fixture printed zero
owners. All four calls had empty stdout.

| Fixture response | Stderr | Side effects, in order | Command status |
| --- | --- | --- | --- |
| All calls return 0 | Empty | Query, erase, initialize, all on `ALT` | 0 |
| Query returns 37 | `query unavailable` | Query, erase, initialize | 0 |
| Erase returns 38 | `erase unavailable` | Query, erase | 0 |
| Initialization returns 39 | `initialize unavailable` | Query, erase, initialize attempted | 0 |

Check each operation and propagate failure immediately. Abort before erase on
a failed, malformed, or ambiguous lock read. Restore a verified existing
owner as part of store initialization where the driver can provide the
required guarantees. Preserve boot's intended whole-store reset for explicit
successful calls. Verify any proposed atomic guarantee on the supported
store. If separate requests are necessary, surface a failed or incomplete
reset and cover the supported retry behavior.

Regressions should record the order and return code of every query and write.
A failed lock read must produce zero writes. Simulated erase or initialization
failure must reach the caller as nonzero. A live test should boot an unlocked
store and a store with a different owner, then read the exact owner and the
new metadata. Exercise the race between boot and another writer on the
identified supported transaction path.

### K2 · High · Loading the module replaces EXIT handling and cleanup can lose or misdirect locks

Module initialization installs its trap globally and empties the pending-lock
array. The handler exits 0 when there are no entries and exits 1 when it
attempts cleanup, regardless of the incoming status. The array stores names
whose endpoint and driver can change or fall out of scope. Successful unlock
uses a substring expansion across the complete array. Its SPARQL deletes any
owner at the endpoint, including during automatic cleanup.
[`EXIT` trap](../modules/kees#L12-L26) · [Unlock and bookkeeping](../modules/kees#L34-L54) ·
[Acquisition bookkeeping](../modules/kees#L81-L96)

In child shells, a preexisting trap printed `custom cleanup` and preserved
`exit 42` in the control. After `sd_include kees`, or after `sd_include learn`,
the same shell exited 0 with empty stdout and stderr. With a pending `STORE`
entry and a successful unlock stub, it printed `cleanup:-s STORE`, logged
`Pending lock detected. Forcing unlock...` to stderr, and exited 1.
A forced KEES reload changed a populated array to an empty one.
With a draining update stub, unlocking `MAIN` from `(MAIN MAINBACKUP)`
returned 0 and left `("" BACKUP)`. Retargeting a store variable or removing a
lock after another agent reacquires it follows from the generated query and
stored key. Those two race scenarios were assessed from source.

Register automatic cleanup only when needed. Preserve an existing cleanup
handler and a failing exit status. Keep exact records of the acquired target
and owner across reloads, and condition automatic release on that owner.
Define the documented behavior of explicit `unlock` separately. Verify in a
child process that include alone preserves an existing trap, that a failed
command still exits nonzero, and that cleanup uses the acquired endpoint
after rebinding a store name. Verify exact-key removal for `MAIN` and
`MAINBACKUP`, persistence across reload, and survival of a replacement owner's
lock after a stale acquisition record is cleaned up.

### K3 · High · Lock acquisition ignores the selected agent and retries backend failures indefinitely

`-a` assigns `agent` but both requests use `AGENT_ID`. Acquisition ignores the
update pipeline status and treats every failed ASK as contention. Validation
also occurs only indirectly, inside those downstream calls after the query
has been constructed. The SPARQL `test` formatter currently returns a failure
status both for a false answer and for query or XML-processing errors.
[`sd_kees_lock`](../modules/kees#L57-L98) ·
[`test` formatter](../modules/sparql#L104-L112)

With `AGENT_ID=urn:agent:local`, `sd kees lock -a urn:agent:requested`
returned 0 and registered `STORE` when the update and ASK stubs succeeded.
Both captured requests used `<urn:agent:local>`. In a second probe the update
returned 37 and printed `update unavailable` to stderr, the ASK stub returned
0, and the command returned 0. With update status 37 and ASK status 38,
the same command reached a stubbed sleep, which printed `retry` and ended
the child shell with 91. That sentinel demonstrates entry into the retry
branch. The source has no exit for persistent failure.

Validate the store and owner before sending requests. Use the same effective
owner in insertion, verification and cleanup. Read ASK in a way that
distinguishes a valid false result from a transport, parser or query failure.
A false ASK can retain the contention backoff subject to an explicit retry
policy. Regression tests should assert exact owner, zero requests for an
invalid store or owner, no sleep on terminal failure, and a bounded test that
retries on a valid false result then succeeds on true.

### K4 · High · Legacy context evaluation and prefix-only IRI checks cross data boundaries

KEES evaluates `SD_DEFAULT_CONTEXT` and `-D` as shell syntax. Even the empty
`-D` case can print shell declarations to a stream intended to contain RDF.
Store endpoint and agent values are then interpolated into SPARQL, and
metadata IRI validation checks schemes only. CE's SPARQL commands already
parse context as a supported assignment and reject compound defaults.
[`unlock` options and endpoint](../modules/kees#L34-L52) ·
[`invalidate`](../modules/kees#L277-L306) ·
[Metadata options and validation](../modules/kees#L335-L360) ·
[SPARQL context](../modules/sparql#L9-L25)

`sd kees metadata -D '' urn:g </dev/null` returned 0 with an `AGENT_ID`
declaration present on stdout and empty stderr. The probe filtered the
declarations without printing their values. With
`SD_DEFAULT_CONTEXT='sid=ALT trust=0.5'`, `sd kees now ingested` returned 1
with `Invalid SPARQL update context in SD_DEFAULT_CONTEXT` on stderr and zero
stub updates. The execution boundary and IRI interpolation risks follow from
source.

Parse supported keys as inert values, preserving defaults, option order and
the simple bundles used by copied tests and callers. Normalize the options
before handing them to CE's SPARQL commands. Validate resolved endpoints and
every externally provided IRI before the first datastore request or RDF
output. Test an empty or invalid assignment with zero stdout and zero
driver calls, and assert that valid overrides containing literal delimiters
within supported field values travel as data. Verify the supported simple
metadata bundle, last-option precedence and isolated rejection of invalid
IRIREF delimiters.

### K5 · High · `now -s` submits the update to the default store

The query body uses `${!sid}` after validating the selected store, but the
`sd sparql update` call omits `-s`. In a draining fixture with the default
`STORE` and a configured `ALT`, `sd kees now -s ALT ingested` returned 0.
Stdout began `update:STORE` and contained
`sd:endpoint <http://alternate.example/sparql>`. Stderr was empty.
The selected store can be left unchanged while the wrong endpoint receives
a write. [`sd_kees_now`](../modules/kees#L139-L163)

Forward the resolved store explicitly. Test that the request targets
`ALT`, includes the same endpoint IRI in its WHERE clause, and performs zero
updates on `STORE` when the store is selected via `-s` or `-D`.

### K6 · Medium · Lifecycle queries use an unrelated graph and an unbound timestamp

The invalidation filter tests a different variable from the selected
KnowledgeGraph. A prov invalidation anywhere in the visible dataset can
therefore disqualify an otherwise valid target. Stability tests bind
`?endeded` but check `?ended`. The stage branches build classes such as
`kees:Reasoned` from status strings. The ontology has `kees:Reasoning`
and a `kees:reasoned` completion property. A match for one contract cannot
be inferred from the other.
[`sd_kees_is`](../modules/kees#L227-L273) ·
[Reasoned completion term](../etc/sdaas/kees.rdf#L204-L211) ·
[Reasoning class](../etc/sdaas/kees.rdf#L339-L345)

On the disposable CE store, `sd kees is created` and `sd kees is stable`
both returned 0 after boot. Inserting a `prov:Activity` with both timestamps
made `stable` return 1, with empty stdout and stderr. After replacing the
target's invalidation with an invalidation on a separate KnowledgeGraph at
`http://other.example/sparql`, `created` still returned 1. The source also
shows that a stage ASK can succeed without its timestamp, because it tests
for absence of a matching unfinished activity.

Use the same graph binding for endpoint and invalidation and bind the same
timestamp variable checked by the filter. Define the stage contract against
the stored status properties, the explicit ontology classes or both, and
cover the agreed behavior. Regression fixtures should distinguish a target
invalidation from one on another endpoint and compare zero, running and
completed activities. Cover an ordinary false ASK and a backend error
separately where the caller needs that distinction.

### K7 · Medium · Metadata can silently discard the first record and labels UTC as local time

The first `read -r` rejects a final line without a newline even when it
captured content. Timestamp generation formats the UTC clock without an
offset in the end and modified values, while the default start carries `Z`
and millisecond precision. UUID and date generation status can be lost when
assignments are embedded in `local` declarations.
[`sd_kees_metadata` defaults](../modules/kees#L335-L360) ·
[Output and input handling](../modules/kees#L372-L401) ·
[`sd_now` and `sd_uuid`](../modules/core#L371-L395)

Using `urn:g` and the input `<urn:x> <urn:y> <urn:z> .` plus a newline
returned 0 and produced the statement followed by metadata. The same bytes
without a final newline returned 0 with empty stdout and stderr.
In the successful control with explicit start
`2024-03-19T11:13:37Z`, both generated end and modified used a timestamp
without `Z` or an offset.

Distinguish empty input from an unterminated first record and preserve content.
Check helper results before emitting RDF and reuse the normalized UTC clock
helper. Keep the existing graph-derived resource identifier and RDF terms.
Tests should cover an empty stream, the one-record variants, an existing
comment-only input, equal UTC end and modified values, and UUID or clock
failure with no partial stdout.

### K8 · Medium · KEES can cache a failed SPARQL dependency

KEES marks itself loaded and proceeds even when `sd_include sparql` fails.
With a temporary SPARQL override returning 43, `sd_include kees` returned 0
with the marker set, and `sd kees unlock` then returned 127 with
`sd_sparql_update: command not found` on stderr. The successful control used
the actual SPARQL module in the same fixture setup. Let the include failure
propagate before initializing KEES state. Test a failed override followed by
a corrected module path in the same shell and verify a successful retry.
[KEES include](../modules/kees#L1-L13) · [Core cache contract](../modules/core#L226-L254)

### K9 · Integration · The imported test suite and headers carry EE assumptions

The unit date test expects `STORE`, but the CE testdriver returns the store
and MIME type on two lines, and the CSV list formatter drops the first line
as a header. The invalidate unit case is nondeterministic because the
testdriver does not drain stdin. The two failures correspond to fixture
behavior. The functional suite asserts shared-store sizes, depends on earlier
tests for lock state, and explicitly expects the current EXIT trap at load.
The EE system file selects the absent `blazegraph` driver. The KEES source
header says commercial-only while the CE README identifies MIT.
[`kees` unit suite](../tests/unit/keesTest.bats#L13-L91) ·
[Testdriver](../modules/testdriver#L7-L15) ·
[Functional lock sequence](../tests/functional/keesTest.bats#L3-L55) ·
[EE system driver](../tests/system/gettingStartedEETest.bats#L4-L17) ·
[KEES header](../modules/kees#L2-L7) · [Root license](../LICENSE)

Make the fixtures consume update input and emit properly shaped query
responses. Isolate store and lock setup per test and assert state directly.
Move the EE getting-started coverage to the CE driver with a deterministic
RDF fixture or consolidate it with existing CE coverage. Confirm the
applicable source notice with the release owner. Update the development
module map with the shipped command paths and actual dependencies.

## Verification

- `bash -n modules/kees` passed. ShellCheck 0.9.0 returned 1. Its diagnostics
  include the unused `agent`, array membership, and masked assignment status.
- Built the image and used the following commands with a dedicated Compose
  project and an override that reset `kb.ports` and selected a private CLI
  image tag.

  ```bash
  review_compose=(docker compose -p sdaas-eraclito-review -f docker-compose.yaml -f "$review_override")
  "${review_compose[@]}" build cli
  "${review_compose[@]}" up -d kb
  for suite in tests/unit/keesTest.bats tests/functional/keesTest.bats; do
      "${review_compose[@]}" run --no-deps --rm -T cli -c \
          'timeout -k 2s 40s bats --print-output-on-failure "$1"' _ "$suite"
  done
  "${review_compose[@]}" run --no-deps --rm -T cli -c \
      'bats --filter "step1: boot" --print-output-on-failure tests/system/gettingStartedEETest.bats'
  ```

  The CLI used Bash 5.3.9 and Bats 1.13.0. `declare -F` with `extdebug` identified
  the mounted workspace copy, and it compared equal to the installed copy.
- `tests/unit/keesTest.bats` passed 7 of 9. Date store selection printed
  `text/csv`. Invalidate printed `STORE` but failed its status assertion.
  A follow-up reproduced status 141 in 7 of 8 calls with the undrained
  testdriver and status 0 once with a draining update stub.
- `tests/functional/keesTest.bats` passed 8 of 8 on the disposable store.
  The tests exercise erase, lock and boot in file order. The suite does
  not verify alternate-agent ownership, alternate stores, or failure handling.
- Filtering `tests/system/gettingStartedEETest.bats` to `step1: boot` exited
  1 with `Executed 0 instead of expected 1 tests`. The direct equivalent with
  `STORE_TYPE=blazegraph` returned 1 and logged the missing driver. The
  later system steps were outside this focused check and use remote DBpedia
  data. Local Bash 5.2 fixtures covered early failure and lock cleanup,
  and live SPARQL checks covered K6. Transaction and contention guarantees
  remain unverified on the supported store.
