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
	sd_include store
}

on_script_startup


function test_sid {
	local cmd="$1"
	shift 1

	# Tests setup
	local MYSTORE="$STORE" MYSTORE_TYPE="testdriver"

	run "$cmd" "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "STORE" ]]

	run "$cmd" -s MYSTORE "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "MYSTORE" ]]

	run "$cmd" -D "sid=MYSTORE"  "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "MYSTORE" ]]
	
	# test with bad store
	run "$cmd" -s NOTEXIST  "$@"
	[[ "$status" -eq 1 ]]

	run "$cmd"  -D "sid=NOTEXIST"  "$@"
	[[ "$status" -eq 1 ]]

	# test precendences
	run "$cmd" -D "sid=NOTEXIST" -s STORE "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "STORE" ]]

	run "$cmd" -s NOTEXIST -D "sid=STORE"  "$@"
	[[ "$status" -eq 0 ]]
	[[ "$output" == "STORE" ]]

}


@test "sd_store_erase interface " {
	test_sid sd_store_erase
}



@test "sd_store_size interface " {
	test_sid sd_store_size
}


@test "store size and erase dispatch to distinct testdriver operations" {
	sd_include testdriver
	sd_testdriver_size() { printf '%s\n' size "$@"; }
	sd_testdriver_erase() { printf '%s\n' erase "$@"; }

	run sd_store_size
	[[ "$status" -eq 0 ]]
	[[ "$output" == $'size\nSTORE' ]]

	run sd_store_erase
	[[ "$status" -eq 0 ]]
	[[ "$output" == $'erase\nSTORE' ]]
}


@test "sd_store commands accept unusual store identifiers" {
	local var="http://example.org/var"
	local var_TYPE="testdriver"
	local regexp="http://example.org/regexp"
	local regexp_TYPE="testdriver"
	local module="http://example.org/module"
	local module_TYPE="testdriver"
	local MYSTORE="http://example.org/MYSTORE"
	local MYSTORE_TYPE="testdriver"

	for name in var regexp module MYSTORE; do
		run sd_store_size -s "$name"
		[[ "$status" -eq 0 ]]
		[[ "$output" == "$name" ]]
		run sd_store_erase -s "$name"
		[[ "$status" -eq 0 ]]
		[[ "$output" == "$name" ]]
	done
}


function stub_store_driver {
	store_calls="$BATS_TEST_TMPDIR/driver.calls"
	store_marker="$BATS_TEST_TMPDIR/context.marker"
	sd_driver_erase() {
		printf 'erase %s\n' "$1" | tee -a "$store_calls"
	}

	sd_driver_size() {
		printf 'size %s\n' "$1" | tee -a "$store_calls"
	}
}


function assert_store_rejected {
	[[ ! -e "$store_marker" ]]
	[[ ! -e "$store_calls" ]]
	[[ -z "$output" ]]
	[[ "$status" -ne 0 ]]
	[[ "$stderr" == *'[ERROR]'* ]]
}


function check_store_context_rejected {
	local context="$1" operation
	local -x STORE_TEST_SECRET=store-test-dummy-secret

	for operation in erase size; do
		SD_DEFAULT_CONTEXT=sid=STORE run --separate-stderr "sd_store_${operation}" -D "$context"
		[[ "$output$stderr" != *"$STORE_TEST_SECRET"* ]]
		assert_store_rejected

		# Assign after core's default initialization, including for an empty context.
		SD_DEFAULT_CONTEXT="$context" run --separate-stderr "sd_store_${operation}"
		[[ "$output$stderr" != *"$STORE_TEST_SECRET"* ]]
		assert_store_rejected
	done
}


@test "store rejects command separators in either context source" {
	stub_store_driver
	check_store_context_rejected 'sid=STORE; : > "$store_marker"'
}


@test "store rejects command substitution in either context source" {
	stub_store_driver
	check_store_context_rejected 'sid=STORE$(: > "$store_marker")'
}


@test "public store erase rejects executable context text" {
	stub_store_driver
	run --separate-stderr sd store erase -D 'sid=STORE; : > "$store_marker"'
	assert_store_rejected
}


@test "store rejects malformed declarations in either context source" {
	stub_store_driver
	check_store_context_rejected 'bad-name'
}


@test "store rejects a malformed default context inherited by a new shell" {
	stub_store_driver
	export -f stub_store_driver
	local operation
	for operation in erase size; do
		run --separate-stderr env SD_DEFAULT_CONTEXT=bad-name bash -c '
			source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit
			sd_include store || exit
			stub_store_driver
			"sd_store_$1"
		' _ "$operation"
		assert_store_rejected
	done
}


@test "store rejects empty declarations without dumping shell variables" {
	stub_store_driver
	check_store_context_rejected ''
}


@test "store accepts only one alphabetic sid declaration" {
	stub_store_driver
	local context
	for context in '-p' 'other=STORE' 'sid=STORE other=MYSTORE' 'sid=' \
		'sid=STORE1' 'sid[0]=STORE' 'sid= STORE' $'sid=STORE\n'; do
		check_store_context_rejected "$context"
	done
}


@test "store dispatches the selected SID exactly once" {
	stub_store_driver
	local operation sid
	for operation in erase size; do
		for sid in STORE MYSTORE; do
			run --separate-stderr "sd_store_${operation}" -D "sid=$sid"
			[[ "$status" -eq 0 ]]
			[[ "$output" == "$operation $sid" && -z "$stderr" ]]
			[[ "$(cat "$store_calls")" == "$operation $sid" ]]
			rm "$store_calls"

			SD_DEFAULT_CONTEXT="sid=$sid" run --separate-stderr "sd_store_${operation}"
			[[ "$status" -eq 0 ]]
			[[ "$output" == "$operation $sid" && -z "$stderr" ]]
			[[ "$(cat "$store_calls")" == "$operation $sid" ]]
			rm "$store_calls"
		done
	done
}


@test "store rejects operands before calling the driver" {
	stub_store_driver
	local operation
	for operation in erase size; do
		run --separate-stderr "sd_store_${operation}" MYSTORE
		assert_store_rejected
		[[ "$stderr" == *'Unexpected argument'* ]]

		run --separate-stderr "sd_store_${operation}" -s MYSTORE -- extra operands
		assert_store_rejected
		[[ "$stderr" == *'Unexpected argument'* ]]

		run --separate-stderr "sd_store_${operation}" MYSTORE -s MYSTORE
		assert_store_rejected
		[[ "$stderr" == *'Unexpected argument'* ]]
	done
}


@test "public store erase rejects a positional store name" {
	stub_store_driver
	run --separate-stderr sd store erase MYSTORE
	assert_store_rejected
	[[ "$stderr" == *'Unexpected argument'* ]]
}
