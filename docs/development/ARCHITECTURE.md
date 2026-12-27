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
