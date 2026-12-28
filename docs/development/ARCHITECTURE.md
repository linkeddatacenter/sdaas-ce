# Architecture

SDaaS-CE is a Bash command-line application for working with RDF data and SPARQL
stores. The container image packages the command, its modules, configuration,
and command-line dependencies.

## Repository map

- `bin/sdaas` is the executable entry point.
- `modules/` contains the core command implementation and its modules.
- `etc/sdaas/` contains runtime data, including the splash text and ontology
  vocabulary.
- `tests/unit/`, `tests/functional/`, and `tests/system/` contain the Bats test
  suites; `tests/data/` contains test fixtures.
- `Dockerfile` builds the CLI image. `docker-compose.yaml` defines the CLI and
  its RDF store test service.

## Command and module flow

`bin/sdaas` starts Bash with `modules/core` as its initialization file. The
`sd MODULE FUNCTION` command loads a module and invokes its matching
`sd_MODULE_FUNCTION` function. Module names must be nonempty and make
`__module_MODULE` a valid Bash identifier. `sd_include` caches only successful
loads and supports local overrides from `$HOME/modules` before loading the
installed module. `sd_include -f` reloads a module in the current shell and
redefines functions from the replacement file; functions removed from a module
remain defined until a fresh shell is started.

The main command paths are:

- `modules/core` provides command dispatch, shared helpers, configuration
  defaults, and module loading.
- `modules/sparql` implements query, update, and graph-loading commands.
- `modules/activity` records PROV activity timestamps through `sd sparql update`.
- `modules/kees` manages store initialization, locks, lifecycle queries and
  provenance. It uses SPARQL queries and updates plus the driver's erase operation.
- `modules/learn` prepares RDF and KEES provenance for `sd learn rule`,
  `sd learn file` and `sd learn resource`, then calls `sd sparql graph`.
- `modules/store` provides store-level erase and size commands.
- `modules/driver` validates store settings and dispatches operations to the
  selected driver.
- `modules/w3c` implements the W3C SPARQL protocol driver.
- `modules/testdriver` is a stub driver used by unit tests.
- `modules/view` exposes configuration, module, version, agent, and ontology
  information.

The default store is `STORE=http://kb:8080/sdaas/sparql` with
`STORE_TYPE=w3c`. Runtime configuration is supplied through shell environment
variables; the required `SDAAS_*` variables are set in the Dockerfile.

## KEES behavior

KEES and Learn read `SD_DEFAULT_CONTEXT` first, then process `-s` and repeated
`-D` options in order. The last value wins. Use space-separated `key=value`
assignments with no shell quoting inside a bundle. Metadata accepts `sid`,
`graph`, `source`, `graph_type`, `trust`, `activity_type`, `activity_id`,
`started_at` and `agent_id`. The graph operand overrides `graph`, which falls
back to `source`. For example, `sd kees metadata -D 'trust=0.5 source=urn:source' urn:graph`
adds provenance to an N-Triples stream. Graph resource identifiers retain
the MD5 digest of the graph IRI for compatibility.

Run **`sd kees boot` only with exclusive access**. It reads the lock owner,
erases the entire store including named graphs, then inserts the service
metadata and any saved owner together. It stops before erase on a failed or
ambiguous read. These separate requests are not atomic. A concurrent change
can be lost even if the two writes are combined after the read. If a write
fails, keep other writers stopped and inspect the store and owner with
`sd kees describe`. Restore a backup if the old data is needed. To finish a
reset, retry boot and have the original owner reacquire any missing lock
before resuming work.

`sd kees lock` defaults to `AGENT_ID`. Use `-a IRI` or `-D agent=IRI` for a
custom owner. A false ownership ASK retries indefinitely after a random
5–15 second delay. Update, query and decoding errors stop the command.
After a failed verification, check for a lock left by the preceding update.
Acquiring again as the same owner is idempotent. Use distinct owner IRIs for
independent processes. On shell exit, KEES releases each acquired lock only
if its recorded owner still holds it at the original endpoint. Explicit
`sd kees unlock` is administrative and clears any owner at that endpoint.

`sd kees is created` requires a creation date on a valid graph for the
selected endpoint. Likewise, `ingested`, `reasoned`, `enriched`, `published`
and `versioned` require their own completion timestamps, written by
`sd kees now` and read by `sd kees date`. `stable` requires a valid graph
and no visible `prov:Activity` missing a start or end timestamp. `invalid`
and `locked` check the selected graph directly. `empty` checks for the
absence of visible triples.

## Learn behavior

Learn uses the KEES context and store selection described above. Use
`-a PUT` to replace a graph or `-a POST` to append triples.

| Command | Input and graph selection | Default method |
| --- | --- | --- |
| `sd learn rule [GRAPH]` | Reads a SPARQL rule from stdin and queries the selected store. The graph operand overrides `graph`. If neither is set, Learn generates a UUID IRI. | POST |
| `sd learn file PATH` | Passes the resolved path to `rapper`. The default source is a percent-encoded `file://localhost` IRI. The graph defaults to the source. | PUT |
| `sd learn resource [URL]` | Fetches one URL with curl globbing disabled and parses the response with `rapper`. The URL overrides `source` and supplies the default graph. | PUT |

Learn stages the annotated N-Triples in a private file under `$TMPDIR`
(default `/tmp`). Allow enough space for the full annotated input. A failed
download, query, parse or metadata step stops the command before any graph
write. An empty stream succeeds without a write. Cleanup runs in a subshell
and preserves the caller's EXIT handler. Once the update starts, the store
determines what happens if the request fails.

## Tests

Unit tests use the stub driver and do not require a live RDF store. Use a
disposable `kb` service for functional and system tests because they erase
the store. `tests/functional/learnTest.bats` uses local Turtle and a Python
HTTP server on the CLI container's loopback interface.
`tests/system/keesTest.bats` uses local RDF.
`tests/system/gettingStartedCETest.bats` also needs network access to DBpedia.

## External commands

The Bash entry point, modules, and Bats tests invoke the following external
commands. The table records the providers and versions observed in the Ubuntu
26.04 validation images for 4.3.0 on amd64. These packages include utilities
inherited from the base image. APT resolves unpinned versions at build time and
the build installs the latest stable uv and uv-managed Python releases, so
later builds may install newer versions.

| Command | Package | Version |
| --- | --- | --- |
| `awk` | `mawk` | 1.3.4.20260129-1 |
| `basename` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `bash` | `bash` | 5.3-2ubuntu1 |
| `bats` (tests only, `MODE=test`) | `bats` | 1.13.0-1 |
| `cat` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `cp` (tests only) | `gnu-coreutils` | 9.7-3ubuntu2.1 |
| `csvtool` | `csvtool` | 2.4-3build6 |
| `curl` | `curl` | 8.18.0-1ubuntu2.9 |
| `date` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `env` (shebangs) | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `envsubst` | `gettext-base` | 0.23.2-1 |
| `find` | `findutils` | 4.10.0-3build2 |
| `grep` | `grep` | 3.12-1 |
| `head` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `jq` | `jq` | 1.8.1-4ubuntu2.2 |
| `ls` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `md5sum` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `mkdir` (tests only) | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `mktemp` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `pip`, `pip3`, `python`, `python3` | uv-managed CPython | 3.15.3 |
| `rapper` | `raptor2-utils` | 2.0.16-6build1 |
| `readlink` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `rm` | `gnu-coreutils` | 9.7-3ubuntu2.1 |
| `sed` | `sed` | 4.9-2ubuntu1 |
| `sleep` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `stat` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `tr` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `uv` | uv standalone installer | 0.14.0 |
| `xmllint` | `libxml2-utils` | 2.15.2+dfsg-0.1ubuntu0.3 |
