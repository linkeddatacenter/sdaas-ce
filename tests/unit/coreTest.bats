#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

bats_require_minimum_version 1.5.0

function on_script_startup {
	_SAVED_PRIORITY="$SD_LOG_PRIORITY"
	SD_LOG_PRIORITY=2
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
}

on_script_startup

function setup {
	SD_LOG_PRIORITY=2
}

function teardown {
	SD_LOG_PRIORITY="$_SAVED_PRIORITY"
}


########## Test sd_log 

@test "core sd_log with default priority" {
	SD_LOG_PRIORITY=7
	run sd_log "test message as NOTICE"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" =~ NOTICE.+test\ message\ as\ NOTICE$ ]]
}


@test "core sd_log with ERROR priority" {
	SD_LOG_PRIORITY=7
	run sd_log -p ERROR "test message as ERROR"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" =~ ERROR.+test\ message\ as\ ERROR ]]
}


@test "core sd_log with 3 priority" {
	SD_LOG_PRIORITY=7
	run sd_log -p 3 "test message as ERROR"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" =~ ERROR.+test\ message\ as\ ERROR$ ]]
}


@test "core sd_log with file" {
	SD_LOG_PRIORITY=7
	local log_file="$BATS_TEST_TMPDIR/sd_log_test_file.txt"
	echo "test line 1" > "$log_file"
	run sd_log -p ERROR -f "$log_file" "file as ERROR"
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" =~ file\ as\ ERROR$ ]]
	[[ "${lines[1]}" == 'test line 1' ]]
}


@test "core sd_log truncates a long log file" {
	local log_file="$BATS_TEST_TMPDIR/log.txt"
	local payload
	printf -v payload '%01025d' 1
	printf '%s\n' "$payload" > "$log_file"

	SD_LOG_PRIORITY=7
	run sd_log -p ERROR -f "$log_file" "long log file"
	[[ "$status" -eq 0 ]]
	[[ "${lines[1]}" == "${payload:0:1024}...see more info at $log_file (size=1026 bytes)" ]]
}


@test "core sd_log keeps messages literal and on stderr" {
	local original="$PWD"
	mkdir -p "$BATS_TEST_TMPDIR/glob"
	cd "$BATS_TEST_TMPDIR/glob" || return 1
	touch alpha beta
	SD_LOG_PRIORITY=7
	run --separate-stderr sd_log 'Got  *  in query'
	cd "$original" || return 1
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *'Got  *  in query'* ]]
	[[ "$stderr" != *"alpha"* ]]
	[[ "$stderr" != *"beta"* ]]
}


@test "core sd_log preserves repeated spaces and newlines" {
	local message=$'line  one\nline two'
	SD_LOG_PRIORITY=7
	run --separate-stderr sd_log "$message"
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *$'line  one\nline two'* ]]
}


@test "core sd_log parses -S 08 and rejects 2+3" {
	SD_LOG_PRIORITY=7
	run --separate-stderr sd_log -S 08 "123456789"
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"12345678" ]]
	[[ "$stderr" != *"123456789"* ]]

	run --separate-stderr sd_log -S 2+3 "123456789"
	[[ "$status" -eq 1 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"Invalid size"* ]]
	[[ "$stderr" != *"1234567"* ]]
}


@test "core sd_log normalizes named and numeric priorities" {
	SD_LOG_PRIORITY=ERROR
	run --separate-stderr sd_log -p ERROR "visible error"
	[[ "$status" -eq 0 ]]
	[[ "$stderr" == *"visible error"* ]]

	run --separate-stderr sd_log -p NOTICE "hidden notice"
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ -z "$stderr" ]]

	run --separate-stderr sd_log -p 03 "numeric error"
	[[ "$status" -eq 0 ]]
	[[ "$stderr" == *"numeric error"* ]]
}


@test "core sd_log works at top level under nounset" {
	SD_LOG_PRIORITY=7
	run --separate-stderr bash -c '
		set -u
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_log "top level nounset message"
	'
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"top level nounset message"* ]]
}


@test "core sd_log ignores missing files and directories" {
	SD_LOG_PRIORITY=7
	local missing="$BATS_TEST_TMPDIR/missing.log"
	mkdir -p "$BATS_TEST_TMPDIR/adir"

	run --separate-stderr sd_log -p ERROR -f "$missing" "missing file"
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"missing file"* ]]
	[[ "$stderr" != *"head:"* ]]
	[[ "$stderr" != *"No such file"* ]]

	run --separate-stderr sd_log -p ERROR -f "$BATS_TEST_TMPDIR/adir" "directory file"
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"directory file"* ]]
	[[ "$stderr" != *"head:"* ]]
	[[ "$stderr" != *"Is a directory"* ]]
}


@test "core sd_log reads dash-prefixed attachment names" {
	local original="$PWD"
	cd "$BATS_TEST_TMPDIR" || return 1
	printf 'dash content\n' > ./-dash.log
	SD_LOG_PRIORITY=7
	run --separate-stderr sd_log -p ERROR -f -dash.log "dash file"
	cd "$original" || return 1
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"dash content"* ]]
}


@test "core sd_log caps attachments at 1024 bytes" {
	local file_1024="$BATS_TEST_TMPDIR/file1024.log"
	local file_1025="$BATS_TEST_TMPDIR/file1025.log"
	local payload_1024 payload_1025
	printf -v payload_1024 '%01024d' 7
	printf -v payload_1025 '%01025d' 8
	printf '%s' "$payload_1024" > "$file_1024"
	printf '%s' "$payload_1025" > "$file_1025"

	SD_LOG_PRIORITY=7
	run --separate-stderr sd_log -p ERROR -f "$file_1024" "exact limit"
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"$payload_1024"* ]]
	[[ "$stderr" != *"see more info"* ]]

	run --separate-stderr sd_log -p ERROR -f "$file_1025" "over limit"
	[[ "$status" -eq 0 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"${payload_1025:0:1024}...see more info at $file_1025 (size=1025 bytes)"* ]]
	[[ "$stderr" != *"$payload_1025"* ]]
}


########## Test sd_error

@test "core sd_error" {
	SD_LOG_PRIORITY=7
	run sd_error "test message as ERROR" 3
	[[ "$status" -eq 3 ]]
	[[ "${lines[0]}" =~ "[ERROR]" ]]
	[[ "${lines[0]}" =~ "test message as ERROR" ]]
	[[ "${lines[0]}" == *"(3)"* ]]
}


@test "core sd_error validates status range" {
	SD_LOG_PRIORITY=7
	run sd_error
	[[ "$status" -eq 1 ]]
	run sd_error "failure" 255
	[[ "$status" -eq 255 ]]
	for invalid in 0 256 abc; do
		run sd_error "failure" "$invalid"
		[[ "$status" -eq 1 ]]
	done
}


########## Test sd_validate

@test "core sd_validate ok" {
	local MYSTORE="http://test:9090/xxx/sparql"
	local MYSTORE_TYPE=w3c
	local sid=MYSTORE
	run sd_validate sid "^[a-zA-Z]+$"
	[ "$status" -eq 0 ]
	run sd_validate "$sid" "^http://"
	[ "$status" -eq 0 ]
	run sd_validate MYSTORE_TYPE "^w3c$"
	[ "$status" -eq 0 ]
}


@test "core sd_validate ko" {
	local MYSTORE="http://test:9090/xxx/sparql"
	local sid=MYSTORE
	run sd_validate "$sid" "^[a-zA-Z]+$"
	[[ "$status" -ne 0 ]]
}


@test "core sd_validate handles a missing indirect variable" {
	run sd_validate NOT_SET "^x$"
	[[ "$status" -ne 0 ]]
}


########## Test sd_abort

@test "core sd_abort" {
	run sd_abort HALT
	[[ "$status" -eq 2 ]]
}


########## Test sd

@test "test SD" {
	run sd view version
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "$SDAAS_VERSION" ]]
}


@test "core sd abort exits for a failing handler" {
	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd -A view config extra
		echo continued
	'
	[[ "$status" -eq 2 ]]
	[[ "$output" == *CRITICAL* ]]
	[[ "$output" != *continued* ]]
}


@test "core sd abort reaches the abort policy under errexit" {
	run bash -c '
		set -e
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd -A view config extra
		echo continued
	'
	[[ "$status" -eq 2 ]]
	[[ "$output" == *CRITICAL* ]]
	[[ "$output" != *continued* ]]
}


@test "core SD_ABORT_ON_FAIL accepts true and 1" {
	for value in true 1; do
		run env SD_ABORT_ON_FAIL="$value" bash -c '
			source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
			sd view config extra
			echo continued
		'
		[[ "$status" -eq 2 ]]
		[[ "$output" == *CRITICAL* ]]
		[[ "$output" != *continued* ]]
	done
}


@test "core sd returns ordinary handler failures without abort" {
	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd view config extra
		echo "status=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"status=1"* ]]
	[[ "$output" != *CRITICAL* ]]
}


@test "core sd validates SD_ABORT_ON_FAIL before dispatch" {
	run env SD_ABORT_ON_FAIL=maybe SD_LOG_PRIORITY=7 bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd view version
	'
	[[ "$status" -eq 1 ]]
	[[ "$output" == *ERROR* ]]
	[[ "$output" != *"$SDAAS_VERSION"* ]]
}


@test "core sd missing handler returns 127 and aborts with -A" {
	run env SD_LOG_PRIORITY=7 bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd view nosuch
		echo "status=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"status=127"* ]]
	[[ "$output" == *ERROR* ]]

	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd -A view nosuch
		echo continued
	'
	[[ "$status" -eq 2 ]]
	[[ "$output" == *CRITICAL* ]]
	[[ "$output" != *continued* ]]
}


@test "core sd recovers from stale markers" {
	run bash -c '
		__module_view=1
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd view version
		echo "status=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"status=127"* ]]
	[[ "$output" != *"invalid variable name"* ]]

	run bash -c '
		__module_core=1
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd view version
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == "$SDAAS_VERSION" ]]

	run bash -c '
		__module_core=0
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		declare -F sd >/dev/null && echo defined
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == "defined" ]]
}


@test "core sd keeps early error codes under abort mode" {
	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd -A -z input; echo "option=$?"
		sd -A local-view config; echo "module=$?"
		sd -A view BADFUNC; echo "function=$?"
		sd -A nosuch version; echo "load=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"option=1"* ]]
	[[ "$output" == *"module=1"* ]]
	[[ "$output" == *"function=2"* ]]
	[[ "$output" == *"load=3"* ]]
	[[ "$output" != *CRITICAL* ]]
}


@test "core sd help works with abort mode" {
	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd -A -h view modules
		echo "status=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"https://linkeddata.center/sdaas/reference/sd_view_modules"* ]]
	[[ "$output" == *"status=0"* ]]
}


@test "core sd forwards arguments containing spaces verbatim" {
	local home="$BATS_TEST_TMPDIR/home"
	mkdir -p "$home/modules"
	cat > "$home/modules/spaces" <<'EOF'
if [[ ! -z ${__module_spaces+x} ]]; then return ; else __module_spaces=1 ; fi
sd_spaces_echo() {
	local arg
	for arg in "$@"; do
		printf '[%s]\n' "$arg"
	done
}
EOF
	run env HOME="$home" bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd spaces echo "a b" " c " ""
	'
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "[a b]" ]]
	[[ "${lines[1]}" == "[ c ]" ]]
	[[ "${lines[2]}" == "[]" ]]
}


@test "core sd handles missing arguments under nounset" {
	run bash -c '
		set -u
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd view
		echo "status=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"status=2"* ]]
	[[ "$output" != *unbound* ]]
}


########## Test module loading

@test "sd_include clears failed markers and caches successful loads" {
	local home="$BATS_TEST_TMPDIR/home"
	mkdir -p "$home/modules"
	cat > "$home/modules/demo" <<'EOF'
if [[ ! -z ${__module_demo+x} ]]; then return ; else __module_demo=1 ; fi
echo init >> "$HOME/init.log"
if [[ ! -f "$HOME/fixed" ]]; then return 19; fi
sd_demo_greet() { printf 'hello %s\n' "$1"; }
EOF
	run env HOME="$home" bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include demo; echo "first=$?"
		touch "$HOME/fixed"
		sd_include demo; echo "second=$?"
		sd_include demo; echo "third=$?"
		sd demo greet "a b"; echo "dispatch=$?"
		echo "init=$(wc -l < "$HOME/init.log")"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"first=19"* ]]
	[[ "$output" == *"second=0"* ]]
	[[ "$output" == *"third=0"* ]]
	[[ "$output" == *"hello a b"* ]]
	[[ "$output" == *"dispatch=0"* ]]
	[[ "$output" == *"init=2"* ]]
}


@test "dependent module includes fail with the driver status" {
	local home="$BATS_TEST_TMPDIR/home"
	mkdir -p "$home/modules"
	cat > "$home/modules/driver" <<'EOF'
if [[ ! -z ${__module_driver+x} ]]; then return ; else __module_driver=1 ; fi
return 41
EOF
	run env HOME="$home" bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include store; echo "store=$?"
		sd_include sparql; echo "sparql=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"store=41"* ]]
	[[ "$output" == *"sparql=41"* ]]
}


@test "module names are validated across loading and dispatch" {
	local home="$BATS_TEST_TMPDIR/home"
	mkdir -p "$home/modules"
	run env HOME="$home" bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include driver || exit 99
		sd_include local-view; echo "direct=$?"
		sd_include -f local-view; echo "forced=$?"
		sd -h local-view config; echo "help=$?"
		sd local-view config; echo "dispatch=$?"
		TEST="http://example.org/sparql"
		TEST_TYPE="local-view"
		sd_driver_validate TEST; echo "driver=$?"
		sd view version; echo "next=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"direct=1"* ]]
	[[ "$output" == *"forced=1"* ]]
	[[ "$output" == *"help=1"* ]]
	[[ "$output" == *"dispatch=1"* ]]
	[[ "$output" == *"driver=1"* ]]
	[[ "$output" == *"$SDAAS_VERSION"* ]]
	[[ "$output" == *"next=0"* ]]
	[[ "$output" != *"invalid variable name"* ]]
}


@test "local modules override installed modules" {
	local home="$BATS_TEST_TMPDIR/home"
	mkdir -p "$home/modules"
	cat > "$home/modules/testdriver" <<'EOF'
if [[ ! -z ${__module_testdriver+x} ]]; then return ; else __module_testdriver=1 ; fi
sd_testdriver_stub() { echo "local-override $*"; }
EOF
	run env HOME="$home" bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include w3c; echo "w3c=$?"
		sd_include testdriver; echo "testdriver=$?"
		sd_testdriver_stub value
		if declare -F sd_testdriver_validate >/dev/null; then echo "validate=present"; else echo "validate=absent"; fi
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"w3c=0"* ]]
	[[ "$output" == *"testdriver=0"* ]]
	[[ "$output" == *"local-override value"* ]]
	[[ "$output" == *"validate=absent"* ]]
}


@test "forced include redefines functions and fresh shells drop removed ones" {
	local home="$BATS_TEST_TMPDIR/home"
	mkdir -p "$home/modules"
	cat > "$home/view.override" <<'EOF'
if [[ ! -z ${__module_view+x} ]]; then return ; else __module_view=1 ; fi
sd_view_replacement() { echo replacement; }
EOF
	run env HOME="$home" bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include view; echo "first=$?"
		cp "$1/view.override" "$HOME/modules/view"
		sd_include -f view; echo "reload=$?"
		sd_view_replacement; echo "replacement=ok"
		declare -F sd_view_version >/dev/null && echo "old=present" || echo "old=absent"
	' _ "$home"
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"first=0"* ]]
	[[ "$output" == *"reload=0"* ]]
	[[ "$output" == *"replacement"* ]]
	[[ "$output" == *"old=present"* ]]

	run env HOME="$home" bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include view || exit 99
		declare -F sd_view_version >/dev/null && echo "old=present" || echo "old=absent"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == "old=absent" ]]
}


########## Test sd_now

@test "core sd_now returns a valid xsd:dateTime in UTC" {
	run sd_now
	[[ "$status" -eq 0 ]]
	[[ "$output" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$ ]]
}


@test "core sd_now does not print a value on failure or invalid output" {
	run --separate-stderr env SD_LOG_PRIORITY=7 bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		date() { return 1; }
		sd_now
	'
	[[ "$status" -eq 1 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *ERROR* ]]

	run --separate-stderr env SD_LOG_PRIORITY=7 bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		date() { printf "not-a-date\n"; }
		sd_now
	'
	[[ "$status" -eq 1 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"Invalid xsd:dateTime"* ]]
}


########## Test sd_uuid

@test "core sd_uuid does not print a prefix on failure or empty read" {
	run --separate-stderr env SD_LOG_PRIORITY=7 bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		cat() { return 1; }
		sd_uuid
	'
	[[ "$status" -eq 1 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *ERROR* ]]
	[[ "$output" != *"urn:uuid:"* ]]

	run --separate-stderr env SD_LOG_PRIORITY=7 bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		cat() { :; }
		sd_uuid
	'
	[[ "$status" -eq 1 ]]
	[[ -z "$output" ]]
	[[ "$stderr" == *"Invalid UUID"* ]]
	[[ "$output" != *"urn:uuid:"* ]]
}


@test "core startup aborts when agent id generation fails" {
	run --separate-stderr bash -c '
		cat() { return 1; }
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
		echo loaded
	'
	[[ "$status" -eq 2 ]]
	[[ "$stderr" == *CRITICAL* ]]
	[[ "$output" != *loaded* ]]
}


@test "core sd_uuid returns distinct valid identifiers" {
	local first second
	first="$(sd_uuid)"
	second="$(sd_uuid)"
	[[ "$first" =~ ^urn:uuid:[0-9a-f-]{36}$ ]]
	[[ "$second" =~ ^urn:uuid:[0-9a-f-]{36}$ ]]
	[[ "$first" != "$second" ]]
}


########## Test sd_url_encode

@test "sd_url_encode" {
	run sd_url_encode "http://w3.org/?test#name"
	[ "$status" -eq 0 ]
	[[ "${lines[0]}" == "http%3A%2F%2Fw3.org%2F%3Ftest%23name" ]]
}


@test "sd_url_encode quotes option-like input" {
	for value in -n -e -E -ne; do
		run sd_url_encode "$value"
		[[ "$status" -eq 0 ]]
		[[ "$output" == "$value" ]]
	done
	run sd_url_encode ""
	[[ "$status" -eq 0 ]]
	[[ "$output" == "" ]]
	run sd_url_encode $'a\nb'
	[[ "$status" -eq 0 ]]
	[[ "$output" == "a%0Ab" ]]
}


@test "sd_url_encode propagates a jq failure" {
	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		jq() { return 5; }
		sd_url_encode "abc"
	'
	[[ "$status" -eq 5 ]]
}


########## sd_return_first_non_zero

@test "sd_return_first_non_zero" {
	run sd_return_first_non_zero
	[ "$status" -eq 0 ]

	run sd_return_first_non_zero 0
	[ "$status" -eq 0 ]

	run sd_return_first_non_zero 0 0 0 0
	[ "$status" -eq 0 ]

	run sd_return_first_non_zero 0 1 2 3
	[ "$status" -eq 1 ]

	run sd_return_first_non_zero 0 0 2 3
	[ "$status" -eq 2 ]

	run sd_return_first_non_zero 0 7 9
	[ "$status" -eq 7 ]
}


@test "sd_return_first_non_zero preserves caller variables" {
	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		element=keep
		sd_return_first_non_zero 0 7 9
		echo "status=$? element=$element"
		readonly element
		sd_return_first_non_zero 0 7 9
		echo "readonly=$?"
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"status=7 element=keep"* ]]
	[[ "$output" == *"readonly=7"* ]]
}


########## CLI startup

@test "sdaas runs the batch command and interactive shell with a spaced install path" {
	local repo
	repo="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
	local install="$BATS_TEST_TMPDIR/install dir"
	mkdir -p "$install"
	cp -R "$SDAAS_INSTALL_DIR/." "$install/"
	local sdaas="$repo/bin/sdaas"

	run env SDAAS_INSTALL_DIR="$install" bash "$sdaas" -c \
		'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd view version'
	[[ "$status" -eq 0 ]]
	[[ "$output" == "$SDAAS_VERSION" ]]

	run env SDAAS_INSTALL_DIR="$install" bash "$sdaas" -i -c \
		'declare -F sd >/dev/null && printf "%s\n" "$SDAAS_VERSION"'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"$SDAAS_VERSION"* ]]
	[[ "$output" != *"command not found"* ]]
}


@test "sdaas script initializes core and preserves arguments" {
	local repo sdaas script
	repo="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
	sdaas="$repo/bin/sdaas"
	script="$BATS_TEST_TMPDIR/script file.sdaas"
	cat > "$script" <<'EOF'
declare -F sd >/dev/null || exit 23
printf 'zero=<%s>\n' "$0"
printf 'first=<%s>\n' "$1"
printf 'second=<%s>\n' "$2"
printf 'count=%s\n' "$#"
EOF

	run env SDAAS_INSTALL_DIR="$SDAAS_INSTALL_DIR" bash "$sdaas" \
		"$script" "first arg" "second arg"
	[[ "$status" -eq 0 ]]
	[[ "${#lines[@]}" -eq 4 ]]
	[[ "${lines[0]}" == "zero=<$script>" ]]
	[[ "${lines[1]}" == "first=<first arg>" ]]
	[[ "${lines[2]}" == "second=<second arg>" ]]
	[[ "${lines[3]}" == "count=2" ]]
}


@test "sdaas executable script resolves through shebang" {
	local repo sdaas bin_dir script
	repo="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
	sdaas="$repo/bin/sdaas"
	bin_dir="$BATS_TEST_TMPDIR/bin"
	mkdir -p "$bin_dir"
	ln -s "$sdaas" "$bin_dir/sdaas"
	script="$BATS_TEST_TMPDIR/direct script.sdaas"
	cat > "$script" <<'EOF'
#!/usr/bin/env sdaas
declare -F sd >/dev/null || exit 23
printf 'direct=<%s>\n' "$1"
EOF
	chmod +x "$script"

	run env SDAAS_INSTALL_DIR="$SDAAS_INSTALL_DIR" \
		PATH="$bin_dir:$PATH" "$script" "value with spaces"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "direct=<value with spaces>" ]]
}


@test "sdaas script accepts explicit core initialization" {
	local repo sdaas script
	repo="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
	sdaas="$repo/bin/sdaas"
	script="$BATS_TEST_TMPDIR/sourced.sdaas"
	cat > "$script" <<'EOF'
source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
declare -F sd >/dev/null || exit 98
printf 'initialized\n'
EOF

	run env SDAAS_INSTALL_DIR="$SDAAS_INSTALL_DIR" bash "$sdaas" "$script"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "initialized" ]]
}


@test "sdaas script propagates exit status" {
	local repo sdaas script
	repo="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
	sdaas="$repo/bin/sdaas"
	script="$BATS_TEST_TMPDIR/exit.sdaas"
	printf 'exit 37\n' > "$script"

	run env SDAAS_INSTALL_DIR="$SDAAS_INSTALL_DIR" bash "$sdaas" "$script"
	[[ "$status" -eq 37 ]]
	[[ -z "$output" ]]
}
