# Agent instructions

SDaaS-CE is a Bash CLI for RDF and SPARQL workflows. Read
[`docs/development/ARCHITECTURE.md`](docs/development/ARCHITECTURE.md) for the
module map and
[`docs/development/DEVELOPMENT.md`](docs/development/DEVELOPMENT.md) for
environment and test commands.

These instructions apply to all agent work in this repository.

## Working rules

- Be direct and truthful; do not flatter, agree without evidence, or invent
  repository behavior. State uncertainty and distinguish verified facts from
  assumptions.
- Keep source code and committed documentation in English. Chat may use the
  user's language.
- Preserve the Bash module conventions and module boundaries described in the
  architecture guide. Prefer focused changes and follow nearby patterns.
- Keep guidance consistent with the existing README, Dockerfile, Compose
  configuration, and tests. If documented instructions conflict with the
  repository, verify the repository and update the documentation rather than
  repeating outdated instructions.
- Add or update Bats tests for behavior changes. Run the smallest relevant test
  suite; use the development guide for prerequisites and commands. Report
  commands that could not be run and why.
- Do not add directory-specific agent instructions or skills unless a
  concrete, recurring need justifies them. Avoid duplicating the root
  instructions.
