#!/usr/bin/env bats

function on_script_startup {
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
	STORE=http://dummy.example.org/sparql
	STORE_TYPE=testdriver
	sd_include sparql
	sd_include testdriver
}

on_script_startup


function test_sid {
	local cmd="$1"
	shift 1

	# Tests setup
	local MYSTORE="$STORE" MYSTORE_TYPE="testdriver"

	run "$cmd" "$@"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "STORE" ]]

	run "$cmd" -s MYSTORE "$@"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "MYSTORE" ]]

	run "$cmd" -D "sid=MYSTORE"  "$@"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "MYSTORE" ]]
	
	# test with bad store
	run "$cmd" -s NOTEXIST  "$@"
	[[ "$status" -eq 1 ]]

	run "$cmd"  -D "sid=NOTEXIST"  "$@"
	[[ "$status" -eq 1 ]]

	# test precendences
	run "$cmd" -D "sid=NOTEXIST" -s STORE "$@"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "STORE" ]]

	run "$cmd" -s NOTEXIST -D "sid=STORE"  "$@"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "STORE" ]]

}


##########  sd_sparql_update

@test "sd_sparql_update interface " {
	test_sid sd_sparql_update
}


########## sd_sparql_query

@test "sd_sparql_query sid management" {
	test_sid sd_sparql_query "STATEMENT"
}

@test "sd_sparql_query extracts the ASK result" {
	function sd_testdriver_stub {
		[[ "$#" -eq 2 ]] || return 0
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
		[[ "$#" -eq 2 ]] || return 0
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

@test "sd_sparql_query extracts the first CSV row and field" {
	function sd_testdriver_stub {
		[[ "$#" -eq 2 ]] || return 0
		printf 's,p\r\nfirst,second\r\nthird,fourth\r\n'
	}

	run sd_sparql_query -o csv-1
	[[ "$status" -eq 0 ]]
	[[ "$output" == "first,second" ]]

	run sd_sparql_query -o csv-f1
	[[ "$status" -eq 0 ]]
	[[ "$output" == "first" ]]
}


########## sd_sparql_graph

@test "sd_sparql_graph sid management" {
	test_sid sd_sparql_graph -a PUT "urn:graph:store"
}


@test "sd_sparql_graph from stream " {
	cat "tests/data/empty-store.nt" |  sd_sparql_graph -a PUT "urn:graph:store"
    [[ "$status" -eq 0 ]] 
}


@test "sd_sparql_graph with extra option" {
	run sd_sparql_graph -x -i ntriples -a PUT -I "@tests/data/empty-store.nt" "urn:graph:store"
    [[ "$status" -ne 0 ]] 
}
