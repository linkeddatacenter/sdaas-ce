# KEES implementation report

28 December 2026 · `dev/4.3.0` · Working tree compared with `bcf9fdd`

This report follows the finding IDs in the [KEES review](REVIEW_MODULE_KEES.md)
and the [implementation plan](PLAN_FIX_MODULE-KEES.md).

**Outcome.** KEES now stops before erasing a store when it cannot establish
lock ownership. Automatic cleanup targets the verified owner at the original
endpoint. Boot still requires exclusive access because the reset spans
multiple requests. The final unit run passed all 197 tests after a correction
to the dependency fixture.

## Why the change is large

The review identified two ways to lose data or locks. Boot could erase a
store after a failed owner lookup. Shell exit could delete a different
owner's lock at a different endpoint. Fixing those paths required checking
what the store returned, recording the actual target and testing shell
lifetime separately from the lifetime of a single command.

The implementation also consolidated the option parsing repeated in all
nine KEES commands and all five Learn commands. Both modules retain their
public command names. The rewrite changed behavior as well as structure.
In particular, scripts relying on shell evaluation in `-D`, unconditional
success after a failed reset, or completion without a recorded stage
timestamp will see different results.

| File or suite | Before | After | Main reason |
| --- | ---: | ---: | --- |
| [KEES](../modules/kees) | 401 lines | 424 lines | Shared validation, checked requests and owner-aware cleanup |
| [Learn](../modules/learn) | 178 lines | 104 lines | Five entry points now share option handling and metadata preparation |
| [KEES unit tests](../tests/unit/keesTest.bats) | 142 lines, 9 tests | 401 lines, 19 tests | Record requests, inject failures and run child shells |
| [KEES functional tests](../tests/functional/keesTest.bats) | 125 lines, 8 tests | 207 lines, 10 tests | Independent setup and direct checks of RDF and ownership |
| EE walkthrough replaced by [KEES system test](../tests/system/keesTest.bats) | 48 lines, 4 steps | 51 lines, 1 scenario | Exercise the complete workflow with local RDF and the CE driver |

For `modules/kees`, Git reports 379 added and 356 removed lines, a net
increase of 23. Even ignoring whitespace, 335 added and 312 removed lines
remain. The largest net addition is the unit suite. The shared core, SPARQL,
driver, W3C and testdriver modules, ontology and container configuration
were unchanged.

## Changes and rationale

### K1 · Boot and recovery

The old lookup masked the query status and selected only the first CSV row.
Boot now checks the clock and query separately. It requests up to two
bindings in SPARQL JSON so it can distinguish an IRI from a literal and
detect ambiguity. Zero owners and one valid owner are accepted. A failed
lookup, malformed response or multiple bindings stop boot before erase.

Boot prepares the replacement RDF, erases the entire store including named
graphs, then inserts the service metadata and saved owner together. Each
failure reaches the caller. Restoring an existing lock does not register it
for cleanup by the boot shell.

**Boot requires exclusive access.** In a disposable CE store, one failed
combined update rolled back. A separate experiment showed that a write
inserted between the lookup and a combined reset was lost. This observation
does not establish a general transaction guarantee. The implementation
retains separate lookup, erase and initialization requests. A failure after
erase can leave the store empty. Keep writers stopped, inspect the state
with `sd kees describe`, and restore a backup if the old data is needed.
To complete a reset, retry boot and have the original owner reacquire any
missing lock before writers resume.

### K2 and K3 · Lock ownership and shell exit

- The insert and ownership ASK now use the same validated agent selected by
  `-a`, `-D agent=...` or the default `AGENT_ID`. A decoded JSON boolean
  `false` triggers the existing random 5–15 second delay and unlimited retry.
  Update, transport and decoding failures stop the command. If verification
  fails after a successful insert, inspect the store for a remaining lock.
- A confirmed acquisition records the driver and endpoint as the key and
  the owner as the value. Rebinding a variable, using similar names such as
  `MAIN` and `MAINBACKUP`, or reloading KEES no longer redirects or loses
  cleanup. Repeated acquisition under the same identity is idempotent.
  Independent shells should use different owner IRIs.
- Loading KEES or Learn leaves the caller's EXIT handler alone. The first
  acquisition installs cleanup and preserves the previous handler and exit
  status. Its DELETE matches the recorded owner at the original endpoint.
  Explicit `sd kees unlock` retains administrative authority to clear any
  owner at the selected endpoint. Only a successful release clears the
  matching local record.

### K4 and K8 · Dependencies, options and validation

KEES now loads SPARQL successfully before setting its module marker. Learn
does the same for KEES. A failed include can therefore be corrected and
retried in the same shell.

The shared parser replaces 18 `eval "declare ..."` sites in KEES and 10 in
Learn. It accepts known assignments, splits each at the first `=` and keeps
simple space-separated bundles. Defaults are applied first and later flags
take precedence. The graph operand overrides the configured graph, with
`source` as the metadata fallback. Nested SPARQL calls receive a single
`sid` context and the resolved store explicitly.

Empty contexts, unknown keys and unsafe IRIREF characters are rejected before
the affected request or RDF output. Checks preserve the supported schemes
for each field. Even standalone metadata validates the configured endpoint,
although it sends no store request.

### K5 and K6 · Store routing and lifecycle semantics

`now -s ALT` and `now -D sid=ALT` send the update to the store whose endpoint
appears in the query. Previously the body could name ALT while the default
store received the write. `date` uses one query for creation and the five
stage properties, returning the latest value.

The invalidation filter now refers to the same graph as the endpoint.
`stable` checks the same end variable it binds. The implementation resolved
the plan's open question about stage semantics as follows.

| Predicate | Evidence required | Rationale |
| --- | --- | --- |
| `created` | Creation date on the selected, valid graph | Invalidation on another graph must not hide this graph |
| `ingested`, `reasoned`, `enriched`, `published`, `versioned` | Corresponding completion property on that valid graph | Matches [the ontology](../etc/sdaas/kees.rdf) and the properties written by `now` |
| `stable` | Valid graph and no visible `prov:Activity` missing a start or end | A quiet store can be stable before a stage is declared complete |
| `invalid`, `locked` | Invalidation or owner on the selected graph | Both states remain observable independently of validity |
| `empty` | No visible triples | This is a store-wide observation |

The activity scan covers the visible dataset. The stage ASK checks for the
property's presence and assumes the stored value is a timestamp.

### K7 · Metadata integrity

The filter preserves the first record without a final newline and separates
the last payload line from the generated triples. Empty input stays empty
and comments are retained. UUID, clock and digest failures are checked before
payload output. A single UTC value supplies both `prov:endedAtTime` and
`dct:modified`. Existing explicit start formats, RDF terms and graph-derived
identifiers remain compatible.

## Learn integration and scope

Learn calls KEES directly. Leaving its original parser in place would still
have evaluated user input before KEES could validate it. All five commands
now use the shared parser and pass each metadata assignment separately.

The change also touched behavior beyond the handoff. File loads encode
paths for RDF while retaining the filesystem path for the parser. Resource
fetches disable curl globbing. VoID discovery forwards the selected store
and provenance and stops on a failed query or child load. Rules default to
POST, files and resources to PUT, discovery to PUT and dumps to POST.

The [Learn plan](PLAN_FIX_MODULE-LEARN.md) remains separate. Producers still
stream into graph loads, so a late producer failure can leave partial data.
Discovery still reads CSV by line, which can mishandle quoted IRIs containing
commas. The complete Learn functional suite was outside this verification.

## K9 · Why the tests changed

The original review recorded 7 of 9 unit tests passing and 8 of 8 functional
tests passing. The functional cases shared state and relied heavily on counts.
Those counts could stay correct even when the owner changed.

- The old date test expected the store name on stdout. The generic stub
  emitted the store and MIME type, and the CSV formatter discarded the first
  line as a header. The KEES fixture now emits a real header and date row,
  recording the store separately. It consumes update input to avoid the
  intermittent SIGPIPE status 141 observed on invalidation.
- The old per-command store checks were consolidated. The suite now inspects
  request bodies and targets, injects lookup, erase and initialization
  failures, controls retry delays, checks EXIT status 42 in child shells,
  and parses N-Triples with `rapper`. It does not repeat every former flag
  combination separately for each command.
- Functional cases reset a disposable store before each test. They read
  actual owner IRIs and RDF relationships, exercise a competing owner, and
  use two endpoint IRIs on one dataset to expose incorrect graph bindings.
- The retired `gettingStartedEETest.bats` selected an unavailable driver.
  Its replacement boots CE, imports local Turtle, derives a fact and checks
  provenance through W3C. The existing DBpedia walkthrough remains separate.

The approved CE notice pointing to the root LICENSE replaced the commercial
headers in both modules and was added to the KEES tests. The
[architecture guide](../docs/development/ARCHITECTURE.md) documents the
commands, dependencies and recovery procedure. The [development guide](../docs/development/DEVELOPMENT.md)
identifies destructive suites and the DBpedia dependency.

## Verification and follow-up

| Environment | Result |
| --- | --- |
| Rebuilt CLI and disposable Compose store | 35/35 passed across 19 KEES unit tests, 10 KEES functional tests, 1 local system scenario and 5 CE walkthrough steps |
| Same isolated environment | The existing Learn rule functional test passed separately |
| Existing CLI before the fixture correction | 196/197 unit tests passed. The SPARQL retry fixture failed because Learn was unavailable in the temporary environment |
| Existing CLI after the correction | The focused retry test passed, then `docker compose exec -T cli bats tests/unit` passed 197/197 without a rebuild |
| Static checks | `bash -n` and ShellCheck passed for both modules. `git diff --check` passed |

The first run used an image containing both modules. In the existing CLI,
they were available through the workspace mount but absent from
`/opt/sdaas`. Changing `HOME` to inject the failing SPARQL override also
hid Learn and KEES. The [corrected fixture](../tests/unit/keesTest.bats#L71-L85)
uses the checkout's modules as its fallback while keeping the temporary
override. It still checks failure status 43, unset markers and a successful
retry in the same shell. This follow-up changed only the test.

The two runs overlap in unit coverage. The destructive tests used an isolated
Compose project, which was removed after verification. The existing CLI
and store were left running.
