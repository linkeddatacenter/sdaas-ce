# Development

## Environment

The supported development environment is Docker Compose. The CLI image is
based on Ubuntu 26.04. `MODE` defaults to `test`, which installs Bats in the
image; use `MODE=prod` to build without test support. The CLI container mounts
the repository at `/workspace`.

## Build and run

From the repository root:

```sh
docker compose up -d --build
```

This builds the CLI image and starts the `cli` and `kb` services. The `kb`
service is the RDF store used by the functional and system tests.

## Batch use

`bin/sdaas` starts an interactive shell with `modules/core` as its init file.
Bash does not read `--init-file` for noninteractive `-c` commands, so source
the core module explicitly in batch commands:

```sh
sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view version'
```

In an interactive `sdaas` shell, `sd` is available directly and
`$SDAAS_VERSION` reports the configured version.

## Tests

Run all suites from the repository root:

```sh
docker compose exec cli sdaas bats tests/{unit,functional,system}
```

To run a single suite, replace the brace expression with its directory, for
example `tests/unit`. Unit tests use `testdriver`. Functional and system tests
erase data, so use a disposable `kb` service at `http://kb:8080/sdaas/sparql`.
The [Learn](ARCHITECTURE.md#learn-behavior) functional suite serves Turtle
on an ephemeral loopback port using the CLI image's Python standard library.
The KEES walkthrough uses local RDF. Only the getting-started walkthrough
needs network access to retrieve the DBpedia test data.

### Alternate SPARQL endpoints

Functional and system tests use the W3C driver and default to
`http://kb:8080/sdaas/sparql`. To evaluate another SPARQL 1.1 endpoint, set
`SDAAS_TEST_STORE` in the environment of the Bats process:

```sh
export SDAAS_TEST_STORE=https://rdf.example.org/sparql
bats tests/functional tests/system
```

The test files copy this value into `STORE` (or `TESTSTORE` in the W3C driver
tests), so you do not need to set `STORE` separately for Bats. For direct SDaaS
commands outside the test suites, set `STORE` to the alternate endpoint and
select the W3C driver:

```sh
export STORE="$SDAAS_TEST_STORE"
export STORE_TYPE=w3c
```

The endpoint must be reachable from the environment running Bats, normally the
`cli` container, rather than only from the host. It must accept SPARQL Query and
Update requests through the W3C protocol without vendor-specific authentication.
Store-specific SPARQL behavior can affect the results, so an endpoint is not
considered supported until the suites have passed against it.

**Use only a disposable, exclusively owned test database.** The suites erase
all default and named graph data. Never point them at a production or shared
store.

The KEES functional suite also uses a secondary endpoint IRI to verify store
selection. By default it appends `#sdaas-alt` to the primary URL. A URL fragment
creates a distinct metadata IRI without changing the HTTP request target. Set
`SDAAS_TEST_ALT_STORE` only if a different secondary URL is required.

#### Example: using QLever instead of blazegraph

The following commands replace the Blazegraph `kb` container from the README's
manual setup and use its `myvpn` network. The default W3C driver works with
QLever without additional modules. The example pins QLever 0.7.0; the `latest`
tag tracks the development branch.

Create an empty index and start QLever as `kb`:

```sh
QLEVER_DATA="$(mktemp -d)"
docker run --rm \
  -u "$(id -u):$(id -g)" \
  -v "$QLEVER_DATA:/data" -w /data \
  adfreiburg/qlever:0.7.0 \
  -c 'qlever-index -i /data/sdaas -F ttl </dev/null'
docker run --network myvpn --name kb --network-alias kb -d \
  -u "$(id -u):$(id -g)" \
  -v "$QLEVER_DATA:/data" -w /data \
  adfreiburg/qlever:0.7.0 \
  -c 'qlever-server -i /data/sdaas -p 8080 --no-access-check'
```

The `--no-access-check` option is only suitable for a disposable local test
store. QLever updates are not persisted by default. No `SDAAS_TEST_STORE`
override is needed with this setup because QLever also accepts the default test
URL `http://kb:8080/sdaas/sparql`. You can delete `$QLEVER_DATA` after removing
the `kb` container.


## Python and uv

The image provides Python for scripts and data processing and uv for Python
version and dependency management. Typical commands inside the container are:

```sh
python script.py
python3 -m venv .venv
uv venv
uv run python script.py
uv pip install <package>
```

Python runtime installations managed by uv are stored in `/opt/python`, as
configured by `UV_PYTHON_INSTALL_DIR`.

## Contribution conventions

- Keep source code and repository documentation in English. Use the
  contributor's preferred language for chat.
- Follow the existing Bash module pattern: `sd_MODULE_FUNCTION` function names
  and `sd_include` for module dependencies.
- Keep behavior and module boundaries consistent with
  [the architecture guide](ARCHITECTURE.md).
- Add or update the relevant Bats tests when changing behavior.
- Do not report a build or test command as verified unless it has actually
  been run successfully in the relevant environment.
