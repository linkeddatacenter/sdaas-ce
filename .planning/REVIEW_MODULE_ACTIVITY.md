# Review of `activity` for Eraclito

## Scope and revision

Reviewed all of [`modules/activity`](../modules/activity) on `dev/4.3.0` at
`13b648b`, including the untracked EE imports. The most consequential issue is
that `start` and `end` interpolate user input into SPARQL after checking only
its scheme. The tested valid lifecycle produces one start and one end timestamp.

The public path is [`bin/sdaas`](../bin/sdaas#L7-L14) → [`sd` and
`sd_include`](../modules/core#L310-L367) → `sd_activity_start` or
`sd_activity_end` → [`sd sparql update`](../modules/sparql#L40-L60) →
[`sd_driver_update`](../modules/driver#L68-L79) → the configured driver.
The default CE driver is [W3C](../modules/w3c#L19-L34). Activity takes its target
from the SPARQL update context. A default-context override to `sid=ALT` reached
the alternate stub, and an update returning 37 propagated 37 through `end`.
A search of the checkout found no direct callers and no copied Activity suite.
KEES independently queries PROV activity timestamps for its
[`is stable` predicate](../modules/kees#L236-L250).

## Findings

### A1 · High · A scheme check allows invalid SPARQL IRI references

Both functions insert the argument between angle brackets twice after a
prefix-only validation. The downstream SPARQL update path passes the body
through to the driver. This bypasses the full IRIREF check used by
[`sd_driver_load`](../modules/driver#L100-L113).
[`start`](../modules/activity#L17-L28) · [`end`](../modules/activity#L32-L43)

A draining testdriver captured these calls. Its stdout started with
`update:STORE` when reached, followed by the submitted update.

| Public call | Status | Captured result |
| --- | --- | --- |
| `sd activity start urn:test:activity` | 0 | Both references were `<urn:test:activity>`. |
| `sd activity start 'urn:test:bad>'` | 0 | Both references were `<urn:test:bad>>`. |
| `sd activity end urn:` | 0 | Both references were `<urn:>`. |
| `sd activity start` | 1 | Empty stdout and no update. Stderr reported an invalid `activity_id`. |

Stderr was empty for the three submitted updates. The malformed delimiter
demonstrates that the argument can break the intended SPARQL term boundary.
Validate the complete IRIREF locally before generating SPARQL. Use the same
character constraints as the driver and preserve the five currently accepted
schemes. A temporary module override with the stricter check returned 1 for
the delimiter and bare scheme, with zero stub calls. The valid URN still
returned 0 and reached the driver.

The regression should run both commands with an ordinary URN and HTTP IRI,
a bare scheme, whitespace, a backslash and a closing delimiter. Expect one
update for each valid argument and status 1 with zero updates for each
invalid argument.

### A2 · Medium · Surplus operands are ignored and missing operands can exit the shell

Each function reads `$1` before checking arity. With the draining stub,
`sd activity end urn:test:activity unexpected` returned 0 and sent the same
update as the single-operand control. In a separate Bash 5.2 shell with
`set -u`, `sd activity start` exited 127 with `$1: unbound variable` on stderr
and empty stdout. The valid one-operand control still returned 0.
[`start`](../modules/activity#L17-L21) · [`end`](../modules/activity#L32-L36)

Check the operand count before reading positional parameters and report
ordinary usage failure. A temporary override returned 1 with a usage
diagnostic and no update for missing and extra operands. Add same-shell Bats
coverage with `set -u` and verify that the command returns 1 and execution
reaches a sentinel after the call for both missing and extra operands.

### A3 · Release integration · The imported header names a different rights holder

The header credits Mopso srl and refers to the repository license. The root
license and README name LinkedData.Center, and the header lists an RML mapper
dependency absent from both functions and the dispatch path. Confirm the
applicable source notice and preserve the confirmed attribution. Remove the
RML requirement from the header if it is an import remnant. Verify that the
module notice, repository release materials, and observed prerequisites agree.
[`activity` header](../modules/activity#L2-L10) · [Root license](../LICENSE) ·
[README license](../README.md#L111-L117)

## Verification and coverage

- `bash -n modules/activity` passed. ShellCheck 0.9.0 returned 1 with
  SC2236 on the guard at line 1.
- Built the CE CLI with `docker compose … build cli` and ran it with
  `docker compose … run --no-deps --rm -T cli -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH; …'`
  on a dedicated project and RDF store, with the published store port removed.
  Bash 5.3.9 ran the CLI probes. The packaged and mounted module copies
  compared equal. On the live store, `sd activity start urn:test:activity`
  twice then `sd activity end urn:test:activity` twice returned 0 each time.
  A SELECT counted `1,1` distinct timestamps.
  `sd activity end urn:test:end-first` returned 0 and created only
  `prov:endedAtTime` for its subject.
- End-before-start, two concurrent writers, and whether an end operation
  should require an existing activity type have no documented contract in
  the checkout. Preserve the observed end-before-start behavior in A1/A2.
  Treat any lifecycle change as a separate decision and test it explicitly.
