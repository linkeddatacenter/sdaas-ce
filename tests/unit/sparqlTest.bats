#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

bats_require_minimum_version 1.5.0

function on_script_startup {
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
	STORE=http://dummy.example.org/sparql
	STORE_TYPE=testdriver
	sd_include sparql
	sd_include testdriver
}

on_script_startup


function test_sid {
	local cmd="$1" expected_suffix="$2"
	shift 2

	# Tests setup
	local MYSTORE="$STORE" MYSTORE_TYPE="testdriver"

	run "$cmd" "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "STORE$expected_suffix" ]]

	run "$cmd" -s MYSTORE "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "MYSTORE$expected_suffix" ]]

	run "$cmd" -D "sid=MYSTORE"  "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "MYSTORE$expected_suffix" ]]
	
	# test with bad store
	run "$cmd" -s NOTEXIST  "$@"
	[[ "$status" -eq 1 ]]

	run "$cmd"  -D "sid=NOTEXIST"  "$@"
	[[ "$status" -eq 1 ]]

	# test precendences
	run "$cmd" -D "sid=NOTEXIST" -s STORE "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "STORE$expected_suffix" ]]

	run "$cmd" -s NOTEXIST -D "sid=STORE"  "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "STORE$expected_suffix" ]]

}


##########  sd_sparql_update

@test "sd_sparql_update interface " {
	test_sid sd_sparql_update ''
}


########## sd_sparql_query

@test "sd_sparql_query sid management" {
	test_sid sd_sparql_query $'\ntext/csv' -o csv
}

@test "sd_sparql_query extracts the ASK result" {
	function sd_testdriver_stub {
		cat "$result_file"
	}

	local result_file="tests/data/ask-true.xml"
	run sd_sparql_query -o boolean
	[[ "$status" -eq 0 ]]
	[[ "$output" == "true" ]]

	result_file="tests/data/ask-false.xml"
	run sd_sparql_query -o boolean
	[[ "$status" -eq 0 ]]
	[[ "$output" == "false" ]]
}

@test "sd_sparql_query tests ASK and SELECT results" {
	function sd_testdriver_stub {
		cat "$result_file"
	}

	local result_file="tests/data/ask-true.xml"
	run sd_sparql_query -o test
	[[ "$status" -eq 0 ]]

	result_file="tests/data/ask-false.xml"
	run sd_sparql_query -o test
	[[ "$status" -eq 1 ]]

	result_file="tests/data/empty-select.xml"
	run sd_sparql_query -o test
	[[ "$status" -eq 0 ]]

	result_file="tests/data/not-empty-select.xml"
	run sd_sparql_query -o test
	[[ "$status" -eq 1 ]]
}

@test "sd_sparql_query supports all four CSV output formats" {
	function sd_testdriver_query {
		[[ "$#" -eq 2 && "$1" == STORE && "$2" == text/csv ]] || return 99
		printf 's,p\r\nfirst,second\r\nthird,fourth\r\n'
	}

	run sd_sparql_query -o csv
	[[ "$status" -eq 0 ]]
	[[ "$output" == $'s,p\nfirst,second\nthird,fourth' ]]

	run sd_sparql_query -o csv-h
	[[ "$status" -eq 0 ]]
	[[ "$output" == $'first,second\nthird,fourth' ]]

	run sd_sparql_query -o csv-1
	[[ "$status" -eq 0 ]]
	[[ "$output" == "first,second" ]]

	run sd_sparql_query -o csv-f1
	[[ "$status" -eq 0 ]]
	[[ "$output" == "first" ]]
}


function emit_large_csv {
	awk 'BEGIN {
		print "subject,object"
		for (row = 0; row < 200000; row++)
			printf "urn:s:%06d,urn:o\n", row
	}'
}


function query_to_file {
	sd_sparql_query -o "$1" > "$BATS_TEST_TMPDIR/result"
}


@test "first-row CSV formats drain large results and preserve exact output" {
	sd_driver_query() { emit_large_csv; }

	run --separate-stderr query_to_file csv-1
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	printf 'urn:s:000000,urn:o\n' > "$BATS_TEST_TMPDIR/expected"
	cmp "$BATS_TEST_TMPDIR/expected" "$BATS_TEST_TMPDIR/result"

	run --separate-stderr query_to_file csv-f1
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	printf 'urn:s:000000\n' > "$BATS_TEST_TMPDIR/expected"
	cmp "$BATS_TEST_TMPDIR/expected" "$BATS_TEST_TMPDIR/result"
}


@test "first-row CSV formats propagate producer failures after draining" {
	sd_driver_query() {
		emit_large_csv || return $?
		return 23
	}

	local format
	for format in csv-1 csv-f1; do
		run --separate-stderr sd_sparql_query -o "$format"
		[[ "$status" -eq 23 ]]
	done
}


@test "first-row CSV formats propagate head failures after draining" {
	sd_driver_query() { emit_large_csv; }
	csvtool() {
		if [[ "$1" == head ]]; then
			return 42
		fi
		command csvtool "$@"
	}

	local format
	for format in csv-1 csv-f1; do
		run --separate-stderr sd_sparql_query -o "$format"
		[[ "$status" -eq 42 ]]
	done
}


########## sd_sparql_graph

@test "sd_sparql_graph sid management" {
	test_sid sd_sparql_graph $'\nurn:graph:store\nPUT' -a PUT "urn:graph:store"
}


@test "sd_sparql_graph from stream " {
	cat "tests/data/empty-store.nt" |  sd_sparql_graph -a PUT "urn:graph:store"
    [[ "$status" -eq 0 ]] 
}


@test "sd_sparql_graph with extra option" {
	run sd_sparql_graph -x -i ntriples -a PUT -I "@tests/data/empty-store.nt" "urn:graph:store"
    [[ "$status" -ne 0 ]] 
}


@test "sd_sparql commands accept unusual store identifiers" {
	local var="http://example.org/var"
	local var_TYPE="testdriver"
	local regexp="http://example.org/regexp"
	local regexp_TYPE="testdriver"
	local module="http://example.org/module"
	local module_TYPE="testdriver"
	local MYSTORE="http://example.org/MYSTORE"
	local MYSTORE_TYPE="testdriver"

	for name in var regexp module MYSTORE; do
		run sd_sparql_update -s "$name"
		[[ "$status" -eq 0 ]]
		[[ "$output" == "$name" ]]
		run sd_sparql_query -s "$name" -o csv
		[[ "$status" -eq 0 ]]
		[[ "$output" == "$name"$'\ntext/csv' ]]
		run sd_sparql_graph -s "$name" -a PUT "urn:graph:store"
		[[ "$status" -eq 0 ]]
		[[ "$output" == "$name"$'\nurn:graph:store\nPUT' ]]
	done
}


@test "sd_sparql_graph does not load when uuid generation fails" {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include sparql || exit 99
		sd_uuid() { return 1; }
		sd_driver_load() { echo LOAD; return 0; }
		sd_sparql_graph -a PUT
		echo "status=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"status=1"* ]]
	[[ "$output" != *LOAD* ]]
	[[ "$stderr" == *ERROR* ]]
}


@test "sd_sparql_graph does not load when uuid generation is empty" {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include sparql || exit 99
		sd_uuid() { :; }
		sd_driver_load() { echo LOAD; return 0; }
		sd_sparql_graph -a PUT
		echo "status=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"status=1"* ]]
	[[ "$output" != *LOAD* ]]
	[[ "$stderr" == *ERROR* ]]
}


@test "sd_sparql_graph skips uuid generation for an explicit graph" {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include sparql || exit 99
		sd_uuid() { echo CALLED; return 1; }
		sd_driver_load() { printf "load:%s\n" "$3"; return 0; }
		sd_sparql_graph -a PUT "urn:explicit:graph"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == "load:urn:explicit:graph" ]]
	[[ "$output" != *CALLED* ]]
	[[ -z "$stderr" ]]
}


function run_sparql_probe {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include sparql || exit 99
		SD_DEFAULT_CONTEXT="$1"
		command_name="$2"
		shift 2
		MARKER="$BATS_TEST_TMPDIR/context.marker"
		SPARQL_REVIEW_SECRET=do-not-disclose
		record_call() { printf "%s\n" "$*" >> "$BATS_TEST_TMPDIR/driver.calls"; }
		sd_driver_validate() { record_call validate "$@"; }
		sd_driver_update() { record_call update "$@"; }
		sd_driver_query() { record_call query "$@"; }
		sd_driver_load() { record_call load "$@"; }
		sd sparql "$command_name" "$@"
	' _ "$@"
}


function assert_sparql_rejected {
	[[ ! -e "$BATS_TEST_TMPDIR/context.marker" ]]
	[[ ! -e "$BATS_TEST_TMPDIR/driver.calls" ]]
	[[ -z "$output" ]]
	[[ "$stderr" != *do-not-disclose* && "$stderr" == *'[ERROR]'* ]]
	[[ "$status" -eq 1 ]]
}


function assert_sparql_call {
	[[ "$status" -eq 0 ]]
	[[ -z "$output" && -z "$stderr" ]]
	[[ ! -e "$BATS_TEST_TMPDIR/context.marker" ]]
	[[ "$(cat "$BATS_TEST_TMPDIR/driver.calls")" == "$1" ]]
	rm "$BATS_TEST_TMPDIR/driver.calls"
}


function check_rejected_context {
	local declaration="$1" operation
	local -a operands
	for operation in update query graph; do
		operands=()
		if [[ "$operation" == graph ]]; then
			operands=(urn:graph:test)
		fi
		run_sparql_probe "$declaration" "$operation" "${operands[@]}"
		assert_sparql_rejected
		run_sparql_probe sid=STORE "$operation" -D "$declaration" "${operands[@]}"
		assert_sparql_rejected
	done
}


@test "SPARQL context rejects command separators in both sources" {
	check_rejected_context 'sid=STORE; printf separator > "$MARKER"'
}


@test "SPARQL context rejects command substitution in both sources" {
	check_rejected_context 'sid=STORE$(printf substitution > "$MARKER")'
}


@test "SPARQL context rejects malformed declarations in both sources" {
	check_rejected_context '1sid=MYSTORE'
}


@test "SPARQL context rejects empty declarations in both sources" {
	check_rejected_context ''
}


@test "SPARQL context requires a nonempty value and one supported key" {
	local declaration
	for declaration in sid= 'unknown=STORE' 'sid=STORE sid=MYSTORE' 'sid=STORE=EXTRA'; do
		check_rejected_context "$declaration"
	done
	run_sparql_probe sid=STORE update -D output_format=csv
	assert_sparql_rejected
	run_sparql_probe accrual_method=PUT query
	assert_sparql_rejected
	run_sparql_probe output_format=csv graph urn:graph:test
	assert_sparql_rejected
}


@test "valid SPARQL contexts select one operation and preserve option order" {
	run_sparql_probe sid=STORE update
	assert_sparql_call 'update STORE'
	run_sparql_probe sid=MYSTORE update -D sid=STORE
	assert_sparql_call 'update STORE'
	run_sparql_probe sid=STORE query -o csv
	assert_sparql_call 'query STORE text/csv'
	run_sparql_probe sid=MYSTORE query -o csv -D sid=STORE
	assert_sparql_call 'query STORE text/csv'
	run_sparql_probe sid=STORE graph urn:graph:test
	assert_sparql_call 'load STORE POST urn:graph:test'
	run_sparql_probe sid=MYSTORE graph -D sid=STORE urn:graph:test
	assert_sparql_call 'load STORE POST urn:graph:test'

	run_sparql_probe sid=urn:store.example/test update
	assert_sparql_call 'update urn:store.example/test'
	run_sparql_probe accrual_method=PUT graph -- urn:graph:test
	assert_sparql_call 'load STORE PUT urn:graph:test'
	run_sparql_probe accrual_method=PUT graph -D accrual_method=POST -a PUT urn:graph:test
	assert_sparql_call 'load STORE PUT urn:graph:test'
	run_sparql_probe sid=STORE graph -a PUT -D accrual_method=POST urn:graph:test
	assert_sparql_call 'load STORE POST urn:graph:test'
	run_sparql_probe sid=STORE graph -D accrual_method=DELETE urn:graph:test
	assert_sparql_rejected
}


@test "SPARQL rejects invalid options and excess operands before dispatch" {
	local operation
	for operation in update query graph; do
		run_sparql_probe sid=STORE "$operation" -Z
		assert_sparql_rejected
		[[ "$stderr" == *'Invalid option'* ]]
	done

	run_sparql_probe sid=STORE update unexpected
	assert_sparql_rejected
	[[ "$stderr" == *'Usage:'* ]]
	run_sparql_probe sid=STORE query -o csv unexpected
	assert_sparql_rejected
	[[ "$stderr" == *'Usage:'* ]]
	run_sparql_probe sid=STORE graph -a PUT urn:graph:first urn:graph:second
	assert_sparql_rejected
	[[ "$stderr" == *'Usage:'* ]]
}


@test "query context accepts both output format keys in assignment order" {
	local key
	for key in out_format output_format; do
		run_sparql_probe "$key=csv" query
		assert_sparql_call 'query STORE text/csv'
		run_sparql_probe sid=STORE query -D "$key=csv"
		assert_sparql_call 'query STORE text/csv'
		run_sparql_probe "$key=csv" query -o json
		assert_sparql_call 'query STORE application/sparql-results+json'
		run_sparql_probe sid=STORE query -D "$key=csv" -o json
		assert_sparql_call 'query STORE application/sparql-results+json'
		run_sparql_probe sid=STORE query -o json -D "$key=csv"
		assert_sparql_call 'query STORE text/csv'

		run_sparql_probe sid=STORE query -D "$key=csv-invalid"
		assert_sparql_rejected
		[[ "$stderr" == *'not supported'* ]]
		run_sparql_probe "$key=csv; "'printf unexpected > "$MARKER"' query
		assert_sparql_rejected
		run_sparql_probe sid=STORE query -D "$key=csv"'$(printf unexpected > "$MARKER")'
		assert_sparql_rejected
	done
	run_sparql_probe out_format=json query -D output_format=csv
	assert_sparql_call 'query STORE text/csv'
	run_sparql_probe sid=STORE query -D output_format=json -D out_format=csv
	assert_sparql_call 'query STORE text/csv'
	run_sparql_probe sid=STORE query -D out_format=csv -D output_format=json
	assert_sparql_call 'query STORE application/sparql-results+json'
	run_sparql_probe sid=STORE query -D 'out_format=csv output_format=json'
	assert_sparql_rejected
}


@test "SPARQL query rejects unsupported CSV spellings before dispatch" {
	local format
	for format in csv-unsupported csv-hx csv-2; do
		run_sparql_probe sid=STORE query -o "$format"
		assert_sparql_rejected
		[[ "$stderr" == *"format $format not supported"* ]]
	done
}


@test "SPARQL update and query pass stdin through to the driver" {
	sd_driver_update() { cat; }
	sd_driver_query() { cat; }

	run sd_sparql_update -- <<< 'INSERT DATA {}'
	[[ "$status" -eq 0 ]]
	[[ "$output" == 'INSERT DATA {}' ]]
	run sd_sparql_query -o csv -- <<< 'SELECT * WHERE {}'
	[[ "$status" -eq 0 ]]
	[[ "$output" == 'SELECT * WHERE {}' ]]
}
