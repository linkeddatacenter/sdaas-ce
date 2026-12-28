![logo](http://linkeddata.center/resources/v4/logo/Logo-colori-trasp_oriz-640x220.png)

# Welcome to LinkedData.Center SDaaS Platform Community Edition (SDaaS-CE)

A platform to build knowledge graphs.

This is the open source distribution of the [LinkeData.Center SDaaS™ product](https://en.linkeddata.center/p/sdaas).


## 🚀 Quickstart

```
docker compose up -d --build
docker compose exec cli sdaas bats tests/{unit,functional,system}
docker compose down
```


## Installation & usage
See the [documentation](https://linkeddata.center/sdaas) for more info.

The standard SDaaS CE image includes Python (`python`, `python3`, `pip`,
`pip3`) and [uv](https://docs.astral.sh/uv/) on the default `PATH` for running
scripts, managing dependencies, and creating isolated Python environments. See
the [development guide](docs/development/DEVELOPMENT.md#python-and-uv) for
usage examples.


## Start test environment

**setup a vpn and run a graph store:**

To run functional and system tests you will need the local instance of blazegraph running in the same network of SDaaS.
By default, test scripts expect blazegraph endpoint at http://kb:8080/sdaas. 

```
docker network create myvpn
docker run --network myvpn --name kb -d linkeddatacenter/sdaas-rdfstore
```

You can also use alternative graph stores, such as QLever. See
[Alternate SPARQL endpoints](docs/development/DEVELOPMENT.md#alternate-sparql-endpoints)
for setup instructions and compatibility notes.

**build and run local image:**

```
docker build -t linkeddatacenter/sdaas-ce .
docker run --rm -ti --network=myvpn -v "${PWD}":/workspace linkeddatacenter/sdaas-ce
```

**Unit tests:**

In order to run unit tests bats is used (see https://github.com/bats-core/bats-core ):

```
bats tests/unit/
```

**Functional tests:**


For functional tests, execute: 

```
bats tests/functional
```

**System tests:**

For system tests, verify that the host can access the Internet then execute:

```
bats tests/system
```

To free the docker resources:

```
exit
docker rm -f kb
docker network rm myvpn
```



## Publish to Docker Hub

The [Docker publish workflow](.github/workflows/docker-publish.yml) builds and publishes the production image when a SemVer version tag matching `SDAAS_VERSION` in the [Dockerfile](Dockerfile) is pushed. It creates one multi-architecture manifest for `linux/amd64` (Intel/AMD Linux and Intel Macs) and `linux/arm64` (Apple Silicon and ARM64 Linux).

The exact version is published as the image tag, with `+` in SemVer build metadata replaced by `_`. Stable releases also update `latest`; prereleases do not.

Configure these repository secrets under **Settings > Secrets and variables > Actions** before publishing:

- `DOCKERHUB_USERNAME`: the Docker Hub account username
- `DOCKERHUB_TOKEN`: a Docker Hub access token allowed to push to `linkeddatacenter/sdaas-ce`

To publish a release, update the version, commit the change, and push a matching tag:

```
git tag <version>
git push origin <version>
```

To build and push manually:
```
# docker login
# docker buildx create --name multi-arch-builder --use   # create once

NAME="linkeddatacenter/sdaas-ce" VERSION="4.3.0"
docker buildx build --builder multi-arch-builder --platform linux/amd64,linux/arm64 --build-arg MODE=prod --push -t "$NAME:${VERSION//+/_}" .
```

On Linux hosts, the manual cross-platform build requires ARM64 emulation (for example QEMU/binfmt); Docker Desktop provides it on macOS and Windows.

To compile images with Docker Cloud, use `--builder cloud-linkeddatacenter-sdaas` (create the driver with `docker buildx create --driver cloud linkeddatacenter/sdaas`).

# Realase stream names
We plan to named most important releases (not all) using pre-socratic philosofer list:
- [x] Talete
- [x] Anassimandro
- [x] Pitagora
- [x] Eraclito (current release stream)
- [ ] Parmenide
- [ ] Anassagora
- [ ] Empedocle
- [ ] Zenone
- [ ] Democrito




## Credits and license

The sdaas community edition platform is derived from [LinkedData.Center SDaas Product](https://en.linkeddata.center/p/sdaas) and licensed with MIT by LinkedData.Center.

Copyright (C) 2018-2024 LinkedData.Center SRL - All Rights Reserved
Permission to copy and modify is granted under the [MIT license](LICENSE)

