**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

KEES boot and lock operations need to preserve the intended store and owner
and report failures that affect data or lock state. Fixing store routing, status
queries and RDF metadata will make the module predictable for scripts and for
Learn, which includes KEES directly. Port the copied tests to CE so they can
verify those behaviors on a disposable store.

## Detailled description

Source review · [Review of KEES](REVIEW_MODULE_KEES.md)

1. **Make dependency loading and context validation safe (K4, K8).** In
   [`modules/kees`](../modules/kees), propagate failure from
   `sd_include sparql` before installing KEES state. Replace shell evaluation
   of default context and `-D` with allowlisted data assignments. Inventory
   the actual KEES keys and preserve the ordinary default `sid=STORE`,
   repeated flags, last-option precedence and the simple space-separated
   metadata bundles used by copied tests. Retain the graph-operand precedence
   and fallback to source. Apply the same parsing contract in the Learn
   handoff, preferably using individual assignments for calls between modules.
   Once parsed, make the nested CE SPARQL calls see a supported store context
   and pass the resolved store explicitly. Validate the endpoint and any
   explicit owner, invalidation IRI or metadata IRI before query submission
   or RDF output. Keep the existing scheme choices per field. Reuse
   `sd_validate` and the
   [driver's IRIREF character rules](../modules/driver#L100-L113).
   - In `tests/unit/keesTest.bats`, run a failing SPARQL override and then
     correct it in the same shell. The first include must fail with an
     unset KEES marker and the second must expose working commands. Exercise
     valid metadata bundles, literal `=` in an allowed IRI value, conflicting
     store flags, empty context, unknown keys and invalid IRIREFs. Rejected
     inputs must return nonzero with empty stdout and zero store requests.

2. **Make boot report failures and preserve the exact owner (K1).** In
   [`sd_kees_boot`](../modules/kees#L101-L136), store and check the lock
   lookup status independently. Distinguish zero owners, one valid owner
   and ambiguous or malformed results. Prepare the replacement metadata
   and any required date or owner values before touching the store. On
   successful boot, preserve whole-store reset semantics and recreate
   the same metadata and preexisting lock owner. Preserve an existing
   owner's lock as part of initialization where the CE store can guarantee
   it. Check the W3C driver's transaction behavior under contention before
   relying on a combined update. If the chosen driver contract uses multiple
   requests, propagate partial failure, document the recovery path, and
   avoid claiming atomic boot. Restoration of an inherited lock must avoid
   registering it as a new acquisition belonging to the boot process.
   - Use a unit fixture that records queries, erase and initialization, then
     force lookup, erase and initialization failures independently. A failed
     lookup must leave the store untouched. Later failures must return
     nonzero and skip subsequent stages. On the disposable store, seed data
     and a lock for a different agent, boot, and assert the seeded data was
     erased, metadata is present, and that exact owner's lock survived.
     Cover an unlocked store and a conflicting writer if the implementation
     promises concurrency guarantees.

3. **Acquire and release locks by their actual target and owner (K2, K3).**
   In [`sd_kees_lock` and `sd_kees_unlock`](../modules/kees#L34-L98), use
   the same validated agent for insert, ASK and cleanup. Check update
   failures immediately. Use an ASK path that distinguishes an explicit
   false response from protocol and processing errors, using
   [`sd_sparql_query`](../modules/sparql#L64-L112) as the transport.
   Apply the existing backoff to confirmed contention with a documented
   retry policy. Keep acquisition records keyed by exact target and store
   the necessary endpoint, driver and owner for cleanup, independent of
   later variable rebinding. Remove only the matching record on successful
   release. Register automatic cleanup when a lock is acquired, preserve
   any existing EXIT handler and the original nonzero shell status, and
   keep acquisition records on a forced module reload. Make the automatic
   delete conditional on ownership. Review the intended manual unlock
   policy and the semantics of repeated acquisitions with the same custom
   agent before changing existing administrative behavior.
   - Use a draining fixture and a stub of the sleep operation. Assert the
     exact requested owner in both requests, no retry after a backend failure,
     and retry for a valid false ASK followed by true. In separate child
     processes, verify preservation of an existing trap and status 42,
     cleanup against the original endpoint after rebinding, exact array
     removal for `MAIN` and `MAINBACKUP`, and survival of an unrelated or
     changed owner's lock. Exercise lock retention across `sd_include -f kees`.
     Use real lock reads on the CE store for the ownership cases.

4. **Route lifecycle writes and correlate lifecycle queries (K5, K6).**
   Pass the resolved store from [`sd_kees_now`](../modules/kees#L139-L163)
   into SPARQL update. In [`sd_kees_is`](../modules/kees#L212-L274),
   correlate invalidation with the graph bound to the selected endpoint
   and use the same end variable in the pattern and the filter.
   Keep `created`, `invalid`, `empty` and `locked` tied to their own
   observable state. Agree on whether the other stage predicates use
   `kees:ingested` and the related completion timestamps, incomplete
   activities of the relevant classes, or both. Use explicit ontology
   mappings if activity classes are part of the decision.
   - In the unit suite, prove that `now -s ALT` and `now -D sid=ALT`
     each send one write to `ALT` with its endpoint in the body. In the
     functional suite, assert true or false on the target and a separate
     endpoint for creation and invalidation. Verify `stable` with no
     activities, an in-progress activity and a completed activity, then
     test the chosen stage semantics before and after a completion timestamp.

5. **Preserve metadata input and validate generated values (K7).** In
   [`sd_kees_metadata`](../modules/kees#L335-L401), preserve the first input
   record even without its terminal newline and add a separator before RDF
   metadata where necessary. Keep a truly empty stream empty and retain
   comment-only input behavior. Use
   [`sd_now` and `sd_uuid`](../modules/core#L371-L395) with checked statuses
   before writing output. Capture one normalized UTC instant for end and
   modified, and retain accepted explicit timestamps and deterministic
   existing graph IDs.
   - Test an empty stream and equivalent one-record inputs with and without a
     terminal newline. Parse the result and compare the payload and metadata
     triples. Assert that end and modified have the same valid UTC timestamp.
     Helper failure must return nonzero with no partial stdout.

6. **Port the tests and source notice (K9).** Shape the unit query stub as
   proper CSV and capture its selected store separately from output.
   Consume all update input. Keep fixtures local to the KEES suite unless
   a shared change has verified callers. Reset the functional store to a
   known state per test and assert exact RDF and owner values instead of
   relying on a prior test or a count alone. Replace the missing driver's
   EE system setup with the CE W3C path and deterministic RDF, or move its
   distinct boot coverage into the existing CE walkthrough and retire the
   duplicate. Confirm the applicable source notice with the release owner.
   Update the
   [architecture map and command prerequisites](../docs/development/ARCHITECTURE.md)
   to match the shipped module.

**Open decisions.** Confirm the backend's boot and concurrency guarantees,
manual unlock and custom owner semantics, stage predicate semantics, and the
imported source notice. Error propagation, owner-safe automatic cleanup and
the two query binding fixes can proceed while these are clarified.

**Verification after implementation.** On a disposable Compose store, expect
passing status and correct store, owner, status and provenance assertions. Run
the supported system walkthrough wherever its documented remote dependency is
available, or run the migrated deterministic coverage independently.

```bash
bash -n modules/kees
shellcheck --shell=bash --format=gcc modules/kees
docker compose run --build --no-deps --rm -T cli bats tests/unit/keesTest.bats
docker compose up -d kb
docker compose run --no-deps --rm -T cli bats tests/functional/keesTest.bats
docker compose run --no-deps --rm -T cli bats tests/system/gettingStartedCETest.bats
```

If the EE-named file is retained as a CE-compatible walkthrough, also run
`docker compose run --no-deps --rm -T cli bats tests/system/gettingStartedEETest.bats`.
