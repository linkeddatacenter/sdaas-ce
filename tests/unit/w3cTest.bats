#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

bats_require_minimum_version 1.5.0

function on_script_startup {
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
}

on_script_startup

function start_fixture {
	local tmp="$BATS_TEST_TMPDIR"
	local seq="$tmp/responses.seq"
	: > "$seq"
	rm -rf "$tmp/bodies"
	mkdir -p "$tmp/bodies"
	local i=0
	while [[ "$#" -gt 0 ]]; do
		i=$((i + 1))
		printf '%s' "$2" > "$tmp/body.$i"
		printf '%s %s\n' "$1" "$tmp/body.$i" >> "$seq"
		shift 2
	done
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

function stop_fixture {
	if [[ -n "${FIXTURE_PID:-}" ]]; then
		kill "$FIXTURE_PID" 2>/dev/null || true
		wait "$FIXTURE_PID" 2>/dev/null || true
		FIXTURE_PID=""
	fi
}

function teardown {
	stop_fixture
}

function request_count {
	find "$BATS_TEST_TMPDIR/bodies" -type f -name '*.body' | wc -l | tr -d '[:space:]'
}


function run_graph_load {
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		if [[ "$4" == direct ]]; then
			sd_include w3c || exit 99
			printf "%s" "$3" | sd_w3c_load STORE "$2" "$1"
		else
			printf "%s" "$3" | sd sparql graph -a "$1" "$2"
		fi
	' _ "$1" "$2" "$3" "${4:-public}"
}


@test "w3c graph load rejects an IRIREF delimiter through the public command" {
	start_fixture 200 ''
	local method
	for method in POST PUT; do
		run_graph_load "$method" 'urn:g>extra' $'<urn:s> <urn:p> <urn:o> .\n'
		[[ "$status" -ne 0 ]]
		[[ -z "$output" ]]
		[[ "$stderr" == *ERROR* ]]
		[[ "$(request_count)" -eq 0 ]]
	done
}


@test "w3c graph load rejects invalid IRIREF characters at the driver boundary" {
	start_fixture 200 ''
	local invalid
	for invalid in '<' '>' '"' '{' '}' '|' '^' '`' '\' ' ' $'\t' $'\n' $'\x1f' $'\x7f'; do
		run_graph_load PUT "urn:g${invalid}extra" $'<urn:s> <urn:p> <urn:o> .\n' direct
		[[ "$status" -ne 0 ]]
		[[ -z "$output" ]]
		[[ "$stderr" == *ERROR* && "$stderr" != *$'\n'* ]]
		[[ "$(request_count)" -eq 0 ]]
	done
}


@test "w3c graph load preserves valid graph IRIs in POST and PUT bodies" {
	start_fixture 200 ''
	local method graph body request=0
	local triple='<urn:s> <urn:p> <urn:o> .'
	local expected="$BATS_TEST_TMPDIR/expected.update"
	for method in POST PUT; do
		for graph in urn:g 'http://example.test/graph' 'urn:g%3E' 'urn:g:café'; do
			run_graph_load "$method" "$graph" "$triple"$'\n'
			[[ "$status" -eq 0 ]]
			[[ -z "$output" && -z "$stderr" ]]
			request=$((request + 1))
			[[ "$(request_count)" -eq "$request" ]]
			body="$BATS_TEST_TMPDIR/bodies/$request.body"
			{
				if [[ "$method" == PUT ]]; then
					printf 'DROP SILENT GRAPH <%s>;\n' "$graph"
				fi
				printf 'INSERT DATA{ GRAPH <%s> {\n%s\n}}\n' "$graph" "$triple"
			} > "$expected"
			cmp "$expected" "$body"
		done
	done
}


@test "w3c graph load accepts a single triple with or without a final newline" {
	start_fixture 200 ''
	local method input first_request request=0
	local triple='<urn:s> <urn:p> <urn:o> .'
	for method in POST PUT; do
		first_request=$((request + 1))
		for input in "$triple"$'\n' "$triple"; do
			run_graph_load "$method" urn:g "$input"
			[[ "$status" -eq 0 ]]
			[[ -z "$output" && -z "$stderr" ]]
			request=$((request + 1))
			[[ "$(request_count)" -eq "$request" ]]
		done
		cmp "$BATS_TEST_TMPDIR/bodies/$first_request.body" "$BATS_TEST_TMPDIR/bodies/$request.body"
	done
}


@test "w3c graph load skips zero-byte input for POST and PUT" {
	start_fixture 200 ''
	local method
	for method in POST PUT; do
		SD_LOG_PRIORITY=6 run_graph_load "$method" urn:g ''
		[[ "$status" -eq 0 ]]
		[[ -z "$output" ]]
		[[ "$stderr" == *INFORMATIONAL*'No data stream, load skipped'* ]]
		[[ "$(request_count)" -eq 0 ]]
	done
}


@test "w3c graph load preserves a caller-owned stream_data function" {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include sparql && sd_include w3c || exit 99
		stream_data() { printf "%s\n" caller-owned; }
		sd_w3c_update() { cat >/dev/null; }
		printf "%s\n" "$1" | sd sparql graph urn:g || exit 1
		[[ "$(stream_data)" == caller-owned ]] || exit 1
		sd sparql graph urn:g <<< "$1" || exit 1
		stream_data
	' _ '<urn:s> <urn:p> <urn:o> .'
	[[ "$status" -eq 0 ]]
	[[ "$output" == caller-owned && -z "$stderr" ]]
}


@test "w3c graph load leaves stream_data undefined when the caller has none" {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include sparql && sd_include w3c || exit 99
		sd_w3c_update() { cat >/dev/null; }
		sd sparql graph urn:g <<< "$1" || exit 1
		! declare -F stream_data
	' _ '<urn:s> <urn:p> <urn:o> .'
	[[ "$status" -eq 0 ]]
	[[ -z "$output" && -z "$stderr" ]]
}


@test "w3c update is not retried on a failed response" {
	start_fixture 503 $'temporary error\n' 200 $'ok\n'
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		printf "%s" "$1" | sd sparql update
	' _ "INSERT DATA { <urn:s> <urn:p> <urn:o> }"
	[[ "$status" -eq 1 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *ERROR* ]]
	[[ "$(request_count)" -eq 1 ]]
}


@test "w3c graph load is not retried on a failed response" {
	start_fixture 503 $'temporary error\n' 200 $'ok\n'
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		printf "%s\n" "<urn:s> <urn:p> <urn:o> ." | sd sparql graph -a PUT urn:test:graph
	'
	[[ "$status" -eq 1 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *ERROR* ]]
	[[ "$(request_count)" -eq 1 ]]
}


@test "w3c erase is not retried on a failed response" {
	start_fixture 503 $'temporary error\n' 200 $'ok\n'
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd store erase
	'
	[[ "$status" -eq 1 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *ERROR* ]]
	[[ "$(request_count)" -eq 1 ]]
}


@test "w3c query retries discard failed response bodies for csv" {
	start_fixture 503 $'temporary error\n' 200 $'subject,object\nurn:a,urn:b\n'
	local expected="$BATS_TEST_TMPDIR/expected.csv"
	local actual="$BATS_TEST_TMPDIR/actual.csv"
	printf '%s' $'subject,object\nurn:a,urn:b\n' > "$expected"
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		printf "%s" "SELECT ?s ?o WHERE { ?s ?p ?o }" | sd sparql query -o csv > "$1"
	' _ "$actual"
	[[ "$status" -eq 0 ]]
	cmp "$expected" "$actual"
	[[ "$(request_count)" -eq 2 ]]
	cmp "$BATS_TEST_TMPDIR/bodies/1.body" "$BATS_TEST_TMPDIR/bodies/2.body"
}


@test "w3c query retries discard failed response bodies for csv-f1" {
	start_fixture 503 $'temporary error\n' 200 $'subject,object\nurn:a,urn:b\n'
	local expected="$BATS_TEST_TMPDIR/expected.txt"
	local actual="$BATS_TEST_TMPDIR/actual.txt"
	printf '%s' $'urn:a\n' > "$expected"
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		printf "%s" "SELECT ?s ?o WHERE { ?s ?p ?o }" | sd sparql query -o csv-f1 > "$1"
	' _ "$actual"
	[[ "$status" -eq 0 ]]
	cmp "$expected" "$actual"
	[[ "$(request_count)" -eq 2 ]]
	cmp "$BATS_TEST_TMPDIR/bodies/1.body" "$BATS_TEST_TMPDIR/bodies/2.body"
}


@test "w3c query fails with empty stdout on repeated errors" {
	start_fixture 503 $'temporary error\n'
	local actual="$BATS_TEST_TMPDIR/actual.csv"
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		printf "%s" "SELECT ?s ?o WHERE { ?s ?p ?o }" | sd sparql query -o csv > "$1"
	' _ "$actual"
	[[ "$status" -ne 0 ]]
	[[ ! -s "$actual" ]]
	[[ -n "$stderr" ]]
}


@test "w3c size propagates a failed query status" {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_curl() { return 23; }
		sd store size
	'
	[[ "$status" -eq 23 ]]
	[[ -z "$output" ]]
}


@test "w3c size propagates a failed CSV conversion without printing a count" {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include w3c || exit 99
		sd_w3c_query() { cat >/dev/null; printf "ntriples\n0\n"; }
		csvtool() { cat >/dev/null; printf "0\n"; return 17; }
		sd store size
	'
	[[ "$status" -eq 17 ]]
	[[ -z "$output" ]]
}


function run_store_size {
	run --separate-stderr env STORE="$FIXTURE_URL" STORE_TYPE=w3c bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd store size > "$1"
	' _ "$BATS_TEST_TMPDIR/actual.size"
}


@test "w3c size returns zero for an empty store" {
	start_fixture 200 $'s,ntriples\n0\n'
	run_store_size
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	printf '0\n' > "$BATS_TEST_TMPDIR/expected.size"
	cmp "$BATS_TEST_TMPDIR/expected.size" "$BATS_TEST_TMPDIR/actual.size"
	[[ "$(request_count)" -eq 1 ]]
}


@test "w3c size preserves a count larger than the integer range" {
	local count=184467440737095516160000000000000000001
	start_fixture 200 $'ntriples\n'"$count"$'\n'
	run_store_size
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	printf '%s\n' "$count" > "$BATS_TEST_TMPDIR/expected.size"
	cmp "$BATS_TEST_TMPDIR/expected.size" "$BATS_TEST_TMPDIR/actual.size"
	[[ "$(request_count)" -eq 1 ]]
}


@test "w3c size rejects successful responses without exactly one nonnegative count" {
	local response
	for response in '' $'ntriples\n' $'ntriples\nnot-a-number\n' $'ntriples\n-1\n' $'ntriples\n0\n1\n'; do
		start_fixture 200 "$response"
		run_store_size
		[[ "$status" -ne 0 ]]
		[[ ! -s "$BATS_TEST_TMPDIR/actual.size" ]]
		[[ -n "$stderr" ]]
		[[ "$(request_count)" -eq 1 ]]
		stop_fixture
	done
}
