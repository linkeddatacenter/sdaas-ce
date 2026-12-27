# Change Log
All notable changes to this project will be documented in this file.
This project adheres to [Semantic Versioning](http://semver.org/).

## [unreleased]

## [4.2.1]

### Fixed

- issue #28: added the missing return value to `sd_include`
- issue #29: removed an unused variable from the Dockerfile

### Changed

- updated to the latest available Ubuntu 24.04 image

## [4.2.0]

### Added

- added Ubuntu 24.04 as the base image

### Fixed

- issue #27: fixed ARM64 cross-compilation issues

## [4.1.2]

### Fixed

- issue #26: preserved newlines in `sd_sparql_query` and `sd_sparql_update`
- published Docker images for ARMv8 and AMD64

## [4.1.1]

### Fixed

- issue #25: ensured piped commands return errors

## [4.1.0]

### Added

- `sd_error` and ARM architecture support

## [4.0.0]

Complete refactoring. See the [v4.0.0 project documentation](https://gitlab.com/linkeddatacenter/sdaas/doc).

## [3.3.1]

### Fixed

- bug #19: fixed an issue that prevented FAILCHECK mode from working
- corrected changelog references

## [3.3.0]

### Fixed

- bug #16: corrected the spelling of `dateTime`
- bug #15: replaced the obsolete namespace for XSD

### Changed

- aligned with the new rdfStore (issue #17)
- changed the default `SD_CACHE` to `/tmp/sdaas` (issue #13)
- changed the prov plan message from "calling axiom..." to "inferencing axiom..." (issue #7)
- increased the warm-up time (issue #9)

### Added

- added support for `select` in tests (issue #14)
- issue #8: added a parameter to `SD_DATA_TEST`: `FASTFAIL` returns 1 on the first test failure, while `FAILCHECK` returns 1 if any test fails
- added support for git, Helm, yq, jq, unzip, and csvtool (issue #10)
- enhanced SHACL support (issue #11)

## [3.2.2]

### Fixed

- fixed `_SD_CURL_CMD` returning 1 for 2xx responses
- fixed `SD_CREATE_REASONER` and `SD_DESTROY_REASONER`

## [3.2.1]

### Fixed

- replaced `SD_QUEUE` with `SD_CACHE` in the Dockerfile
- fixed tests in `README.md`

## [3.2.0]

### Added

- added parameters to `SD_CREATE_DATA_DISTRIBUTION`

### Removed

- removed the `_SD_DIST_DIR` and `_SD_QUESTIONS_DIR` variables from `SD_CREATE_DATA_DISTRIBUTION`
- removed the README from `dist` and an extra copied file

### Fixed

- renamed `__module_answering` to `__module_teaching`

## [3.1.0]

### Added

- added the `SD_UPLOAD_DIR`, `_SD_LOCAL_REASONER_STARTED`, and `SDAAS_SIZE` variables
- added the `SD_START_LOCAL_REASONING_ENGINE`, `SD_WARMUP_REASONING_ENGINE`, and `SD_STOP_LOCAL_REASONING_ENGINE` functions to `bg_reasoning`
- added an entrypoint script

### Changed

- aligned with sdaas_rdfstore 2.1.1
- added a native local knowledge base implementation
- changed the `bg_reasoning` implementation
- swapped a parameter in `SD_REASONER_LOAD`

### Removed

- service_registry
- SDAAS binary from PATH

### Fixed

- fixed `SD_NOWARMUP` when set through the environment
- corrected typos in help text and documentation

## [3.0.0]

Bridge release.

### Changed

- changed the version to 3 and the name to "Anassimene"
- updated copyright headers in some files
- aligned with sdaas_rdfstore 2.0.0
- changed the operating system from Alpine to Debian
- set the default user to `jetty`

### Removed

- removed the `alpinelinux_provisioning.sh` script

## [2.5.0]

### Added

- added the `--no-warmup` option and support for the `SD_NOWARMUP` environment variable

### Fixed

- added the missing `SD_START_RULESET_ACTIVITY` to rulesets during updates
- fixed an error in the changelog history

## [2.4.0]

### Added

- added the ruleset plugin
- added the testing plugin

### Fixed

- added the missing "S" to `_SD_QUESTIONS_DIR` in `teaching.include`


### Changed

- optimized the position of `ENV` instructions in the Dockerfile

## [2.3.2]

### Fixed

- fixed debug messages
- fixed an error when moving files from an empty directory in `_SD_TRANSFORM` (`SD_LEARNING`)
- removed an unnecessary `awk` dependency from teaching

### Changed

- optimized `_SD_CURL_CMD` by removing `eval`

### Added

- added a SPARQL extension for SPARQL queries in `SD_CREATE_DATA_DISTRIBUTION`

## [2.3.1]

### Changed

- optimized `SD_LEARN` when no transformations are required
- optimized `SD_LEARN` when files need to be loaded
- optimized `SD_INCLUDE`
- updated `SD_EVAL_CONSTRUCTOR` to create metadata
- changed `SD_REASONING_BY` to do nothing
- moved `_SD_CURL_DOWNLOADER` to `_SD_CURL_CMD`

### Added

- added the `curl_utils` module
- updated `SD_EVAL_CONSTRUCTOR` to accept a URL as a constructor
- added a final consistency check


### Removed

- removed `_SD_CURL_POST`

## [2.3.0]

### Added

- activity module
- full compatibility with KEES language profile
- SD_URISPACE,  SD_ACTIVITY_URI and _SD_ACTIVITY_STATUS variables support
- functional test improvements
- --urispace option

### Fixed

- ensured the REASONER engine warms up at startup

### Changed

- added a new default downloader
- included `SD_HELP` in `SD_STATUS`

## [2.2.1]

### Added

- added shortcut support to `SD_REASONER_QUERY`
- added an RDF file accrual method to the reasoner
- added tracing output for `SD_REASONER_QUERY` and `SD_REASONER_UPDATE`
- improved debug information

### Removed

- removed the unused fourth parameter from `SD_REASONER_QUERY`
- removed the unused third parameter from `SD_REASONER_UPDATE`
- removed the RDF file accrual method from the reasoner

### Fixed

- made `SD_REASONER_UPDATE` exit on fatal errors

### Changed

- aligned with sdaas-rdfstore 1.1.0
- rdf file accrual method in reasoner

## [2.2.0]

aligned with SDaaS [2.1.0]

### Removed

- removed boilerplate (use `tests/system/platform`)

### Added

- added test environments
- added copyright notices to all scripts

### Changed

- refactored
- license conditions
- updated the Dockerfile structure to match `linkeddatacenter/sdaas-rdfstore:1.0.0`
- added an accrual method to the reasoner

## 2.1.0

First release, aligned with SDaaS [2.0.3] (Talete).


[Unreleased]:  https://github.com/linkeddatacenter/sdaas-ce/compare/4.2.1...HEAD
[4.2.1]:  https://github.com/linkeddatacenter/sdaas-ce/compare/4.2.0...4.2.1
[4.2.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/4.1.2...4.2.0
[4.1.2]:  https://github.com/linkeddatacenter/sdaas-ce/compare/4.1.1...4.1.2
[4.1.1]:  https://github.com/linkeddatacenter/sdaas-ce/compare/4.1.0...4.1.1
[4.1.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/4.0.0...4.1.0
[4.0.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/3.3.1...4.0.0
[3.3.1]:  https://github.com/linkeddatacenter/sdaas-ce/compare/3.3.0...3.3.1
[3.3.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/3.2.2...3.3.0
[3.2.2]:  https://github.com/linkeddatacenter/sdaas-ce/compare/3.2.1...3.2.2
[3.2.1]:  https://github.com/linkeddatacenter/sdaas-ce/compare/3.2.0...3.2.1
[3.2.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/3.1.0...3.2.0
[3.1.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/3.0.0...3.1.0
[3.0.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/2.5.0...3.0.0
[2.5.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/2.4.0...2.5.0
[2.4.0]:  https://github.com/linkeddatacenter/sdaas-ce/compare/2.3.2...2.4.0
[2.3.2]: https://github.com/linkeddatacenter/sdaas-ce/compare/2.3.1...2.3.2
[2.3.1]: https://github.com/linkeddatacenter/sdaas-ce/compare/2.3.0...2.3.1
[2.3.0]: https://github.com/linkeddatacenter/sdaas-ce/compare/2.2.1...2.3.0
[2.2.1]: https://github.com/linkeddatacenter/sdaas-ce/compare/2.2.0...2.2.1
[2.2.0]: https://github.com/linkeddatacenter/sdaas-ce/compare/2.1.0...2.2.0
