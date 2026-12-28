#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

bats_require_minimum_version 1.5.0

function on_script_startup {
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
	sd_include view
}

on_script_startup


@test "view modules" {
	run sd_view_modules
	[[ "$status" -eq 0 ]]
	[[ ${#lines[@]} -ge 6 ]]
}



@test "view modules extra argument" {
	run sd_view_modules xxx
	[[ "$status" -ne 0 ]]
	[[ ${output} =~ ERROR ]]
}



@test "view module" {
	run --separate-stderr sd view module view
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	[[ "$output" == $'sd_view_config()\nsd_view_modules()\nsd_view_module()\nsd_view_version()\nsd_view_agent()\nsd_view_ontology()' ]]
}



@test "view module with missing module" {
	run --separate-stderr sd view module
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *'a module is required'* ]]
}


@test "view config" {
	run sd_view_config
	[ "$status" -eq 0 ]
	[ ${#lines[@]} -gt 1 ]
}

@test "view config with extra param" {
	run sd_view_config xxx
	[ "$status" -ne 0 ]
	[[ ${output} =~ ERROR ]]
}


@test "view ontology" {
	run sd_view_ontology
	[[ "$status" -eq 0 ]]
	[[ ${lines[0]} =~ "<http://linkeddata.center/kees/v1>" ]]
	
	run sd_view_ontology -o ntriples
	[[ "$status" -eq 0 ]]
	[[ ${lines[0]} =~ "<http://linkeddata.center/kees/v1>" ]]
}


@test "view ontology -o turtle" {
	run sd_view_ontology -o turtle
	[[ "$status" -eq 0 ]]
	[[ ${lines[0]} =~ "@base <urn:sdaas:tbox> ." ]]
}



@test "view ontology -o rdfxml" {
	run sd_view_ontology -o rdfxml
	[[ "$status" -eq 0 ]]
	[[ ${lines[0]} =~ "<?xml version=\"1.0\" encoding=\"utf-8\"?>" ]]
}


@test "view version" {
	run sd_view_version
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "$SDAAS_VERSION" ]]
}



@test "view agent" {
	run sd_view_agent
	[[ "$status" -eq 0 ]]
}


@test "view ontology propagates a failed producer" {
	run bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include view || exit 99
		sd_rapper() {
			if [[ "$1" == "-g" ]]; then
				return 22
			fi
			cat >/dev/null
			return 0
		}
		sd_view_ontology
	'
	[[ "$status" -eq 2 ]]
	[[ "$output" == *CRITICAL* ]]
}


@test "view module rejects missing files, unsafe names, and extra arguments" {
	run --separate-stderr sd view module does-not-exist
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *'[ERROR]'* && "$stderr" == *does-not-exist* ]]

	run --separate-stderr sd view module ../../workspace/modules/view
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *'[ERROR]'* && "$stderr" == *'invalid module name'* ]]

	run --separate-stderr sd view module ''
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *'No module name specified'* ]]

	run --separate-stderr sd view module view extra
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *'a module is required'* ]]
}


@test "view module succeeds for a readable module with no matching commands" {
	local SDAAS_INSTALL_DIR="$BATS_TEST_TMPDIR"
	printf '%s\n' '# No public commands' > "$SDAAS_INSTALL_DIR/empty"
	run --separate-stderr sd view module empty
	[[ "$status" -eq 0 ]]
	[[ -z "$output" && -z "$stderr" ]]
}


@test "view module propagates extractor failure without partial output" {
	awk() { printf 'partial()\n'; return 29; }
	run --separate-stderr sd view module view
	[[ "$status" -eq 29 ]]
	[[ -z "$output" ]]
}


function capture_review_config {
	_view_config_compgen SDAAS_REVIEW_ > "$BATS_TEST_TMPDIR/config.out"
}


@test "view config displays percent conversions and backslashes literally" {
	local SDAAS_REVIEW_FORMAT='100%s/%d/%%/\n'
	local SDAAS_REVIEW_PLAIN=plain
	local expected="$BATS_TEST_TMPDIR/config.expected"
	printf '%s\n' 'SDAAS_REVIEW_FORMAT="100%s/%d/%%/\n"' 'SDAAS_REVIEW_PLAIN="plain"' > "$expected"

	run --separate-stderr capture_review_config
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	cmp "$expected" "$BATS_TEST_TMPDIR/config.out"
}


function teardown {
	local locked="$BATS_TEST_TMPDIR/ontology/locked"
	if [[ -d "$locked" ]]; then
		chmod u+rwx "$locked"
	fi
}


function run_ontology_fixture {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include view || exit 99
		SDAAS_ETC="$1"
		sd_view_agent() { printf "%s\n" "<urn:agent> <urn:p> <urn:o> ."; }
		sd_view_ontology || exit "$?"
		if declare -F get_triples >/dev/null; then
			exit 98
		fi
	' _ "$1"
}


@test "view ontology converts a single file and emits the agent once" {
	local ontology="$BATS_TEST_TMPDIR/ontology"
	mkdir "$ontology"
	printf '%s\n' '<urn:one> <urn:p> <urn:o> .' > "$ontology/one.ttl"

	run_ontology_fixture "$ontology"
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	[[ "$output" == $'<urn:one> <urn:p> <urn:o> .\n<urn:agent> <urn:p> <urn:o> .' ]]
}


@test "view ontology converts every file including paths with spaces" {
	local ontology="$BATS_TEST_TMPDIR/ontology with spaces"
	mkdir "$ontology"
	printf '%s\n' '<urn:one> <urn:p> <urn:o> .' > "$ontology/one.ttl"
	printf '%s\n' '<urn:two> <urn:p> <urn:o> .' > "$ontology/two with spaces.nt"

	run_ontology_fixture "$ontology"
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	[[ "$(LC_ALL=C sort <<< "$output")" == $'<urn:agent> <urn:p> <urn:o> .\n<urn:one> <urn:p> <urn:o> .\n<urn:two> <urn:p> <urn:o> .' ]]
}


@test "view ontology emits no partial RDF when discovery fails" {
	[[ "$EUID" -ne 0 ]] || skip "Requires an unprivileged user"
	local ontology="$BATS_TEST_TMPDIR/ontology"
	mkdir -p "$ontology/locked"
	printf '%s\n' '<urn:visible> <urn:p> <urn:o> .' > "$ontology/visible.ttl"
	printf '%s\n' '<urn:hidden> <urn:p> <urn:o> .' > "$ontology/locked/hidden.ttl"
	chmod 000 "$ontology/locked"

	run_ontology_fixture "$ontology"
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *locked* ]]
}


@test "view ontology rejects a directory with no RDF files" {
	local ontology="$BATS_TEST_TMPDIR/ontology"
	mkdir "$ontology"
	run_ontology_fixture "$ontology"
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *'No ontology RDF files found'* ]]
}


function assert_signature_literal {
	local format="$1" expected="$2" triples="$output"
	local prefix='<urn:review:agent> <http://xmlns.com/foaf/0.1/name> '
	local name_line literal
	if [[ "$format" != ntriples ]]; then
		run --separate-stderr sd_rapper -i "$format" -o ntriples - urn:review:agent <<< "$triples"
		[[ "$status" -eq 0 ]]
		[[ -z "$stderr" ]]
		triples="$output"
	fi
	[[ "$triples" != '<urn:injected> '* && "$triples" != *$'\n<urn:injected> '* ]]
	name_line="$(grep -F "$prefix" <<< "$triples")"
	[[ "$name_line" != *$'\n'* && "$name_line" == "$prefix"* ]]
	literal="${name_line#"$prefix"}"
	jq -e --arg expected "$expected" '. == $expected' <<< "${literal% .}" > /dev/null
}


@test "view agent preserves the entire signature as one RDF literal in every format" {
	local AGENT_ID=urn:review:agent SDAAS_SIGNATURE format
	for format in ntriples turtle rdfxml; do
		for SDAAS_SIGNATURE in 'ACME Community' 'ACME "Community"' 'ACME\Community' \
			$'ACME\tCommunity' $'ACME\nCommunity' \
			$'ACME" .\n<urn:injected> <urn:p> <urn:o> .\n<urn:tail> <urn:p> "end'; do
			run --separate-stderr sd view agent -o "$format"
			[[ "$status" -eq 0 ]]
			[[ -z "$stderr" ]]
			assert_signature_literal "$format" "$SDAAS_SIGNATURE"
		done
	done
}


@test "view ontology keeps signature text inside the agent literal" {
	local AGENT_ID=urn:review:agent SDAAS_ETC="$BATS_TEST_TMPDIR"
	local SDAAS_SIGNATURE=$'ACME" .\n<urn:injected> <urn:p> <urn:o> .\n<urn:tail> <urn:p> "end'
	printf '%s\n' '<urn:ontology> <urn:p> <urn:o> .' > "$SDAAS_ETC/ontology.ttl"

	run --separate-stderr sd view ontology
	[[ "$status" -eq 0 ]]
	[[ -z "$stderr" ]]
	[[ "$output" == *'<urn:ontology> <urn:p> <urn:o> .'* ]]
	assert_signature_literal ntriples "$SDAAS_SIGNATURE"
}


@test "view agent propagates encoder failure without RDF output" {
	jq() { return 27; }
	run --separate-stderr sd view agent
	[[ "$status" -eq 27 ]]
	[[ -z "$output" ]]
}


@test "view commands preserve caller variables and functions in the same shell" {
	run --separate-stderr bash -c '
		source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit 99
		sd_include view || exit 99
		var=KEEP_VAR command=KEEP_COMMAND file=KEEP_FILE
		get_triples() { printf "%s\n" ORIGINAL; }
		sd_view_config > "$BATS_TEST_TMPDIR/config" || exit "$?"
		sd_view_module view > "$BATS_TEST_TMPDIR/module" || exit "$?"
		sd_view_ontology > "$BATS_TEST_TMPDIR/ontology.out" || exit "$?"
		[[ "$var" == KEEP_VAR && "$command" == KEEP_COMMAND && "$file" == KEEP_FILE ]] || exit 98
		get_triples
	'
	[[ "$status" -eq 0 ]]
	[[ "$output" == ORIGINAL && -z "$stderr" ]]
}


@test "view version, agent, and ontology reject trailing operands" {
	local operation
	for operation in version agent ontology; do
		run --separate-stderr sd view "$operation" unexpected
		[[ "$status" -ne 0 ]]
		[[ -z "$output" && "$stderr" == *'[ERROR]'* && "$stderr" == *'extra parameters found'* ]]
		run --separate-stderr sd view "$operation" unexpected extra
		[[ "$status" -ne 0 ]]
		[[ -z "$output" && "$stderr" == *'[ERROR]'* && "$stderr" == *'extra parameters found'* ]]
	done

	run --separate-stderr sd view agent unexpected -o invalid
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *'extra parameters found'* ]]
	run --separate-stderr sd view agent -o invalid
	[[ "$status" -ne 0 ]]
	[[ -z "$output" && "$stderr" == *'[ERROR]'* && "$stderr" == *output_format* ]]
}
