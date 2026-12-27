# SDaaS-CE 4.2.2 — Technology Stack Upgrade Plan

## Goal

Prepare release **4.2.2** as a technology-only upgrade of the SDaaS-CE
container stack to **Ubuntu 26.04 LTS**. This release must contain only the
base-image/dependency upgrade and the minimum metadata or compatibility edits
needed to build, run, and test the existing application on that stack.

This is a plan, not an implementation. Do not add product features, change
application behavior intentionally, or perform unrelated cleanup as part of
4.2.2.

## Current repository baseline

| Area | Current state | Planned treatment |
| --- | --- | --- |
| Container base | `Dockerfile`: `ubuntu:24.04` | Move to the official Ubuntu 26.04 LTS image tag. Verify tag availability and both target architectures before implementation. |
| Runtime packages | `curl`, `gettext-base`, `ca-certificates`, `raptor2-utils`, `jq`, `csvtool`, `libxml2-utils`, installed through APT | Keep the same capabilities; verify package names, availability and CLI behavior on 26.04, changing only what is required. |
| Bash | Supplied by the Ubuntu image; starts the CLI via `bin/sdaas` | Verify shell behavior and startup on the newer Bash; no application refactor planned. |
| Test dependency | Bats installed only when `MODE=test` | Preserve the test/production distinction and verify Bats compatibility. |
| Application version | `SDAAS_VERSION="4.2"` in `Dockerfile` | Set to `4.2.2`; verify version output and derived agent signature. |
| Test RDF service | `docker-compose.yaml`: `linkeddatacenter/sdaas-rdfstore:2.2.1` | Keep unchanged; use it to check client compatibility. |
| Release example | `README.md` shows build variables for 4.2.1 | Update only the version example to 4.2.2. |
| Published platforms | README build example targets `linux/arm64,linux/amd64` | Preserve and verify both platforms. |
| Compose tooling | `docker compose` used by development instructions | Out of scope; do not upgrade Compose or Docker Engine. |

The modules rely on `rapper` for RDF parsing/serialization, `jq` for URI
encoding, `csvtool` for CSV results, `xmllint` for SPARQL XML results, and
`curl` for HTTP/SPARQL requests. These usage points make package CLI and output
compatibility more important than package version equality.

## Scope

### Included

- Change the container base image to Ubuntu 26.04 LTS.
- Preserve the existing runtime and test capabilities, resolving package
  renames or availability changes only where necessary.
- Set the application release metadata to 4.2.2 and update the README
  publication example accordingly.
- Make minimal compatibility adjustments strictly required for the existing
  CLI and tests to work on the new base image.
- Verify test and production builds, supported architectures, and applicable
  test suites.

### Excluded

- Features, intentional behavior changes, refactoring, unrelated dependency
  updates, or unrelated documentation changes.
- Updating `linkeddatacenter/sdaas-rdfstore:2.2.1`.
- Updating Docker Compose, Docker Engine, or the CI/release infrastructure.
- Pinning all APT packages or changing package-management strategy unless
  evidence from this upgrade makes that necessary.

## Work plan

1. **Confirm the target image and package supply**
   - Check the official Ubuntu image/tag for 26.04 LTS and confirm it supports
     `linux/amd64` and `linux/arm64`.
   - Check that Bash, `curl`, `gettext-base`, CA certificates, Raptor utilities
     (`rapper`), `jq`, `csvtool`, `libxml2-utils` (`xmllint`), and Bats are
     available from the 26.04 repositories for each target platform.
   - Record package names and versions used in the candidate image. Do not use
     a floating `latest` tag in place of the explicit 26.04 LTS target.

2. **Update the container definition**
   - Change `FROM ubuntu:24.04` to the verified Ubuntu 26.04 LTS tag.
   - Preserve the existing minimal package install, runtime variables, file
     copies, permissions, user ID/workspace, entrypoint, and `MODE=test` logic.
   - Adjust package names or install steps only if required by Ubuntu 26.04.
   - Set `SDAAS_VERSION` to `4.2.2`; retain the existing version mechanism.

3. **Align release-facing metadata**
   - Change only the README image build example's patch value from 1 to 2.
   - Do not rewrite unrelated installation or development documentation.

4. **Build and inspect both image modes**
   - Build with test support (`MODE=test`) and production mode (`MODE=prod`).
   - For each image, verify startup, the non-root `sdaas` user, expected
     environment/entrypoint, and `sdaas view version` output of `4.2.2`.
   - Confirm `bats` is available in test mode and absent in production mode.
   - Build for both `linux/amd64` and `linux/arm64`; investigate any package
     availability or build differences rather than silently dropping a
     published platform.

5. **Run regression checks against the unchanged application and store**
   - Run unit tests with the 26.04 test image.
   - Start the existing Compose test environment without changing the RDF
     store image; run functional tests, then system tests where network access
     to the external test data is available.
   - Pay particular attention to RDF parser/serializer output, SPARQL CSV/XML
     handling, HTTP error handling, and shell startup.
   - Compare failures with the baseline where possible. Report external
     service/network failures as blocked checks, not as passing tests.

6. **Review release scope**
   - Review the complete diff and discard any unrelated changes.
   - Record tested image/tag and package versions, build platforms, test
     outcomes, and any compatibility fixes.
   - Confirm the resulting 4.2.2 change is limited to the LTS/dependency
     upgrade and the minimal release metadata or compatibility changes it
     requires.

## Risks and incompatibilities

| Risk | Possible effect | Mitigation / decision rule |
| --- | --- | --- |
| Ubuntu 26.04 package changes | A package may be renamed, split, removed, or unavailable on one architecture; APT resolution may fail. | Verify package availability for both platforms first. Replace a package only with a provider of the same required capability; document the reason. |
| Bash version change | Startup or shell semantics may expose assumptions in existing Bash modules. | Run unit and integration suites; investigate failures at startup and in scripts before considering code changes. |
| RDF toolchain changes | New Raptor/`rapper` behavior may alter parsing, accepted syntax, or serialization output. | Test ontology loading and representative RDF formats; compare output and fix only regressions introduced by the base upgrade. |
| `jq`, `csvtool`, or `xmllint` CLI changes | URI encoding, CSV row handling, or XML XPath extraction may differ or fail. | Run unit and functional SPARQL cases that exercise each utility and verify output shapes, not just exit codes. |
| `curl` and CA changes | TLS/certificate handling, HTTP flags, retries, or error bodies may differ. | Exercise HTTP/SPARQL success and failure paths, including TLS where available; retain current request semantics. |
| Bats changes | New Bats version may change test syntax/runtime behavior or test discovery. | Run the complete unit suite using Bats installed from 26.04 and verify Bats remains test-mode-only. |
| Architecture gaps | A base image or package may not support `arm64` or `amd64`, breaking multi-platform publication. | Validate each architecture independently; do not remove a platform without a separate explicit decision. |
| Existing RDF store compatibility | New client tools may reveal differences against `sdaas-rdfstore:2.2.1`. | Keep the store pinned as agreed. Isolate client/store incompatibility and do not upgrade the service as an implicit workaround. |
| Non-reproducible APT inputs | Repository updates can change installed patch versions over time. | Record resolved package versions for the release build. Add pins only if reproducibility or a confirmed incompatibility requires them; avoid broad pinning by default. |
| External test dependencies | Functional/system tests depend on the RDF service; system tests also require network access and external DBpedia data. | Report each suite separately and identify infrastructure/network blocks explicitly. Never count an unrun suite as passing. |
| Version metadata consumers | Changing `SDAAS_VERSION` changes version output and the generated agent signature. | Verify existing version tests and inspect affected signature expectations; make no unrelated signature changes. |

## Validation and acceptance criteria

The upgrade is ready for 4.2.2 only when all applicable criteria are met:

- The production and test images build from the Ubuntu 26.04 LTS base.
- Both `linux/amd64` and `linux/arm64` builds succeed.
- Runtime tools used by the application are installed and their relevant
  command-line behavior is verified.
- The test image contains Bats; the production image does not.
- The CLI starts as the expected non-root user and reports version `4.2.2`.
- Unit tests pass. Functional and system test results are recorded separately;
  any external blockers are named and are not reported as passes.
- The test environment continues to use the unchanged
  `linkeddatacenter/sdaas-rdfstore:2.2.1`.
- The final diff contains no features, intentional behavior changes, unrelated
  cleanup, or unrelated dependency upgrades.

## Repository touchpoints expected for implementation

- `Dockerfile` — Ubuntu base image, required package compatibility, and
  `SDAAS_VERSION`.
- `README.md` — release build example version only.
- Existing Bats tests — run as regression coverage; add or change tests only
  if a concrete upgrade-induced compatibility change requires it.
- `docker-compose.yaml` — no planned changes; retain RDF test service version
  2.2.1.
