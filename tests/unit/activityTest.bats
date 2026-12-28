#!/usr/bin/env bats
##
# Copyright (C) 2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

bats_require_minimum_version 1.5.0

setup() {
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || return
	STORE="http://dummy.example.org/sparql"
	STORE_TYPE=testdriver
	SD_DEFAULT_CONTEXT="sid=STORE"
	SD_ABORT_ON_FAIL=false
	SD_LOG_PRIORITY=5
	sd_include testdriver || return
	activity_updates="$BATS_TEST_TMPDIR/updates"
	activity_payload="$BATS_TEST_TMPDIR/payload"
	activity_driver_status=0
	: > "$activity_updates"
	: > "$activity_payload"

	sd_testdriver_update() {
		printf '%s\n' "$1" >> "$activity_updates"
		cat >> "$activity_payload" || return
		return "$activity_driver_status"
	}
}

activity_with_nounset() (
	set +e
	set -u
	sd_include activity || exit 99
	local result
	"$@"
	result=$?
	printf '%s\n' continued
	return "$result"
)

@test "activity start and end submit one update for each supported IRI scheme" {
	local -a iris=(
		'urn:test:activity'
		'http://example.org/activity'
		'https://example.org/activity%20one'
		'ftp://example.org/activity'
		'file:///tmp/activity'
	)
	local command iri predicate statement expected
	for command in start end; do
		case "$command" in
			start) predicate=startedAtTime; statement="a prov:Activity; prov:$predicate" ;;
			end) predicate=endedAtTime; statement="prov:$predicate" ;;
		esac
		for iri in "${iris[@]}"; do
			expected="$(cat <<-SPARQL
				PREFIX prov: <http://www.w3.org/ns/prov#>
				INSERT { <$iri> $statement ?now } WHERE {
				BIND (now() AS ?now)
				FILTER NOT EXISTS { <$iri> prov:$predicate [] }
				}
			SPARQL
			)"
			: > "$activity_updates"
			: > "$activity_payload"
			run --separate-stderr sd activity "$command" "$iri"
			[[ "$status" -eq 0 ]]
			[[ -z "$output" && -z "$stderr" ]]
			[[ "$(cat "$activity_updates")" == STORE ]]
			[[ "$(cat "$activity_payload")" == "$expected" ]]
		done
	done
}

@test "activity start and end require exactly one operand" {
	local command
	for command in start end; do
		run --separate-stderr sd activity "$command"
		[[ "$status" -eq 1 ]]
		[[ -z "$output" && "$stderr" == *"Usage: sd activity $command ACTIVITY_IRI"* ]]

		run --separate-stderr sd activity "$command" urn:test:activity extra
		[[ "$status" -eq 1 ]]
		[[ -z "$output" && "$stderr" == *"Usage: sd activity $command ACTIVITY_IRI"* ]]
	done
	[[ ! -s "$activity_updates" && ! -s "$activity_payload" ]]
}

@test "activity start and end reject invalid SPARQL IRI references before submitting an update" {
	local -a invalid_iris=(
		'' 'urn:' 'mailto:user@example.org' 'urn:test:has space' $'urn:test:has\tTab' $'urn:test:control\x01'
		'urn:test:bad\path' 'urn:test:bad<' 'urn:test:bad>' 'urn:test:bad"' 'urn:test:bad{'
		'urn:test:bad}' 'urn:test:bad|' 'urn:test:bad^' 'urn:test:bad`'
	)
	local command iri
	for command in start end; do
		for iri in "${invalid_iris[@]}"; do
			run --separate-stderr sd activity "$command" "$iri"
			[[ "$status" -eq 1 ]]
			[[ -z "$output" && "$stderr" == *'parameter activity_id does not match'* ]]
		done
	done
	[[ ! -s "$activity_updates" && ! -s "$activity_payload" ]]
}

@test "activity arity errors allow a caller with nounset to continue" {
	local command
	for command in start end; do
		run --separate-stderr activity_with_nounset "sd_activity_$command"
		[[ "$status" -eq 1 && "$output" == continued ]]
		[[ "$stderr" == *"Usage: sd activity $command ACTIVITY_IRI"* ]]

		run --separate-stderr activity_with_nounset "sd_activity_$command" urn:test:activity extra
		[[ "$status" -eq 1 && "$output" == continued ]]
		[[ "$stderr" == *"Usage: sd activity $command ACTIVITY_IRI"* ]]
	done
	[[ ! -s "$activity_updates" && ! -s "$activity_payload" ]]
}

@test "activity returns the selected store driver's update status" {
	local ALT="http://alt.example.org/sparql" ALT_TYPE=testdriver
	local SD_DEFAULT_CONTEXT="sid=ALT"
	local activity_driver_status=37
	local command
	for command in start end; do
		: > "$activity_updates"
		run --separate-stderr sd activity "$command" urn:test:activity
		[[ "$status" -eq 37 ]]
		[[ -z "$output" && -z "$stderr" ]]
		[[ "$(cat "$activity_updates")" == ALT ]]
	done
}
