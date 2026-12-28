#!/usr/bin/env bash
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

set -euo pipefail
export LC_ALL=C

if (( $# != 1 )); then
	printf 'Usage: %s MAJOR.MINOR.PATCH[-PRERELEASE][+BUILD]\n' "$0" >&2
	exit 2
fi

version=$1
number='(0|[1-9][0-9]*)'
identifier='[0-9A-Za-z-]+'
prerelease="($number|[0-9]*[A-Za-z-][0-9A-Za-z-]*)"
semver="^$number\.$number\.$number(-$prerelease(\.$prerelease)*)?(\+$identifier(\.$identifier)*)?$"

if [[ ! $version =~ $semver ]]; then
	printf 'Invalid SemVer 2.0.0 identifier: %s\n' "$version" >&2
	exit 2
fi

docker_version='^ENV SDAAS_VERSION="[0-9A-Za-z.+-]+"$'
readme_version='^NAME="linkeddatacenter/sdaas-ce" (MAJOR="[0-9]+" MINOR="[0-9]+" PATCH="[0-9]+"|VERSION="[0-9A-Za-z.+-]+")$'
# Match the literal shell expressions in the README.
# shellcheck disable=SC2016
readme_tag='^(docker buildx build .* --push -t )(\$NAME:\$MAJOR\.\$MINOR\.\$PATCH|"\$NAME:\$\{VERSION//\+/_\}")( \.)$'

require_release_line() {
	local file=$1 pattern=$2 matches
	matches=$(grep -Ec -- "$pattern" "$file") || true
	if [[ $matches != 1 || ! -w $file || -L $file ]]; then
		printf 'Expected one writable release declaration matching %s in %s. Review the file from the repository root.\n' "$pattern" "$file" >&2
		exit 1
	fi
}

require_release_line Dockerfile "$docker_version"
require_release_line README.md "$readme_version"
require_release_line README.md "$readme_tag"

previous_version=$(sed -En 's/^ENV SDAAS_VERSION="([^"]+)"$/\1/p' Dockerfile)
sed -Ei "s@$docker_version@ENV SDAAS_VERSION=\"$version\"@" Dockerfile
# Keep the shell expressions literal so they expand when the example runs.
# shellcheck disable=SC2016
sed -Ei \
	-e "s@$readme_version@NAME=\"linkeddatacenter/sdaas-ce\" VERSION=\"$version\"@" \
	-e 's@'"$readme_tag"'@\1"$NAME:${VERSION//+/_}"\3@' README.md

docker_tag=${version//+/_}
printf 'SDaaS-CE version: %s -> %s\n' "$previous_version" "$version"
if (( ${#docker_tag} > 128 )); then
	printf 'The SemVer-derived tag exceeds the Docker tag limit of 128 characters.\n' >&2
fi
