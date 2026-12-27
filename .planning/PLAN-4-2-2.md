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
  publication example accordingly. The expected visible changes are the version
  text, splash, default HTTP User-Agent and the agent's RDF name.
- Update the development guide's base version and any affected command inventory.
  Add focused regression checks for dependencies the suites do not exercise.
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

1. **Establish the baseline and confirm the target**
   - Before changing the Dockerfile, save a separately tagged 24.04 image and
     record the commit, platform, installed packages and suite results. Use the
     same fixtures and store version for the candidate. Keep the baseline image
     for reproducing failures, especially those involving live DBpedia data.
   - Check the [official image list](https://github.com/docker-library/official-images/blob/master/library/ubuntu)
     and confirm the `ubuntu:26.04` manifest includes `linux/amd64` and
     `linux/arm64`. Keep the explicit tag and avoid `latest`.
   - Check that Bash, `curl`, `gettext-base`, CA certificates, Raptor utilities
     (`rapper`), `jq`, `csvtool`, `libxml2-utils` (`xmllint`), and Bats are
     available from the 26.04 repositories for each target platform.
   - Include commands inherited from the base image. Check the actual providers
     in each final image against the inventory in `docs/development/ARCHITECTURE.md`.
     [Ubuntu's 26.04 LTS notes](https://documentation.ubuntu.com/release-notes/26.04/summary-for-lts-users/#rust-coreutils)
     describe a change to Rust core utilities. Exercise `sd_log` with a file
     over 1024 bytes (`readlink -f`, `stat -c %s`, `head -c`) and verify that
     driver output loses carriage returns (`tr -d`).

2. **Update the container definition**
   - Change `FROM ubuntu:24.04` to `FROM ubuntu:26.04` after verification.
   - Preserve the existing minimal package install, runtime variables, file
     copies, permissions, user ID/workspace, entrypoint, and `MODE=test` logic.
   - Adjust package names or install steps only if required by Ubuntu 26.04.
   - Set `SDAAS_VERSION` to `4.2.2`; retain the existing version mechanism.

3. **Align release-facing metadata**
   - Change only the README image build example's patch value from 1 to 2.
   - Update the Ubuntu version in `docs/development/DEVELOPMENT.md`. Refresh
     the command table in `docs/development/ARCHITECTURE.md` from the measured
     providers and versions if present. Label any retained 24.04 data as historical.

4. **Build and run each candidate**
   - Build `MODE=test` and `MODE=prod` for both `linux/amd64` and `linux/arm64`.
     Use separate local tags and load one platform at a time for validation.
     Omit the README's publication flag (`--push`). Record the base digest,
     image ID, platform, execution method (native or emulated) and installed
     package versions for each combination.
   - Run each image without a workspace mount. Verify the default entrypoint,
     `sdaas` user (UID 1001), `/workspace`, required environment and interactive
     startup including the splash. Check `command -v bats` succeeds only in test
     mode. Use the default entrypoint for this separate non-interactive check
     with `image` set to the candidate tag and `platform` to its target.

     ```sh
     docker run --rm --platform "$platform" "$image" -c '
       source "$SDAAS_INSTALL_DIR/core" NO_SPLASH &&
       [[ $(sd view version) == 4.2.2 ]] &&
       agent=$(sd view agent) &&
       grep -Fq "<http://xmlns.com/foaf/0.1/name> \"SDaaS Community Edition 4.2.2\" ." <<< "$agent"
     '
     ```

5. **Run regression checks against the packaged modules**
   - Run the unit suite on both test images. Mount only the tests. The default
     Compose mount can expose the checkout's modules at `$HOME/modules`,
     which `sd_include` prefers over the installed modules.

     ```sh
     docker run --rm --platform "$platform" \
       --mount "type=bind,src=$PWD/tests,dst=/workspace/tests,readonly" \
       "$image" bats tests/unit
     ```

   - Add targeted cases in `tests/unit/sparqlTest.bats` using stubbed query
     results and the real post-processing tools. For the two `ask-*.xml`
     fixtures, verify `-o boolean` prints the expected literal. For `-o test`,
     verify success for true ASK and empty SELECT, and failure for false ASK
     and non-empty SELECT. Compare with 24.04. Also check `csv-1` and `csv-f1`
     with a header and two rows.
   - Start a disposable Compose `kb` with the existing image. Wait for a
     successful SPARQL query with a bounded timeout. Run the functional and
     system suites in order with separate runs. Use the mount above and add
     `--network "$network"` before the image tag, with `network` set to the
     disposable Compose network. Both suites erase data. Record the platform
     used for integration and stop the disposable services afterwards.
   - The system suite asks `kb` to load DBpedia and checks exact counts for
     the remote and local graphs. Compare failures with the baseline before
     attributing them to the CLI. If DBpedia data changed, verify the live
     count independently before updating the test expectation. Check client
     TLS separately with `sd_curl` against a known HTTPS endpoint when available.

6. **Review release scope**
   - Compare the release diff with the starting tree. Leave unrelated local
     edits intact and exclude them from the release.
   - Report the build and test matrix, any compatibility fixes and evidence
     for failures or blocked checks.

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
| External test dependencies | The store may still be starting, DBpedia may be unreachable, or its triple count may change. | Check readiness, compare the first failed step with 24.04, and keep the exact graph-count checks. |
| Version metadata consumers | Changing `SDAAS_VERSION` changes version output and the generated agent signature. | Verify existing version tests and inspect affected signature expectations; make no unrelated signature changes. |

## Validation and acceptance criteria

The following checks determine readiness for release 4.2.2.

- All four Ubuntu 26.04 combinations of mode and architecture build and pass
  the startup, user, version, agent and Bats availability checks in step 4.
- Runtime tools used by the application are installed and their relevant
  command-line behavior is verified.
- Unit tests pass on both platforms. Functional tests pass against the
  pinned Compose store on at least one recorded platform.
- System tests pass or a documented external block is explicitly accepted
  for release. A candidate regression or unexplained failure blocks release.
  Report blocked checks separately from passes.
- The test environment continues to use the unchanged
  `linkeddatacenter/sdaas-rdfstore:2.2.1`.
- Only the planned release metadata changes are visible to users. The diff
  stays within the scope defined above.

## Repository touchpoints expected for implementation

- `Dockerfile` — Ubuntu base image, required package compatibility, and
  `SDAAS_VERSION`.
- `README.md` — release build example version only.
- `docs/development/DEVELOPMENT.md` and, where applicable,
  `docs/development/ARCHITECTURE.md` — Ubuntu version and command inventory.
- `tests/unit/sparqlTest.bats` — focused XML and CSV regression cases using
  the existing driver stub and fixtures. Retain the current assertions.
- `tests/unit/coreTest.bats` — long log file check for base-image utilities.
- `tests/system/gettingStartedCETest.bats` — update the expected live DBpedia
  triple count if the baseline comparison confirms that the dataset changed.
- `docker-compose.yaml` — no planned changes; retain RDF test service version
  2.2.1.

## Validation results

The local builds used the `ubuntu:26.04` image index
`sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd`.
The 24.04 baseline used repository commit `4c5e08f` and the base image index
`sha256:541f4bc68ba6724c7bbf055e3f8e9fd1be134f690a5521a22e7904249ed82f09`.
The store was `linkeddatacenter/sdaas-rdfstore:2.2.1` for all integration runs.

| Image mode | Platform | Local image ID prefix | Startup checks | Unit | Functional | System |
| --- | --- | --- | --- | --- | --- | --- |
| 24.04 baseline | amd64 | `6094e0147534` | — | 46/46 | 13/13 | 5/5 |
| 26.04 test | amd64 | `91edaa331255` | Pass | 46/46 | 13/13 | 5/5 |
| 26.04 test | arm64, emulated | `f7d89f7ae1a2` | Pass | 46/46 | 13/13 | 5/5 |
| 26.04 production | amd64 | `737c71e0de56` | Pass | — | — | — |
| 26.04 production | arm64, emulated | `6e4e1b495377` | Pass | — | — | — |

All four 26.04 images passed startup, user, workspace, version, agent, and
Bats availability checks. The amd64 candidate also passed an HTTPS request
through `sd_curl`. See the observed tool package versions in the
[architecture guide](../docs/development/ARCHITECTURE.md).

The original system assertions failed on both Ubuntu versions. The live
DBpedia Turtle file and the store each yielded 1,230 Lecco triples, up from
1,205. The ontology remained at 145 triples. The system suite passed on the
baseline and both candidates after updating its DBpedia expectation.
