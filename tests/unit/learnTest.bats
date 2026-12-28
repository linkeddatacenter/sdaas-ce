#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

bats_require_minimum_version 1.5.0

setup() {
    source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || return
    STORE=http://store.example/sparql
    ALT=https://alt.example/sparql
    STORE_TYPE=testdriver
    ALT_TYPE=testdriver
    SD_DEFAULT_CONTEXT=sid=STORE
    SD_ABORT_ON_FAIL=false
    SD_LOG_PRIORITY=3
    sd_include learn || return
    sd_include testdriver || return

    export TMPDIR="$BATS_TEST_TMPDIR/staging area"
    mkdir "$TMPDIR"
    rdf="$BATS_TEST_TMPDIR/input.ttl"
    url='https://data.example/dump.ttl'
    echo '<urn:s> <urn:p> <urn:o> .' > "$rdf"
    calls="$BATS_TEST_TMPDIR/calls"
    loads="$BATS_TEST_TMPDIR/loads"
    payload="$BATS_TEST_TMPDIR/payload"

    # Each stage can produce a valid record and then report a late error.
    sd_testdriver_query() {
        echo "query $1 $2" >> "$calls"
        cat > "$BATS_TEST_TMPDIR/query" || return
        cat "$rdf" || return
        return "${query_rc:-0}"
    }
    sd_curl_rdf() {
        printf 'fetch %s\n' "$@" >> "$calls"
        cat "$rdf" || return
        return "${fetch_rc:-0}"
    }
    sd_rapper() {
        if [[ "$2" == - ]]; then
            echo "base $3" >> "$calls"
            cat || return
        else
            echo "file $2" >> "$calls"
            cat "$2" || return
        fi
        return "${parser_rc:-0}"
    }
    sd_testdriver_load() {
        echo "$1 $2 $3" >> "$loads"
        cat > "$payload" || return
        return "${load_rc:-0}"
    }
}

teardown() {
    [[ -z "$(ls -A "$TMPDIR")" ]]
}

assert_no_load() {
    local expected="$1"
    shift
    run --separate-stderr sd learn "$@" <<< 'CONSTRUCT {} WHERE {}'
    [[ "$status" == "$expected" && ! -e "$loads" ]]
}

reject_before_io() {
    assert_no_load "$@"
    [[ ! -e "$calls" ]]
}

@test "CE Learn exposes only rule, file and resource" {
    [[ "$(compgen -A function sd_learn_)" == $'sd_learn_file\nsd_learn_resource\nsd_learn_rule' ]]
}

@test "a failed KEES include leaves Learn uncached and a corrected override can be retried" {
    mkdir "$BATS_TEST_TMPDIR/modules"
    echo 'return 43' > "$BATS_TEST_TMPDIR/modules/kees"
    run env HOME="$BATS_TEST_TMPDIR" SDAAS_INSTALL_DIR="$BATS_TEST_DIRNAME/../../modules" bash -c '
        source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit
        sd_include learn && exit 90
        [[ $? == 43 && ! -v __module_learn && ! -v __module_kees ]] || exit 91
        declare -F sd_learn_file && exit 92
        cp "$SDAAS_INSTALL_DIR/kees" "$HOME/modules/kees" || exit
        sd_include learn && declare -F sd_learn_file sd_kees_metadata
    '
    [[ "$status" == 0 && "$output" == $'sd_learn_file\nsd_kees_metadata' ]]
}

@test "the CLI preserves a failing Learn command's status" {
    run sdaas -c 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH && sd learn file "$1"' _ "$BATS_TEST_TMPDIR/missing"
    [[ "$status" == 5 && "$output" == *missing* ]]
}

@test "a failed query with partial output cannot reach the graph loader" {
    local query_rc=31
    assert_no_load 31 rule -a PUT urn:target
    [[ "$(cat "$calls")" == 'query STORE application/n-triples' ]]
}

@test "a failed download or parser cannot submit partial RDF" {
    local fetch_rc=22 parser_rc=0
    assert_no_load 1 resource "$url"
    grep -Fxq "base $url" "$calls"
    fetch_rc=0
    parser_rc=32
    assert_no_load 1 resource "$url"
    assert_no_load 32 file "$rdf"
    grep -Fxq "file $rdf" "$calls"
}

@test "a failed metadata filter cannot submit partial RDF" {
    sd_kees_metadata() { cat; return 33; }
    assert_no_load 33 file -a POST "$rdf"
    assert_no_load 33 rule urn:target
    assert_no_load 1 resource "$url"
}

@test "empty streams are successful and skip the graph loader for every producer" {
    : > "$rdf"
    assert_no_load 0 file "$rdf"
    assert_no_load 0 rule urn:target
    assert_no_load 0 resource "$url"
}

@test "a staging failure prevents producer and store requests" {
    with_missing_tmpdir() { TMPDIR="$TMPDIR/missing" sd learn rule urn:g; }
    run with_missing_tmpdir
    [[ "$status" -ne 0 && ! -e "$calls" && ! -e "$loads" ]]
}

@test "the staging file is private and a TERM leaves the caller's EXIT handler intact" {
    run bash -c '
        source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit
        STORE_TYPE=testdriver
        sd_include testdriver || exit
        trap '\''echo "caller $?"'\'' EXIT
        before="$(trap -p EXIT)"
        sd_testdriver_load() {
            stat -Lc "%a" /dev/stdin
            kill -TERM "$BASHPID"
        }
        sd learn file "$1"
        rc=$?
        [[ "$(trap -p EXIT)" == "$before" ]] || exit 91
        exit "$rc"
    ' _ "$rdf"
    [[ "$status" == 143 && "$output" == 600* && "$output" == *'caller 143' ]]
}

@test "failed writes keep public statuses and identify the source, graph and store" {
    local load_rc=35
    run --separate-stderr sd learn file -s ALT -D graph=urn:target "$rdf"
    [[ "$status" == 35 && "$stderr" == *"$rdf"*'urn:target'*ALT* ]]
    run --separate-stderr sd learn rule urn:derived <<< 'CONSTRUCT {} WHERE {}'
    [[ "$status" == 35 && "$stderr" == *stdin*urn:derived*STORE* ]]
    run --separate-stderr sd learn resource -D graph=urn:target "$url"
    [[ "$status" == 1 && "$stderr" == *"$url"*urn:target*STORE* ]]
    [[ "$(cat "$loads")" == $'ALT urn:target PUT\nSTORE urn:derived POST\nSTORE urn:target PUT' ]]
}

@test "rule generates a graph for POST and honors explicit PUT and the graph operand" {
    sd_uuid() { echo urn:generated; }
    sd learn rule <<< 'CONSTRUCT {} WHERE {}'
    [[ "$(cat "$BATS_TEST_TMPDIR/query")" == 'CONSTRUCT {} WHERE {}' ]]
    grep -Fq '#name> <urn:generated> .' "$payload"
    grep -Fq '#Reasoning> .' "$payload"
    sd learn rule -s ALT -a PUT -D graph=urn:old urn:new <<< 'CONSTRUCT {} WHERE {}'
    [[ "$(cat "$loads")" == $'STORE urn:generated POST\nALT urn:new PUT' ]]
    grep -Fq '#name> <urn:new> .' "$payload"
}

@test "file passes a resolved path to the parser and uses a percent-encoded file IRI" {
    local path="$BATS_TEST_TMPDIR/two words#%.ttl"
    local iri="file://localhost$BATS_TEST_TMPDIR/two%20words%23%25.ttl"
    cp "$rdf" "$path"
    sd learn file "$BATS_TEST_TMPDIR/./two words#%.ttl"
    [[ "$(cat "$calls")" == "file $path" ]]
    [[ "$(cat "$loads")" == "STORE $iri PUT" ]]
    grep -Fq "#name> <$iri> ." "$payload"
    grep -Fq "source> <$iri> ." "$payload"
    grep -Fq '#FirstPartyData> .' "$payload"
    grep -Fxq '<urn:s> <urn:p> <urn:o> .' "$payload"
}

@test "ordinary file IRIs are stable and an explicit graph does not replace the source" {
    sd learn file "$rdf"
    sd learn file -a POST -D graph=urn:target "$rdf"
    [[ "$(cat "$loads")" == "STORE file://localhost$rdf PUT
STORE urn:target POST" ]]
    grep -Fq '#name> <urn:target> .' "$payload"
    grep -Fq "source> <file://localhost$rdf> ." "$payload"
}

@test "a trailing newline in the filename is preserved for the parser and encoded in the graph" {
    local path="$rdf"$'\n'
    echo '<urn:other> <urn:p> <urn:o> .' > "$path"
    sd learn file "$path"
    [[ "$(cat "$loads")" == "STORE file://localhost$rdf%0A PUT" ]]
    grep -Fxq '<urn:other> <urn:p> <urn:o> .' "$payload"
}

@test "resource accepts one literal URL from context and forwards metadata and the last store" {
    local url='https://data.example/part[1-3],b.ttl?x=a=b'
    local SD_DEFAULT_CONTEXT="sid=ALT source=$url trust=0.1"
    sd learn resource -s STORE -D sid=ALT -a POST -D 'graph_type=Axiom trust=0.4' \
        -D 'activity_type=Enriching activity_id=urn:job agent_id=urn:agent=x started_at=2026-01-02T03:04:05Z'
    grep -Fxq 'fetch --globoff' "$calls"
    grep -Fxq "fetch $url" "$calls"
    grep -Fxq "base $url" "$calls"
    [[ "$(cat "$loads")" == "ALT $url POST" ]]
    grep -Fq "source> <$url> ." "$payload"
    grep -Fq "#name> <$url> ." "$payload"
    grep -Fq '#Axiom> .' "$payload"
    grep -Fq '#value> "0.4"' "$payload"
    grep -Fq '<urn:job> <http://www.w3.org/ns/prov#wasAssociatedWith> <urn:agent=x> .' "$payload"
    grep -Fq '<urn:job> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://linkeddata.center/kees/v1#Enriching> .' "$payload"
    grep -Fq '#startedAtTime> "2026-01-02T03:04:05Z"' "$payload"
}

@test "missing operands are distinct from an unreadable or unresolved file" {
    reject_before_io 3 file
    reject_before_io 3 file ''
    reject_before_io 3 resource
    reject_before_io 5 file "$BATS_TEST_TMPDIR/missing"
    reject_before_io 5 file "$BATS_TEST_TMPDIR"
    readlink() { return 1; }
    reject_before_io 5 file "$rdf"
}

@test "invalid context, options and IRIREFs fail before a producer starts" {
    reject_before_io 1 rule -s invalid_store
    reject_before_io 1 resource -s MISSING "$url"
    reject_before_io 1 file -D 'unknown=value' "$rdf"
    reject_before_io 1 resource "$url" extra
    reject_before_io 4 rule -a DELETE urn:new
    reject_before_io 2 file -D 'graph=urn:bad>' "$rdf"
    reject_before_io 3 resource -D graph=urn:g 'https://data.example/bad path'
    reject_before_io 10 resource -D 'agent_id=urn:bad<' "$url"
    reject_before_io 2 rule 'urn:bad>'
}

@test "UUID and clock failures during preparation stop all I/O" {
    sd_uuid() { return 36; }
    reject_before_io 36 rule
    reject_before_io 36 file "$rdf"
    sd_now() { return 37; }
    reject_before_io 37 resource -D activity_id=urn:job "$url"
}
