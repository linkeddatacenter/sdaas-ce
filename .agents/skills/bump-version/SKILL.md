---
name: bump-version
description: Bump the SDaaS-CE codebase to an exact SemVer 2.0.0 identifier. Use for local release preparation and updates to runtime version metadata, release examples, and version-dependent tests.
---

# Bump the SDaaS-CE version

Use one version argument, for example `$bump-version 4.3.0-rc.1+build.7`.
The argument is the exact version the project will report. If the user omitted
it, ask for it. From the repository root, review `git status --short` and
preserve the user's existing edits. Run the helper with the requested version.

```bash
bash .agents/skills/bump-version/scripts/bump_version.sh '4.3.0-rc.1+build.7'
```

The helper validates SemVer 2.0.0, including prerelease and build identifiers,
and rejects leading zeroes in core numbers and numeric prerelease identifiers.
It updates `ENV SDAAS_VERSION` in `Dockerfile` and the Docker Hub example in
`README.md`. The app keeps the full SemVer. The image tag uses `_` in place of
the build metadata separator `+`. If the resulting tag exceeds 128 characters,
report the Docker tag limit while retaining the exact application version.

Search tracked files for the previous version reported by the helper with
`git grep -n -F`. Search
for `SDAAS_VERSION` and release tag definitions as well to catch current
references that may already be out of sync. Update active SDaaS-CE version
literals in packaging, documentation, and tests, if present. If the helper
reports a changed file layout, identify the current release declarations and
apply the same scoped updates there.

Use `Dockerfile` as the source for runtime metadata. The CLI version, agent
signature, and splash already read `SDAAS_VERSION`. Retain the Compose
development tag, the RDF store and Ubuntu versions, the KEES ontology version,
and historical release evidence such as dated plans and the observed package
inventory. `CHANGELOG.md` points to the GitHub Releases archive.

Run `git diff --check` and review the release diff. Rebuild the CLI and run
the focused Bats tests in the Docker Compose environment.

```bash
docker compose run --build --no-deps --rm cli bats tests/unit/coreTest.bats tests/unit/viewTest.bats
docker compose run --no-deps --rm cli -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH; sd view version && sd view agent -o ntriples'
```

Check the output version and the agent's `foaf:name` against the requested
identifier. Report the resulting version, files changed, and verification.
Keep the bump local to the working tree. Creating commits or tags and
publishing images or releases require a separate user request.
