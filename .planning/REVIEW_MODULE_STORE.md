# Module review: `store`

## Scope and revision

- Reviewed the complete [`modules/store`](../modules/store) module: `sd_store_erase` and `sd_store_size`, including initialization, option parsing, driver calls, callers, and applicable tests.
- Branch: `dev/4.3.0`; short commit: `c7820e7`.
- The working tree was clean at the start of this review. There are no staged or unstaged differences in `modules/store`, `tests/unit/storeTest.bats`, or `tests/functional/storeTest.bats`.
- No previous `REVIEW_MODULE_STORE.md` existed, so there were no prior notes or decisions to preserve.

## Summary

The driver calls themselves propagate their final status, and the existing unit and isolated W3C tests pass. The consequential defects are before the driver boundary: both commands evaluate context text as shell code, ignore malformed context declarations, and silently accept unexpected operands. In particular, malformed input or an extra operand does not prevent `sd_store_erase` from erasing the default store.

Findings are ordered by impact and likelihood. STORE-1 and STORE-2 share source lines but require distinct regression cases: removing code evaluation alone would not make all malformed declarations fail, while checking declaration status alone would not prevent successful injected commands.

## Findings

### STORE-1 — High: context declarations execute arbitrary shell code

**Responsible source:** [`modules/store:17`](../modules/store#L17), [`modules/store:21`](../modules/store#L21), [`modules/store:34`](../modules/store#L34), and [`modules/store:38`](../modules/store#L38).

Both functions interpolate `SD_DEFAULT_CONTEXT` and every `-D` argument into `eval "declare ..."`. The input is therefore parsed as shell syntax, not as a declaration value. This affects the public `sd store size` and `sd store erase` paths as well as direct function calls.

**Reproduction:** in fresh Compose CLI child shells, with `STORE_TYPE=testdriver` and a marker path in `MARKER`:

```bash
sd store size -D 'sid=STORE; printf exploited > "$MARKER"'
```

Observed: status `0`, stdout `STORE\nSTORE`, empty stderr, and the marker file was created. A passing control using `-D sid=STORE` returned the same status/stdout but did not create the marker.

The environment-based path was also reproduced:

```bash
SD_DEFAULT_CONTEXT='sid=STORE; printf exploited > "$MARKER"' sd store erase
```

Observed: status `0`, stdout `STORE\nSTORE`, empty stderr, and the marker file was created. These probes used only the stub driver; no RDF store was contacted.

**Expected versus actual:** a context declaration should select command context without executing commands. Instead, a caller that forwards untrusted or accidentally shell-like declaration text grants execution with the CLI user's privileges. The successful driver status also conceals the side effect.

**Focused fix:** replace all four `eval` uses with a non-evaluating context parser. Validate the supported declaration grammar and assign `sid` directly after validation; do not merely move arbitrary text into another assignment builtin. Abort before driver dispatch on invalid input. Preserve the tested last-option-wins behavior of `-s` and `-D`. No in-repository use of variable names other than `sid`, multiple declarations in one string, or shell expansion in a declaration was found. If those are intended external contracts, their safe grammar needs an explicit compatibility decision.

**Regression checks:** for both functions and both context sources, pass a declaration containing a command separator or command substitution and assert nonzero status, no marker creation, no stdout from a driver, and no erase/size driver invocation. Retain valid `sid=STORE`/`sid=MYSTORE` controls and precedence tests.

**Temporary fix probe:** an ephemeral function override using a `^sid=([a-zA-Z]+)$` parser, direct `sid` assignment, and immediate failure on invalid input was tested without changing repository files. Valid size returned `SIZE:STORE`; injected `-D`, injected `SD_DEFAULT_CONTEXT`, malformed input, and empty input all returned `1`, created no marker, and did not call the stubbed driver. This supports the approach but is not an implementation.

### STORE-2 — High: malformed declarations fall through to operations on the default store

**Responsible source:** the unchecked `eval` statements at [`modules/store:17`](../modules/store#L17), [`modules/store:21`](../modules/store#L21), [`modules/store:34`](../modules/store#L34), and [`modules/store:38`](../modules/store#L38), followed by unconditional driver calls at [`modules/store:27`](../modules/store#L27) and [`modules/store:44`](../modules/store#L44).

The return status from either declaration is discarded. Even when Bash rejects the declaration, the function continues with the existing `sid`, normally `STORE`.

**Reproduction:** with the isolated `testdriver`:

```bash
sd store erase -D bad-name
```

Observed: status `0`; stdout `STORE\nSTORE`; stderr:

```text
/workspace//modules/store: line 21: declare: `bad-name': not a valid identifier
```

The equivalent `SD_DEFAULT_CONTEXT=bad-name sd store erase` also returned `0`, emitted `STORE\nSTORE`, and reported the invalid identifier at line 17. Thus a diagnostic on stderr does not imply failure. With the real W3C driver, the same control flow reaches `DROP SILENT ALL` for the default store rather than rejecting the malformed request.

An empty declaration is another observed consequence:

```bash
STORE_REVIEW_SECRET=do-not-disclose sd store size -D ''
```

Observed: status `0`; stdout totaled 16,288 bytes, including shell variables such as `STORE_REVIEW_SECRET=do-not-disclose` and ending with the normal `STORE\nSTORE` driver output. Depending on the caller's environment, this can disclose configuration or credentials in command output/logs.

**Expected versus actual:** malformed or empty context input should produce a nonzero status, no variable dump, and no driver operation. Actual behavior can perform a destructive default-store erase after a syntax error.

**Focused fix:** have the non-evaluating parser from STORE-1 reject empty, malformed, and unsupported declarations and return immediately before dispatch. Do not rely only on `eval ... || return`: `declare` can return success for injected command sequences and an empty declaration prints variables with success.

**Regression checks:** parameterize both functions over malformed `-D`, empty `-D`, malformed `SD_DEFAULT_CONTEXT`, and empty input. Assert nonzero status, no operation invocation, no default-store fallback, and no environment variable text in stdout/stderr. The passing valid-declaration control must still invoke the requested operation exactly once. The temporary parser described in STORE-1 met these criteria in its focused probe.

### STORE-3 — Medium: unexpected operands are ignored, including by `erase`

**Responsible source:** both `getopts` loops end without shifting or checking remaining arguments at [`modules/store:18-L27`](../modules/store#L18-L27) and [`modules/store:35-L44`](../modules/store#L35-L44).

**Reproduction:** with `testdriver`:

```bash
sd store erase unexpected
sd store size unexpected
```

Observed for each: status `0`, stdout `STORE\nSTORE`, and empty stderr. By contrast, the invalid-option control `sd store erase -x` returned `1`, produced no stdout, and logged `Invalid option: -x .` on stderr.

**Expected versus actual:** these commands have no positional operands in their implementation or tests, so remaining operands should be rejected. Currently `sd store erase MYSTORE`, for example, does not select `MYSTORE`; it proceeds against the default `STORE`. Options after the first operand are likewise outside the parsed option sequence.

**Focused fix:** after option parsing, shift consumed options and require zero remaining arguments. Emit a clear error and return nonzero before driver validation or dispatch for either command.

**Regression checks:** for each function, test one operand, multiple operands, and an operand followed by `-s MYSTORE`; assert nonzero status and no driver invocation. Keep valid no-operand and valid-option controls. The temporary override included this check and rejected `sd store erase unexpected` with status `1` and no driver call.

## Call and dependency trace

1. Public commands enter through [`sd`](../modules/core#L310-L368). `sd_include store` loads the module, and dynamic dispatch constructs `sd_store_erase` or `sd_store_size` before forwarding the remaining arguments.
2. [`modules/store:7`](../modules/store#L7) loads `driver`. Each public function initializes `sid=STORE`, applies `SD_DEFAULT_CONTEXT`, parses `-s`/`-D` in order, and invokes its matching driver function as the last command. The final driver status is therefore preserved on ordinary paths.
3. [`sd_driver_validate`](../modules/driver#L12-L41) validates the indirect store variable, defaults a missing driver type to W3C, loads the driver, and calls driver validation. [`sd_driver_size`](../modules/driver#L94-L104) and [`sd_driver_erase`](../modules/driver#L108-L117) then dynamically dispatch to the selected type. The findings above occur before these boundaries and belong to `store`.
4. [`testdriver`](../modules/testdriver#L7-L15) prints its arguments for validation and for each operation. This explains the two `STORE` lines in successful public CLI/probe output.
5. The real paths are [`sd_w3c_size`](../modules/w3c#L77-L80), which runs a count query and propagates pipeline failures, and [`sd_w3c_erase`](../modules/w3c#L83-L85), which submits `DROP SILENT ALL`. No defect in those downstream implementations is claimed by this review.
6. Literal caller searches found the dedicated unit/functional suites and public `sd store` coverage in `tests/unit/w3cTest.bats`; no other production module directly calls `sd_store_erase` or `sd_store_size`.

## Verification

### Static checks

```bash
bash -n modules/store
```

Passed with status `0`.

```bash
shellcheck --shell=bash --format=gcc modules/store
```

ShellCheck 0.9.0 returned status `1` for one style diagnostic only: `SC2236` at line 1 (`Use -n instead of ! -z`). No additional lint finding was treated as a behavioral defect.

### Relevant test suites and public dispatch

The already-running Compose `cli` service was used without an image build. The container ran Bash 5.3.9 and Bats 1.13.0; `$HOME/modules/store` and `$SDAAS_INSTALL_DIR/store` were byte-identical at verification time, and `sd_include` selected the workspace copy.

```bash
docker compose exec -T cli bats tests/unit/storeTest.bats
```

Passed all 3 tests: erase interface, size interface, and unusual store identifiers.

```bash
docker compose exec -T cli sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && STORE=http://dummy.example.org/sparql && STORE_TYPE=testdriver && sd store size'
```

Passed with status `0` and stdout `STORE\nSTORE`, confirming public dynamic dispatch.

```bash
docker compose exec -T cli bats --filter 'w3c (erase|size)' tests/unit/w3cTest.bats
```

Passed all 3 selected tests: failed erase is not retried, failed size query status is propagated, and an empty store returns `0`. These tests used loopback fixtures or stubs, not `kb`.

### Focused probe outcome matrix

All rows used fresh child shells, `STORE=http://dummy.example.org/sparql`, and `STORE_TYPE=testdriver`. Marker files and captured output were under a temporary `/tmp/opencode` directory in the container and were removed afterward.

| Case | Status | Stdout | Stderr / side effect |
| --- | ---: | --- | --- |
| Valid `-D sid=STORE` control | 0 | `STORE\nSTORE` | Empty; marker absent |
| Invalid `-x` control for erase | 1 | Empty | Invalid-option diagnostic; marker absent |
| Injected `-D` for size | 0 | `STORE\nSTORE` | Empty; marker created |
| Injected `SD_DEFAULT_CONTEXT` for erase | 0 | `STORE\nSTORE` | Empty; marker created |
| Malformed `-D bad-name` for erase | 0 | `STORE\nSTORE` | Invalid-identifier diagnostic; operation continued |
| Malformed default context for erase | 0 | `STORE\nSTORE` | Invalid-identifier diagnostic; operation continued |
| Empty `-D ''` for size | 0 | 16,288 bytes total, including driver output | Included the probe secret in stdout; empty stderr |
| Extra operand for erase | 0 | `STORE\nSTORE` | Empty |
| Extra operand for size | 0 | `STORE\nSTORE` | Empty |

## Test assessment and coverage gaps

- [`tests/unit/storeTest.bats:17-52`](../tests/unit/storeTest.bats#L17-L52) checks Bats `status` after each `run` and covers default selection, `-s`, `-D`, missing stores, and option precedence. Its unusual-identifier cases also pass.
- Those tests assert only the first output line. Because `testdriver` emits the store identifier during both validation and the requested operation, they do not independently prove that erase/size was invoked exactly once. New failure-path tests should use distinguishable stubs or counters and assert no driver operation.
- No tests cover declaration injection, malformed/empty declarations, variable disclosure, remaining operands, or the requirement that invalid input prevent an erase.
- [`tests/functional/storeTest.bats`](../tests/functional/storeTest.bats) was read but deliberately not run: it erases and writes the shared `kb` service while other module agents may be using it. Consequently, this review did not independently verify a successful live-W3C erase or count against `kb`. No destructive shared-store tests were performed.
- The temporary parser was a focused probe, not a committed fix. Compatibility with undocumented external uses of generic/multi-variable `-D` declarations remains the only contract decision identified; all repository examples and tests use one `sid=name` declaration.
