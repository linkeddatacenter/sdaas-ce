#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

setup() {
	local repo
	repo=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
	helper="$repo/.agents/skills/bump-version/scripts/bump_version.sh"
	cp "$repo/Dockerfile" "$repo/README.md" "$BATS_TEST_TMPDIR/"
	cd "$BATS_TEST_TMPDIR" || return
}

@test "bump version updates the app version and release example and can be repeated" {
	run bash "$helper" 5.0.0
	[ "$status" -eq 0 ]
	grep -Fx 'ENV SDAAS_VERSION="5.0.0"' Dockerfile
	grep -Fx 'NAME="linkeddatacenter/sdaas-ce" VERSION="5.0.0"' README.md

	run bash "$helper" 5.0.1-rc.1+build.007
	[ "$status" -eq 0 ]
	grep -Fx 'ENV SDAAS_VERSION="5.0.1-rc.1+build.007"' Dockerfile
	grep -Fx 'NAME="linkeddatacenter/sdaas-ce" VERSION="5.0.1-rc.1+build.007"' README.md
	grep -F -- '-t "$NAME:${VERSION//+/_}" .' README.md

	cp Dockerfile Dockerfile.bumped
	cp README.md README.bumped
	run bash "$helper" 5.0.1-rc.1+build.007
	[ "$status" -eq 0 ]
	cmp Dockerfile Dockerfile.bumped
	cmp README.md README.bumped
}

@test "bump version rejects invalid input without editing files" {
	cp Dockerfile Dockerfile.before
	cp README.md README.before

	run bash "$helper"
	[ "$status" -eq 2 ]
	run bash "$helper" 5.0.0 6.0.0
	[ "$status" -eq 2 ]

	for invalid in '' v5.0.0 5.0 05.0.0 5.0.0-01 5.0.0- 5.0.0+ 5.0.0-rc..1 5.0.0+build_id $'5.0.0\n'; do
		run bash "$helper" "$invalid"
		[ "$status" -eq 2 ]
	done

	cmp Dockerfile Dockerfile.before
	cmp README.md README.before
}

@test "bump version checks the release example before editing the Dockerfile" {
	cp Dockerfile Dockerfile.before
	: > README.md

	run bash "$helper" 5.0.0
	[ "$status" -eq 1 ]
	cmp Dockerfile Dockerfile.before
	[ ! -s README.md ]
}
