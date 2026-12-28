#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

bats_require_minimum_version 1.5.0

function on_script_startup {
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
	sd_include driver
}

on_script_startup


function start_http_fixture {
	local tmp="$BATS_TEST_TMPDIR"
	local seq="$tmp/responses.seq"
	: > "$seq"
	rm -rf "$tmp/bodies"
	mkdir -p "$tmp/bodies"
	local status="$1"
	local body="$2"
	printf '%s' "$body" > "$tmp/body.1"
	printf '%s %s\n' "$status" "$tmp/body.1" >> "$seq"
	: > "$tmp/port"
	FIXTURE_PID=""
	perl "$BATS_TEST_DIRNAME/httpFixture.pl" "$tmp/port" "$seq" "$tmp/bodies" &
	FIXTURE_PID=$!
	local attempt
	for ((attempt = 0; attempt < 100; attempt++)); do
		[[ -s "$tmp/port" ]] && break
		sleep 0.05
	done
	FIXTURE_PORT="$(cat "$tmp/port")"
	FIXTURE_URL="http://127.0.0.1:${FIXTURE_PORT}/sparql"
}

function stop_http_fixture {
	if [[ -n "${FIXTURE_PID:-}" ]]; then
		kill "$FIXTURE_PID" 2>/dev/null || true
		wait "$FIXTURE_PID" 2>/dev/null || true
		FIXTURE_PID=""
	fi
}

function teardown {
	stop_http_fixture
}

function http_request_count {
	find "$BATS_TEST_TMPDIR/bodies" -type f -name '*.body' | wc -l | tr -d '[:space:]'
}


function assert_scoped_lazy_operation {
	local operation="$1"
	local record="$BATS_TEST_TMPDIR/${operation}.calls"
	: > "$record"
	sd_include w3c || return 1

	record_w3c_call() {
		local name="$1"
		shift
		local line="$name"
		local arg
		for arg in "$@"; do
			line+=$'\t'"$arg"
		done
		printf '%s\n' "$line" >> "$record"
	}
	sd_w3c_validate() { record_w3c_call validate "$@"; }
	sd_w3c_update() { record_w3c_call update "$@"; }
	sd_w3c_query() { record_w3c_call query "$@"; }
	sd_w3c_load() { record_w3c_call load "$@"; }
	sd_w3c_size() { record_w3c_call size "$@"; }
	sd_w3c_erase() { record_w3c_call erase "$@"; }

	local TEST="http://example.org/sparql"
	local TEST_TYPE=""
	local out="$BATS_TEST_TMPDIR/${operation}.out"
	local err="$BATS_TEST_TMPDIR/${operation}.err"
	local rc=0
	case "$operation" in
		validate) sd_driver_validate TEST >"$out" 2>"$err" || rc=$? ;;
		update) sd_driver_update TEST >"$out" 2>"$err" || rc=$? ;;
		query) sd_driver_query TEST "text/csv" >"$out" 2>"$err" || rc=$? ;;
		load) sd_driver_load TEST PUT "urn:graph:test" >"$out" 2>"$err" || rc=$? ;;
		size) sd_driver_size TEST >"$out" 2>"$err" || rc=$? ;;
		erase) sd_driver_erase TEST >"$out" 2>"$err" || rc=$? ;;
	esac

	local expected
	case "$operation" in
		validate) expected=$'validate\tTEST' ;;
		update) expected=$'validate\tTEST\nupdate\tTEST' ;;
		query) expected=$'validate\tTEST\nquery\tTEST\ttext/csv' ;;
		load) expected=$'validate\tTEST\nload\tTEST\turn:graph:test\tPUT' ;;
		size) expected=$'validate\tTEST\nsize\tTEST' ;;
		erase) expected=$'validate\tTEST\nerase\tTEST' ;;
	esac

	[[ "$rc" -eq 0 ]]
	[[ "$TEST_TYPE" == "w3c" ]]
	[[ "$(cat "$err")" != *"sd__"* ]]
	[[ "$(cat "$err")" != *"command not found"* ]]
	[[ "$(cat "$record")" == "$expected" ]]
}



########## sd_driver_validate


@test "driver sd_driver_validate with missing endpoint" {
	run sd_driver_validate MYSID
	[[ "$status" -ne 0 ]]
}


@test "driver sd_driver_validate with invalid endpoint syntax" {
	local MYSID="ftp://query.wikidata.org/sparql"
	run sd_driver_validate MYSID
	[[ "$status" -ne 0 ]]
}


@test "driver sd_driver_validate to a store without driver" {
	local MYTEST="http://example.org/sparql"
	[[ -z "$MYTEST_TYPE" ]]
	sd_driver_validate MYTEST
	[[ "$MYTEST_TYPE" == "w3c" ]]
}


@test "driver sd_driver_validate to a store with valid driver" {
	local TEST="http://example/sparql"
	local TEST_TYPE="testdriver"
	run sd_driver_validate TEST 
    [[ "$status" -eq 0 ]]
}


@test "driver sd_driver_validate to an invalid driver" {
	local TEST="http://example/sparql"
	local TEST_TYPE="notexists"
	run sd_driver_validate TEST 
    [[ "$status" -ne 0 ]]
}


@test "driver sd_driver_validate gsp without endpoint" {
	local TEST="http://example/sparql"
	local TEST_TYPE="gsp"
	run sd_driver_validate TEST 
    [[ "$status" -ne 0 ]]
}


##########  sd_driver_update

@test "driver sd_driver_update" {
	local TEST="http://example/sparql"
	local TEST_TYPE="testdriver"
	run sd_driver_update TEST
    [[ "$status" -eq 0 ]]
}

@test "driver sd_driver_update invalid sid" {
	run sd_driver_update NOSTORE
    [[ "$status" -eq 1 ]]
}

########## sd_driver_query

@test "driver sd_driver_query" {
	local TEST="http://example/sparql"
	local TEST_TYPE="testdriver"
	run sd_driver_query TEST "text/csv"
    [[ "$status" -eq 0 ]]
}


@test "driver sd_driver_query invalid sid" {
	run sd_driver_query INVALIDSID "text/csv"
    [[ "$status" -gt 0 ]]
}



@test "driver sd_driver_query missing mimetype" {
	run sd_driver_query STORE
    [[ "$status" -gt 0 ]]
}


@test "driver validates unusual store identifiers through testdriver" {
	sd_include testdriver
	sd_testdriver_update() { printf '%s\n' update "$@"; }
	sd_testdriver_query() { printf '%s\n' query "$@"; }
	sd_testdriver_load() { printf '%s\n' load "$@"; }
	sd_testdriver_size() { printf '%s\n' size "$@"; }
	sd_testdriver_erase() { printf '%s\n' erase "$@"; }

	local var="http://example.org/var"
	local var_TYPE="testdriver"
	local regexp="http://example.org/regexp"
	local regexp_TYPE="testdriver"
	local module="http://example.org/module"
	local module_TYPE="testdriver"
	local MYSTORE="http://example.org/MYSTORE"
	local MYSTORE_TYPE="testdriver"

	for name in var regexp module MYSTORE; do
		run sd_driver_validate "$name"
		[[ "$status" -eq 0 ]]
		[[ -z "$output" ]]
		run sd_driver_update "$name"
		[[ "$status" -eq 0 ]]
		[[ "$output" == $'update\n'"$name" ]]
		run sd_driver_query "$name" "text/csv"
		[[ "$status" -eq 0 ]]
		[[ "$output" == $'query\n'"$name"$'\ntext/csv' ]]
		run sd_driver_load "$name" "PUT" "urn:graph:test"
		[[ "$status" -eq 0 ]]
		[[ "$output" == $'load\n'"$name"$'\nurn:graph:test\nPUT' ]]
		run sd_driver_size "$name"
		[[ "$status" -eq 0 ]]
		[[ "$output" == $'size\n'"$name" ]]
		run sd_driver_erase "$name"
		[[ "$status" -eq 0 ]]
		[[ "$output" == $'erase\n'"$name" ]]
	done
}


@test "driver invalid configured name fails without exiting the caller" {
	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include driver || exit 99
		TEST="http://example.org/sparql"
		TEST_TYPE="local-view"
		sd_driver_validate TEST
		echo "status=$?"
		echo continued
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *ERROR* ]]
	[[ "$output" == *"status=1"* ]]
	[[ "$output" == *"continued"* ]]
	[[ "$output" != *CRITICAL* ]]
}


@test "driver rejects missing endpoints for all identifiers" {
	for name in var regexp module MYSTORE MISSING; do
		unset "$name" "${name}_TYPE" 2>/dev/null || true
		run sd_driver_validate "$name"
		[[ "$status" -ne 0 ]]
	done
}


@test "driver sd_driver_load rejects graph IRIs with SPARQL delimiters" {
	sd_include testdriver || return 1
	local calls="$BATS_TEST_TMPDIR/load.calls"
	: > "$calls"
	sd_testdriver_validate() { return 0; }
	sd_testdriver_load() {
		printf '%s\n' "$1" "$2" "$3" >> "$calls"
		return 0
	}
	local TEST="http://example.org/sparql"
	local TEST_TYPE="testdriver"
	local -a invalid_graphs=(
		'urn:attacker> { <urn:s> <urn:p> <urn:o> . } }; DROP ALL; INSERT DATA { GRAPH <urn:target'
		'urn:graph>greater'
		'urn:graph"quote'
		'urn:graph{open'
		'urn:graph}close'
		'urn:graph\backslash'
		'urn:graph`backtick'
		$'urn:graph\nnewline'
		'urn:graph space'
		'urn:'
		'not-a-graph'
		'urn:graph<less'
		'urn:graph|pipe'
		'urn:graph^caret'
		$'urn:graph\tTab'
		$'urn:graph\x01control'
	)
	local graph
	for graph in "${invalid_graphs[@]}"; do
		run --separate-stderr sd_driver_load TEST PUT "$graph"
		[[ "$status" -eq 3 ]]
		[[ "$stderr" == *ERROR* ]]
		[[ ! -s "$calls" ]]
	done
}


@test "driver sd_driver_load accepts and preserves valid graph IRIs" {
	sd_include testdriver || return 1
	local calls="$BATS_TEST_TMPDIR/load.calls"
	: > "$calls"
	sd_testdriver_validate() { return 0; }
	sd_testdriver_load() {
		printf '%s\n' "$1" "$2" "$3" >> "$calls"
		return 0
	}
	local TEST="http://example.org/sparql"
	local TEST_TYPE="testdriver"
	local -a graphs=(
		'urn:graph:test'
		'https://example.org/graph'
		'https://example.org/graph%20one'
		'urn:graph:é'
	)
	local -a methods=('PUT' 'POST' 'PUT' 'POST')
	local i graph method expected
	for ((i = 0; i < ${#graphs[@]}; i++)); do
		graph="${graphs[$i]}"
		method="${methods[$i]}"
		: > "$calls"
		run --separate-stderr sd_driver_load TEST "$method" "$graph"
		[[ "$status" -eq 0 ]]
		[[ -z "$output" ]]
		[[ -z "$stderr" ]]
		expected=$'TEST\n'"$graph"$'\n'"$method"
		[[ "$(cat "$calls")" == "$expected" ]]
	done
}


@test "driver rejects D1 graph payload before HTTP load" {
	start_http_fixture 200 $'ok\n'
	local payload='urn:attacker> { <urn:s> <urn:p> <urn:o> . } }; DROP ALL; INSERT DATA { GRAPH <urn:target'
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		printf "%s\n" "<urn:input-s> <urn:input-p> <urn:input-o> ." | sd sparql graph -a POST "$1"
	' _ "$payload"
	[[ "$status" -eq 3 ]]
	[[ "$stderr" == *ERROR* ]]
	[[ "$(http_request_count)" -eq 0 ]]

	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		printf "%s\n" "<urn:input-s> <urn:input-p> <urn:input-o> ." | sd sparql graph -a POST "$1"
	' _ "urn:graph:test"
	[[ "$status" -eq 0 ]]
	[[ "$(http_request_count)" -eq 1 ]]
	local expected="$BATS_TEST_TMPDIR/expected.body"
	printf '%s\n' \
		'INSERT DATA{ GRAPH <urn:graph:test> {' \
		'<urn:input-s> <urn:input-p> <urn:input-o> .' \
		'}}' > "$expected"
	cmp "$expected" "$BATS_TEST_TMPDIR/bodies/1.body"
}


@test "driver lazy fallback uses caller-local type for all operations" {
	local operation
	for operation in validate update query load size erase; do
		assert_scoped_lazy_operation "$operation"
	done
}


@test "driver lazy fallback without local type updates global type" {
	sd_include w3c || return 1
	sd_w3c_validate() { return 0; }
	unset FALLBACK_TYPE 2>/dev/null || true
	local FALLBACK="http://example.org/sparql"
	local rc=0
	local err="$BATS_TEST_TMPDIR/fallback.err"
	sd_driver_validate FALLBACK >/dev/null 2>"$err" || rc=$?
	[[ "$rc" -eq 0 ]]
	[[ "${FALLBACK_TYPE-}" == "w3c" ]]
	[[ "$(cat "$err")" == *WARNING* ]]
}


@test "driver lazy fallback fails before dispatch when assignment is read-only" {
	sd_include w3c || return 1
	local record="$BATS_TEST_TMPDIR/readonly.calls"
	: > "$record"
	record_w3c_readonly_call() {
		printf '%s\n' "$1" >> "$record"
	}
	sd_w3c_validate() { record_w3c_readonly_call validate; return 0; }
	sd_w3c_update() { record_w3c_readonly_call update; return 0; }
	sd_w3c_query() { record_w3c_readonly_call query; return 0; }
	sd_w3c_load() { record_w3c_readonly_call load; return 0; }
	sd_w3c_size() { record_w3c_readonly_call size; return 0; }
	sd_w3c_erase() { record_w3c_readonly_call erase; return 0; }

	local TEST="http://example.org/sparql"
	local TEST_TYPE=""
	readonly TEST_TYPE
	local err="$BATS_TEST_TMPDIR/readonly.err"
	local rc=0
	sd_driver_validate TEST >/dev/null 2>"$err" || rc=$?
	[[ "$rc" -ne 0 ]]
	[[ ! -s "$record" ]]
	[[ "$(cat "$err")" == *ERROR* ]]

	rc=0
	sd_driver_update TEST >/dev/null 2>>"$err" || rc=$?
	[[ "$rc" -ne 0 ]]
	[[ ! -s "$record" ]]
	[[ "$(cat "$err")" == *ERROR* ]]
}


@test "driver rejects self dispatch promptly without exiting the caller" {
	run --separate-stderr timeout 5s bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include driver || exit 99
		TEST="http://example.org/sparql"
		TEST_TYPE="driver"
		sd_driver_validate TEST
		rc=$?
		echo continued
		exit "$rc"
	'
	[[ "$status" -eq 1 ]]
	[[ "$status" -ne 124 ]]
	[[ "$output" == *continued* ]]
	[[ "$stderr" == *ERROR* ]]
	[[ "$stderr" == *"invalid driver 'driver'"* ]]
}


@test "driver operation wrapper rejects self dispatch promptly" {
	run --separate-stderr timeout 5s bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include driver || exit 99
		TEST="http://example.org/sparql"
		TEST_TYPE="driver"
		sd_driver_update TEST
		rc=$?
		echo continued
		exit "$rc"
	'
	[[ "$status" -eq 1 ]]
	[[ "$status" -ne 124 ]]
	[[ "$output" == *continued* ]]
	[[ "$stderr" == *ERROR* ]]
	[[ "$stderr" == *"invalid driver 'driver'"* ]]
}


@test "driver rejects module without validation contract cleanly" {
	run --separate-stderr timeout 5s bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include driver || exit 99
		TEST="http://example.org/sparql"
		TEST_TYPE="core"
		sd_driver_validate TEST
		rc=$?
		echo continued
		exit "$rc"
	'
	[[ "$status" -eq 1 ]]
	[[ "$status" -ne 124 ]]
	[[ "$output" == *continued* ]]
	[[ "$stderr" == *ERROR* ]]
	[[ "$stderr" == *"core"* ]]
	[[ "$stderr" != *"command not found"* ]]
}


@test "driver accepts testdriver and w3c controls" {
	run --separate-stderr timeout 5s bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include driver || exit 99
		TEST="http://example.org/sparql"
		TEST_TYPE="testdriver"
		sd_driver_validate TEST || exit $?
		echo testdriver-control=0
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"testdriver-control=0"* ]]

	run --separate-stderr timeout 5s bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include driver || exit 99
		sd_include w3c || exit 99
		sd_w3c_validate() { return 0; }
		TEST="http://example.org/sparql"
		TEST_TYPE="w3c"
		sd_driver_validate TEST || exit $?
		echo w3c-control=0
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"w3c-control=0"* ]]
}
