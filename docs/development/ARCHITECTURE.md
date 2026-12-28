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
`sd_MODULE_FUNCTION` function. `sd_include` caches loaded modules and supports
local overrides from `$HOME/modules` before loading the installed module.

The main command paths are:

- `modules/core` provides command dispatch, shared helpers, configuration
  defaults, and module loading.
- `modules/sparql` implements query, update, and graph-loading commands.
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

## Tests

Unit tests use the stub driver and do not require a live RDF store. Functional
and system tests use the `kb` service configured in `docker-compose.yaml`;
system tests also load a public DBpedia resource and therefore need network
access.

## External commands

The Bash entry point, modules, and Bats tests invoke the following external
commands. The table records the providers and versions observed in the Ubuntu
26.04 validation images for 4.2.2 on amd64 and arm64. These packages include
utilities inherited from the base image. APT resolves unpinned versions at
build time, so later builds may install newer revisions.

| Command | Package | Version |
| --- | --- | --- |
| `awk` | `mawk` | 1.3.4.20260129-1 |
| `basename` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `bash` | `bash` | 5.3-2ubuntu1 |
| `bats` (tests only, `MODE=test`) | `bats` | 1.13.0-1 |
| `cat` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `csvtool` | `csvtool` | 2.4-3build6 |
| `curl` | `curl` | 8.18.0-1ubuntu2.9 |
| `env` (shebangs) | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `envsubst` | `gettext-base` | 0.23.2-1 |
| `find` | `findutils` | 4.10.0-3build2 |
| `grep` | `grep` | 3.12-1 |
| `head` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `jq` | `jq` | 1.8.1-4ubuntu2.2 |
| `ls` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `rapper` | `raptor2-utils` | 2.0.16-6build1 |
| `readlink` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `rm` (tests only) | `gnu-coreutils` | 9.7-3ubuntu2.1 |
| `sed` | `sed` | 4.9-2ubuntu1 |
| `stat` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `tr` | `rust-coreutils` | 0.10.0-1ubuntu2~26.04.1 |
| `xmllint` | `libxml2-utils` | 2.15.2+dfsg-0.1ubuntu0.3 |
