# Code review of `modules/core`

Reviewed [the core module](../modules/core) at `865bc01` on `dev/4.3.0`, including
the CLI entry point, built-in callers and Bats tests. Line references refer to
that revision.

**Fix the shared HTTP retry policy first.** A transient failure can replay a
write or make a successful query return the wrong value. Then preserve
pipeline failures so scripts can act on them. The next priority is to make
module loading and command dispatch fail predictably.

## High priority — data integrity and false success

### H1. Automatic retries can repeat a SPARQL update

[`sd_curl`](../modules/core#L152) applies `--retry 3` to every request.
[`sd_w3c_update`](../modules/w3c#L16) sends a POST with `--data-binary @-`
through this helper. [Graph loading](../modules/w3c#L49) and
[store erasure](../modules/w3c#L79) use the same path.

A loopback HTTP stub read the entire request, answered 503, then answered
200. For `sd sparql update` it received **two identical 35-byte POST bodies**
and the CLI returned 0. If a store commits before an intermediary returns
503, the second request may apply the update again. An `INSERT DATA` with
fresh blank nodes is one example. The fixture counted requests. Whether
both updates commit depends on the store and the failure timing.

**Default writes to one attempt.** Keep the agent signature and compression
in the shared wrapper. Move retry selection to callers that know the
operation. A narrow first patch can append `--retry 0` in
`sd_w3c_update`, after the shared options. Report an unsuccessful request
without assuming whether the store committed it. Both queries and updates
use POST, so the HTTP verb alone cannot select this policy.

**Test with a local HTTP fixture** that counts complete requests.
Return 503 after consuming the update. Require one request, nonzero status
and empty stdout. Exercise graph loading through the same fixture.

### H2. A failed query attempt can become a successful result row

[`sd_w3c_query`](../modules/w3c#L34) adds `--fail-with-body` to the
[shared retries](../modules/core#L154). Curl writes the 503 body into the
same pipe as the next response. The final successful transfer returns 0,
so even correct [pipeline status handling](../modules/driver#L58) cannot
detect the extra bytes. The [CSV shortcuts](../modules/sparql#L59) then
select the wrong rows.

The fixture sent `temporary error\n` with status 503, followed by
`subject,object\nurn:a,urn:b\n` with status 200. These are the observed CLI
results with the final newline omitted from each cell.

| Command | Current stdout | Current status | With the proposed curl options | Status |
| --- | --- | --- | --- | --- |
| `sd sparql update` | Empty, two requests | 0 | Empty, one request | 1 |
| `sd sparql query -o csv` | `temporary error\nsubject,object\nurn:a,urn:b` | 0 | `subject,object\nurn:a,urn:b` | 0 |
| `sd sparql query -o csv-f1` | `subject` | 0 | `urn:a` | 0 |

**For queries, replace `--fail-with-body` with `--fail`** and
route diagnostics to stderr, e.g. with `--silent --show-error`. A temporary
shell override tested `--fail` for queries and `--retry 0` for writes in
the table above. This isolates HTTP error bodies. If retries must also
recover from interrupted successful responses, spool each attempt separately
and publish only a complete result, or disable retries for streamed output.

**Compare stdout byte for byte** for both query formats.
Also return only errors and check that stdout stays empty and the status
is nonzero. A stub that replaces `curl` with a successful `echo` cannot
exercise curl's handling of multiple responses.

### H3. Two callers discard upstream failures before `sd` sees them

[`sd_return_first_non_zero`](../modules/core#L117) already supports this
case. With the default shell options, two pipelines omit the check.

| Path | Injected failure | Observed outcome |
| --- | --- | --- |
| [`sd store size`](../modules/w3c#L74) | `sd_curl` returned 23 with no output | `csvtool` succeeded, yielding empty output and status 0 |
| [`sd view ontology`](../modules/view#L107) | The first RDF conversion returned 22 | `sd_abort` exited the producer with 2, the final converter accepted empty input and the command returned 0 |

These are caller defects. [`sd`](../modules/core#L230) receives 0 in both
cases, so `-A` cannot help. In a control probe, a driver query returning 23
reached the caller as 23 through [`sd_driver_query`](../modules/driver#L59).

**Propagate the first failure.** Call
`sd_return_first_non_zero "${PIPESTATUS[@]}"` immediately after each
pipeline, before logging or assigning anything. Keep the change local to
those callers. In Bats, stub the failing stage while leaving the consumer
successful. Assert 23 and 2 respectively, and distinguish a successful
size of `0` from an empty failed response.

## Medium priority — loading and dispatch

### M1. Module names pass one check and fail the next

[`sd`](../modules/core#L210) accepts hyphens in module names.
[`sd_include`](../modules/core#L125) interpolates the name into an
`eval` expression for a Bash variable. The hyphen in `local-view` is read
as a parameter expansion operator. With no such module on disk,
`sd_include local-view` returned 0. Then `sd local-view config` stopped
the noninteractive shell with `__module_local-view: invalid variable name`
at [line 227](../modules/core#L227). Help had already accepted that spelling.
[Driver selection](../modules/driver#L16) calls the loader directly and
skips the dispatcher's name check.

**Validate the module name inside the loader** before `unset`,
cache lookup or path construction. Share the rule with dispatch and help.
For the current marker scheme, require a valid identifier suffix and
compare the marker literally, for example
`local marker="__module_${module}"` followed by
`[[ ${!marker-} == 1 ]]`. Remove the parallel
[cache inspection via `eval`](../modules/view#L33). Keep function-name
validation separate. If hyphenated custom modules are a supported goal,
use a cache keyed by the original name to avoid ambiguous renaming.

**Test the same invalid name** through direct include, forced include, dispatch,
help and a configured driver. An invalid name should produce a controlled
error and allow the next command to run. Retain `w3c`, `testdriver` and
the documented local override precedence.

### M2. A failed include can become a cache hit

The [loader](../modules/core#L132) accepts any set marker. Modules set
their markers before initialization finishes. In a temporary
`$HOME/modules`, a module containing `__module_demo=1` followed by
`return 19` returned 19 on first include, **0 on the second**, then 127 on
dispatch. A `driver` override returning 41 also left `sd_include store`
reporting success because [store](../modules/store#L4) continued defining
functions. [SPARQL](../modules/sparql#L4) uses the same pattern.

Forced reload has a related problem. After loading the installed `view`,
replacing it with an override defining only `sd_view_name` and running
`sd_include -f view`, the old `sd_view_version` still ran. Clearing the
marker leaves previously defined functions in the shell.

**Cache only successful loads.** Capture the source status, clear the marker
on failure and return the original status. Require a valid marker after
successful initialization. Both modules should propagate dependency failures
with `sd_include driver || return $?`. For reload, track the functions owned by the
previous module or explicitly limit reload to redefining existing functions
and require a fresh shell for removal. Keep the source operation in the
current shell so definitions persist.

**Test retries in one shell.** In one Bats helper, include a failing fixture,
repair it, retry and confirm the new function runs. Count initializations
to verify cache hits. Use one `run` for the whole sequence because separate
Bats `run` calls isolate cache state.

### M3. Dispatch does not require the requested function to exist

[Line 230](../modules/core#L230) invokes a constructed command name.
`sd view nosuch` produced Bash's `command not found` and 127. Bash can
also search `PATH` for that name. A marker alone says nothing about the
requested function. With `__module_view=1` already set in a fresh shell,
even `sd view version` returned 127.

The [startup guard](../modules/core#L1) has a similar failure mode. With
`__module_core=0` present before the first source, startup returned 0
and left `sd` undefined. Check the expected marker value and the presence
of `sd` before skipping initialization.

**Check the handler with `declare -F`.** Build the name once. If the check
fails, log the missing module/function pair and return a documented status.
Preserving 127 minimizes compatibility impact.
Test a missing function with a valid module, a stale marker, and a
successful function receiving arguments containing spaces verbatim.

### M4. Abort behavior depends on where a failure occurs

[`sd`](../modules/core#L197) returns early for option, validation and
include failures. Only a dispatched command reaches the abort check.
The [current test](../tests/unit/coreTest.bats#L122) uses uppercase
`NONESISTENT`, which fails validation and satisfies its nonzero assertion
even without `-A`.

| Probe in an isolated shell | Observed outcome |
| --- | --- |
| `sd -A NONESISTENT NONESISTENT` | Returned 1, shell continued |
| `sd -A nosuch version` | Returned 3, shell continued |
| `sd -A view config extra` | Logged CRITICAL and exited 2 |
| Same command under `set -e` as a standalone command | Exited 1 before the abort check |
| `SD_ABORT_ON_FAIL=1` with `sd view version` | Printed the version and `1: command not found`, returned 0 |

**Define which failures trigger an abort.** Decide whether `-A` includes
usage and load errors. Preserve the ordinary return codes and apply the
chosen policy in one place. Parse
`SD_ABORT_ON_FAIL` as a boolean and compare it as data. Currently
`if $abort_on_fail` runs it as a command even on success. Capture handler
failure explicitly in a conditional so the dispatcher can handle it under
`errexit`. Check handlers that rely on implicit `errexit` when doing this.

**Check that the shell actually exited.** A returned 2 alone is ambiguous.
The following Bats case exercises a real handler failure. Repeat the check
with the environment setting and cover ordinary failure, missing modules
and invalid options separately.

```bats
@test "sd -A exits when a loaded handler fails" {
    run bash -c '
        source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
        sd -A view config extra
        echo continued
    '
    [ "$status" -eq 2 ]
    [[ "$output" == *"CRITICAL"* ]]
    [[ "$output" != *"continued"* ]]
}
```

### M5. Indirect validation can read a caller's local variable

[`sd_validate`](../modules/core#L96) declares `var` and `regexp` before
dereferencing a name. [Driver validation](../modules/driver#L9) accepts
letter-only store IDs, so both names are valid IDs. With an HTTP endpoint
and `var_TYPE=testdriver`, `sd_driver_validate var` returned 2. A store
named `module` passed direct driver validation but failed via
`sd store size -s module` because [`sd` declares `module`](../modules/core#L210).
The uppercase `MYSTORE` control succeeded.

**Keep internal names outside the store-ID grammar.** Prefix locals in this
call chain with `_sd_`, or resolve the endpoint before introducing conflicting
locals and pass the value explicitly.
Guard indirect references against missing names. Test `var`, `regexp`,
`module` and `MYSTORE` through the public command with `testdriver`.

## Medium priority — initialization, logging and shared state

### M6. A failed UUID read produces a reusable graph and agent ID

[`sd_uuid`](../modules/core#L239) writes the prefix before reading the
UUID. [Startup](../modules/core#L259) ignores the assignment status.
[`sd_sparql_graph`](../modules/sparql#L74) masks it with `local`.
When a stub failed only the UUID read, startup succeeded, `sd view agent`
emitted `<urn:uuid:>`, and the test driver received `STORE urn:uuid: POST`.
Repeated calls can target the same graph.

**Read and check the UUID before emitting the complete ID** with
`printf`. Handle failure at startup and generate a graph ID only when
no explicit graph was supplied. Test read failure,
empty input, two distinct successful IDs and the explicit-graph path.

### M7. The logger alters messages and can exceed its size limit

At [line 82](../modules/core#L82) the quotes end before `$ARG_MESSAGE`.
In a directory containing `alpha` and `beta`, `sd_log 'Got  *  in query'`
printed `Got alpha beta in query`. Even `sd_log -S 5 'a * bfoo'` printed
`a alpha beta b`. This also affects [update diagnostics](../modules/w3c#L27).

**Use a fixed format and quote every value.**

```bash
printf '[%s] [sdaas-%s %s] %s\n' \
    "$mnemonic" "$$" "${FUNCNAME[1]-}" "$ARG_MESSAGE" >&2
```

[Size parsing](../modules/core#L43) also evaluates arithmetic expressions.
`-S 2+3` selected five characters, while `-S 08` terminated the probe
shell. Validate bounded decimal digits before base-10 conversion. Normalize
the [log threshold](../modules/core#L81) once or reject invalid settings.
`SD_LOG_PRIORITY=ERROR` silently suppressed an ERROR message in the probe.

**Test in `$BATS_TEST_TMPDIR` with known filenames.** Check
literal wildcards, repeated spaces, newlines, the configured message limit,
invalid sizes and empty stdout. Keep the existing 1,024-byte attachment test.

### M8. The pipeline helper overwrites shell state

[`sd_return_first_non_zero`](../modules/core#L117) uses an undeclared loop
variable. With `element=keep`, calling it with `0 7 9` returned 7 and left
`element=7`. With a read-only `element` the probe failed with status 1.
The helper runs in the caller's shell after queries and RDF conversion.

**Use a dedicated local** such as
`local _sd_pipeline_status`, quote the returned status and explicitly
return 0 after the loop. Assert the caller's value survives success and
failure, including an empty argument list and multiple nonzero statuses.

## Smaller fixes and integration boundaries

| Location | Observation | Fix hint and check |
| --- | --- | --- |
| [URL encoding](../modules/core#L191) | `echo -n` consumed `-n`, `-e`, `-E` and `-ne` as flags. Each encoded as an empty string with status 0. | Use `printf '%s' "$1"` before `jq`. Keep the pipeline status check. Test those literals, empty input and embedded newlines. |
| [Error status](../modules/core#L111) | In a host Bash 5.2.21 probe, `sd_error "failure" 256` logged ERROR and returned 0. The only tracked caller is a unit test. | Validate the optional status as a decimal integer from 1 to 255, fall back to 1 for invalid values and quote the return argument. Cover the default, 3, 255 and 256. |
| [Log attachments](../modules/core#L40) and [file reads](../modules/core#L83) | A readable directory produced a `head` error, a misleading continuation message and status 0. A leading dash was parsed by `readlink`. The small-file branch uses unbounded `cat`. | Use `readlink -f --`, require a readable regular file, check `stat` separately from `local` and cap the read even if the file grows. Test directory, missing, dash-prefixed and boundary-size files. |
| [CLI startup](../bin/sdaas#L4) and [core initialization](../modules/core#L250) | `sdaas -c 'sd view version'` returned 127. Bash's noninteractive invocation skipped the init file. Tests explicitly source core. | Document the explicit source pattern below for batch use. Quote the init-file path and test both modes before changing entry-point semantics. Preserve the existing Bats invocation. |
| [Optional arguments](../modules/core#L210) and [diagnostics](../modules/core#L82) | Under `set -u`, `sd view` stopped at an unbound `$2` and a top-level `sd_log` stopped at `FUNCNAME[1]`. | Check argument counts before dereferencing and default optional values. Test missing arguments in a child shell with `nounset` enabled. |
| [Transfer time limit](../modules/core#L154) | The installed curl manual describes `--retry-max-time 30` as a retry budget. An individual transfer can outlast it. | If bounded execution is required, provide configurable connection and transfer timeouts. Test a stalled fixture and allow long-running SPARQL operations. |
| [Default context](../modules/core#L24), [store](../modules/store#L14) and [SPARQL](../modules/sparql#L31) | Core supplies `sid=STORE`. Callers parse this setting and `-D` with `eval "declare …"`. The supported context syntax is unclear. | Inventory existing keys before replacing the duplicated parsing with explicit assignments. Preserve the [tested option ordering](../tests/unit/sparqlTest.bats#L33) and exercise values with spaces. |

## Verification and coverage

The Ubuntu 26.04 Compose CLI used Bash 5.3.9, curl 8.18.0 and jq 1.8.1.
The installed core matched the checkout byte for byte. The Compose home
directory was `/workspace/`, so repository modules took precedence over
installed copies. Loader fixtures used a temporary home.

```bash
bash -n modules/core
shellcheck --shell=bash --format=gcc modules/core bin/sdaas
docker compose run --build --no-deps --rm -T cli bats tests/unit
docker compose run --no-deps --rm -T cli -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view version'
```

Syntax validation passed. ShellCheck 0.9.0 returned 1 with diagnostics,
including SC2027/SC2086 on the log message and SC2155 on the file size.
**All 49 unit tests passed**, including 14 core tests. The batch command
printed `4.2.2`. The additional probes used disposable shells, driver
stubs and a loopback HTTP fixture.
The live-store functional and DBpedia system suites were outside this
review.

When adding the regression cases, also assert the status of the
[last validation call](../tests/unit/coreTest.bats#L93). Bats `run`
captures the result for inspection and that test currently ends without
checking it.
