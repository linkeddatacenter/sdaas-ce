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


function capture_stdout {
	"$@" > "$BATS_TEST_TMPDIR/stdout"
}


function assert_stdout_bytes {
	local expected="$1"
	shift
	printf '%s' "$expected" > "$BATS_TEST_TMPDIR/expected"
	run --separate-stderr capture_stdout "$@"
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	cmp "$BATS_TEST_TMPDIR/expected" "$BATS_TEST_TMPDIR/stdout"
}


@test "testdriver stub writes one line per argument and a blank line with no arguments" {
	assert_stdout_bytes $'alpha\nbeta\n' sd_testdriver_stub alpha beta
	assert_stdout_bytes $'\n' sd_testdriver_stub
}


@test "testdriver stub preserves option-like arguments and literal backslashes" {
	assert_stdout_bytes $'-n\nsentinel\n' sd_testdriver_stub -n sentinel
	assert_stdout_bytes $'-e\nfirst\\nsecond\n' sd_testdriver_stub -e 'first\nsecond'
	assert_stdout_bytes $'-E\nfirst\\tsecond\n' sd_testdriver_stub -E 'first\tsecond'
}


@test "testdriver stub distinguishes spaces from empty arguments" {
	assert_stdout_bytes $'alpha beta\n\ngamma\n' sd_testdriver_stub 'alpha beta' '' gamma
	assert_stdout_bytes $'alpha\nbeta \ngamma\n' sd_testdriver_stub alpha 'beta ' gamma
}


@test "testdriver validation succeeds silently by default" {
	assert_stdout_bytes '' sd_testdriver_validate STORE
}


@test "testdriver validation suppresses only stub stdout and preserves status" {
	sd_testdriver_stub() {
		printf 'discarded\n'
		printf 'validation:%s\n' "$@" >&2
		return 37
	}

	run --separate-stderr capture_stdout sd_testdriver_validate STORE
	[[ "$status" -eq 37 ]]
	[[ "$stderr" == 'validation:STORE' ]]
	[[ ! -s "$BATS_TEST_TMPDIR/stdout" ]]
}


@test "testdriver query forwards arguments, output, and overridden status" {
	sd_testdriver_stub() {
		printf 'query:%s\n' "$@"
		return 37
	}

	run --separate-stderr sd_testdriver_query STORE text/csv
	[[ "$status" -eq 37 ]]
	[[ "$output" == $'query:STORE\nquery:text/csv' ]]
	[[ -z "$stderr" ]]
}


@test "testdriver supplies one ASK document to SPARQL boolean output" {
	local result_file="tests/data/ask-true.xml"
	sd_testdriver_stub() { cat "$result_file"; }

	run --separate-stderr sd_sparql_query -o boolean
	[[ "$status" -eq 0 ]]
	[[ "$output" == true ]]
	[[ -z "$stderr" ]]
}


@test "testdriver supplies one CSV response to SPARQL query" {
	sd_testdriver_stub() { printf 'subject,predicate\r\nfirst,second\r\n'; }

	assert_stdout_bytes $'subject,predicate\nfirst,second\n' sd_sparql_query -o csv
}
