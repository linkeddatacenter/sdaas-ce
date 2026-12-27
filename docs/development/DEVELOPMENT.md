# Development

## Environment

The supported development environment is Docker Compose. The CLI image is
based on Ubuntu 24.04. `MODE` defaults to `test`, which installs Bats in the
image; use `MODE=prod` to build without test support. The CLI container mounts
the repository at `/workspace`.

## Build and run

From the repository root:

```sh
docker compose up -d --build
```

This builds the CLI image and starts the `cli` and `kb` services. The `kb`
service is the RDF store used by the functional and system tests.

## Tests

Run all suites from the repository root:

```sh
docker compose exec cli sdaas bats tests/{unit,functional,system}
```

To run a single suite, replace the brace expression with its directory, for
example `tests/unit`. Unit tests use `testdriver`; functional tests expect the
`kb` service at `http://kb:8080/sdaas/sparql`. System tests use the same store
and also require network access to retrieve the DBpedia test data.

Stop the services when finished:

```sh
docker compose down
```

The Dockerfile installs runtime tools used by the Bash modules, including
`curl`, `rapper` (`raptor2-utils`), `jq`, and XML/CSV utilities. Bats is
installed only when `MODE=test`.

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
