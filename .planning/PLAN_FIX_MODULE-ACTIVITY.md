**Rationale** summarizes the changes for human readers, and **Detailled description** guides the coding agent through implementation and testing.

## Rationale

`activity start` and `activity end` should accept exactly one valid activity
IRI and report bad input before contacting the store. A focused validation
change can preserve their current store selection, timestamps, and retry
behavior. The Eraclito release also needs the applicable attribution confirmed
for the imported module.

## Detailled description

Source review · [Review of Activity](REVIEW_MODULE_ACTIVITY.md)

1. **Validate the argument before building either update (A1, A2).** In
   [`modules/activity`](../modules/activity#L17-L43), check that each
   command received exactly one operand before dereferencing `$1`. Return 1
   with a usage diagnostic for missing or surplus operands, including under
   `set -u`. Validate that the operand can be serialized as one SPARQL
   IRIREF. Reuse the character rules in
   [`sd_driver_load`](../modules/driver#L100-L113), including a nonempty
   suffix after the scheme and rejection of whitespace, controls and IRIREF
   delimiters. Preserve the supported `http`, `https`, `ftp`, `file` and
   `urn` schemes. Keep the existing update dispatch and
   `sd_return_first_non_zero` behavior.
   - Add `tests/unit/activityTest.bats` using a draining testdriver.
     Exercise both public commands with valid IRIs, a missing operand,
     an extra operand, a bare scheme, whitespace, a backslash and a closing
     delimiter. Check the CLI status, stderr and captured update count and
     payload. Under `set -u`, call the function in a child shell that prints
     a sentinel after the call. A rejected call must return 1, print the
     sentinel and submit zero updates. Confirm a tested nonzero driver status
     still propagates and `SD_DEFAULT_CONTEXT=sid=ALT` routes to `ALT`.

2. **Verify the timestamp contract on the CE store (A1, A2).** Add a focused
   `tests/functional/activityTest.bats` case on a disposable RDF store using
   unique activity IRIs. Invoke `start`, record the start value, repeat the
   command and assert one `prov:Activity` type and one unchanged
   `prov:startedAtTime`. Repeat the same check for `end` and
   `prov:endedAtTime`. Keep the current outcome for `end` on a fresh IRI,
   which records an end timestamp.
   Any later change to ordering, typing or concurrency semantics needs its
   own contract and tests.

3. **Resolve the imported header (A3).** Confirm applicable copyright and
   licensing language with the release owner and use the approved notice in
   [`modules/activity`](../modules/activity#L1-L10). Remove the RML mapper
   requirement if it is confirmed as stale and update Activity's entry in the
   [architecture map](../docs/development/ARCHITECTURE.md#L18-L44) with the
   observed dependency on SPARQL update. The release owner still needs to
   confirm the correct notice for the Mopso attribution.

**Verification after implementation.** Use a disposable Compose test store
as described in the [development guide](../docs/development/DEVELOPMENT.md).
Expect the new unit and functional suites to pass. If the imported module
guard remains unchanged, ShellCheck may still report SC2236.

```bash
bash -n modules/activity
shellcheck --shell=bash --format=gcc modules/activity
docker compose run --build --no-deps --rm -T cli bats tests/unit/activityTest.bats
docker compose up -d kb
docker compose run --no-deps --rm -T cli bats tests/functional/activityTest.bats
```
