#!/usr/bin/env bats
##
# Copyright (C) 2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

setup() {
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || return
	export STORE="${SDAAS_TEST_STORE:-http://kb:8080/sdaas/sparql}"
	STORE_TYPE=w3c
	SD_DEFAULT_CONTEXT="sid=STORE"
	activity_id="$(sd_uuid 'urn:test:activity:')"
}

teardown() {
	if [[ -n "${activity_id:-}" ]]; then
		sd sparql update <<< "DELETE WHERE { <$activity_id> ?predicate ?value }"
	fi
}

activity_state() {
	sd sparql query -o csv-h <<-SPARQL
		SELECT ?predicate ?value WHERE { <$activity_id> ?predicate ?value }
		ORDER BY ?predicate ?value
	SPARQL
}

@test "activity retries preserve the original start and end timestamps" {
	local type_row='http://www.w3.org/1999/02/22-rdf-syntax-ns#type,http://www.w3.org/ns/prov#Activity'
	local start_row start_state end_state

	sd activity start "$activity_id"
	run activity_state
	[[ "$status" -eq 0 && "${#lines[@]}" -eq 2 ]]
	[[ "${lines[0]}" == "$type_row" ]]
	[[ "${lines[1]}" == http://www.w3.org/ns/prov#startedAtTime,?* ]]
	start_row="${lines[1]}"
	start_state="$output"

	# A regenerated timestamp must differ even at one-second resolution.
	sleep 1
	sd activity start "$activity_id"
	run activity_state
	[[ "$status" -eq 0 && "$output" == "$start_state" ]]

	sd activity end "$activity_id"
	run activity_state
	[[ "$status" -eq 0 && "${#lines[@]}" -eq 3 ]]
	[[ "${lines[0]}" == "$type_row" ]]
	[[ "${lines[1]}" == http://www.w3.org/ns/prov#endedAtTime,?* ]]
	[[ "${lines[2]}" == "$start_row" ]]
	end_state="$output"

	sleep 1
	sd activity end "$activity_id"
	run activity_state
	[[ "$status" -eq 0 && "$output" == "$end_state" ]]
}

@test "activity end on a fresh IRI records an end timestamp" {
	sd activity end "$activity_id"
	run activity_state
	[[ "$status" -eq 0 && "${#lines[@]}" -eq 1 ]]
	[[ "$output" == http://www.w3.org/ns/prov#endedAtTime,?* ]]
}
