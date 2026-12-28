#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

bats_require_minimum_version 1.5.0

kees_fixture() {
    source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || return
    STORE=http://store.example/sparql
    ALT=https://alt.example/sparql
    STORE_TYPE=testdriver
    ALT_TYPE=testdriver
    SD_DEFAULT_CONTEXT=sid=STORE
    SD_ABORT_ON_FAIL=false
    SD_LOG_PRIORITY=3
    sd_include testdriver || return
    sd_include kees || return

    sd_testdriver_erase() {
        echo "erase $1" >> "$calls"
        return "${erase_rc:-0}"
    }
    sd_testdriver_update() {
        echo "update $1 ${!1}" >> "$calls"
        cat >> "$payload" || return
        return "${update_rc:-0}"
    }
    sd_testdriver_load() {
        cat >> "$payload" || return
        echo "load $1 $2 $3" >> "$calls"
    }
    sd_testdriver_query() {
        echo "query $1 $2" >> "$calls"
        cat >> "$payload" || return
        case "$2" in
            text/csv) printf 'date\n2026-01-02T03:04:05Z\n' ;;
            application/n-triples) echo '<urn:a> <urn:b> <urn:c> .' ;;
            application/sparql-results+json)
                if [[ -v response ]]; then
                    printf '%s' "$response"
                elif [[ -s "$slept" ]]; then
                    echo '{"head":{},"boolean":true}'
                else
                    printf '{"head":{},"boolean":%s}\n' "${fixture_answer:-true}"
                fi ;;
            *) return 90 ;;
        esac
        return "${query_rc:-0}"
    }
    sleep() {
        [[ ! -s "$slept" ]] || return 91
        echo "$1" >> "$slept"
    }
}

setup() {
    export calls="$BATS_TEST_TMPDIR/calls" payload="$BATS_TEST_TMPDIR/payload" slept="$BATS_TEST_TMPDIR/slept"
    export -f kees_fixture
    : > "$calls"
    : > "$payload"
    kees_fixture
}

reject_kees_input() {
    run --separate-stderr "$@" <<< '#'
    [[ "$status" -ne 0 && -z "$output" && ! -s "$calls" ]]
}

@test "a failed SPARQL dependency leaves KEES and Learn available for retry" {
    mkdir -p "$BATS_TEST_TMPDIR/modules"
    echo 'return 43' > "$BATS_TEST_TMPDIR/modules/sparql"
    # Changing HOME hides the mounted modules. Use this checkout as the
    # fallback so only SPARQL is overridden, even with an older CLI image.
    run env HOME="$BATS_TEST_TMPDIR" SDAAS_INSTALL_DIR="$BATS_TEST_DIRNAME/../../modules" bash -c '
        source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit
        sd_include learn && exit 90
        [[ $? == 43 && ! -v __module_learn && ! -v __module_kees && ! -v __module_sparql ]] || exit 91
        declare -F sd_kees_metadata && exit 92
        cp "$SDAAS_INSTALL_DIR/sparql" "$HOME/modules/sparql" || exit
        sd_include learn && sd kees metadata urn:g <<< "#"
    '
    [[ "$status" == 0 && "$output" == *'<urn:g> .'* ]]
}

@test "KEES and Learn includes leave EXIT and the original status alone" {
    run bash -c '
        source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || exit
        trap '\''echo "previous $?"'\'' EXIT
        before="$(trap -p EXIT)"
        sd_include learn && [[ "$(trap -p EXIT)" == "$before" ]] || exit 91
        exit 42
    '
    [[ "$status" == 42 && "$output" == 'previous 42' ]]
}

@test "KEES uses the last store selection and returns CSV dates without the header" {
    local SD_DEFAULT_CONTEXT="sid=ALT trust=0.5"
    local stage
    for stage in created ingested reasoned enriched published versioned; do
        : > "$calls"
        run sd kees date -s STORE -D sid=ALT "$stage"
        [[ "$status" == 0 && "$output" == 2026-01-02T03:04:05Z ]]
        [[ "$(cat "$calls")" == 'query ALT text/csv' ]]
    done
    : > "$calls"
    sd kees describe -D sid=BAD -s STORE
    sd kees invalidate -s BAD -D sid=ALT urn:activity
    sd kees now ingested
    [[ "$(cat "$calls")" == "query STORE application/n-triples
update ALT $ALT
update ALT $ALT" ]]
    grep -Fq 'prov:wasInvalidatedBy <urn:activity>' "$payload"
}

@test "now routes one write to ALT with its endpoint for both store flags" {
    local flag
    for flag in -s -D; do
        : > "$calls"
        : > "$payload"
        if [[ "$flag" == -s ]]; then
            sd kees now -s ALT reasoned
        else
            sd kees now -D sid=ALT reasoned
        fi
        [[ "$(cat "$calls")" == "update ALT $ALT" ]]
        grep -Fq "sd:endpoint <$ALT>" "$payload"
        grep -Fq 'kees:reasoned ?now' "$payload"
    done
}

@test "KEES rejects unsupported or executable context as data before any request" {
    local bad marker="$BATS_TEST_TMPDIR/marker" SD_DEFAULT_CONTEXT
    for bad in '' '   ' unknown=x graph 'sid=ALT; echo bad' 'sid=ALT$(: > "$marker")' \
        'sid=STORE bad=x' 'graph[$(: > "$marker")]=urn:x' $'sid=STORE\ntrust=1'; do
        SD_DEFAULT_CONTEXT=sid=STORE
        reject_kees_input sd kees metadata -D "$bad" urn:g
        reject_kees_input sd kees boot -D "$bad"
        reject_kees_input sd learn rule -D "$bad" urn:g
        SD_DEFAULT_CONTEXT="$bad"
        reject_kees_input sd kees now ingested
        reject_kees_input sd kees metadata urn:g
        [[ ! -e "$marker" ]]
    done
}

@test "invalid endpoints, operands, status names and IRIREFs produce no output or requests" {
    local bad key
    reject_kees_input sd kees now created
    reject_kees_input sd kees is missing
    reject_kees_input sd kees date missing
    reject_kees_input sd kees boot -s MISSING
    reject_kees_input sd kees unlock -D sid=bad_name
    reject_kees_input sd kees invalidate ''
    reject_kees_input sd kees lock -a ftp://example.com
    reject_kees_input sd kees metadata -D activity_id=file:///x urn:g
    for bad in '' 'bad>' 'bad<' 'bad"' 'bad{' 'bad}' 'bad|' 'bad^' 'bad\path' 'bad`' 'bad space' $'bad\t' $'bad\001'; do
        ALT="http:$bad"
        reject_kees_input sd kees boot -s ALT
        reject_kees_input sd kees metadata -D sid=ALT urn:g
        reject_kees_input sd kees invalidate "urn:$bad"
        reject_kees_input sd kees lock -a "urn:$bad"
        reject_kees_input sd kees metadata "urn:$bad"
        for key in agent_id activity_id activity_type source graph_type; do
            reject_kees_input sd kees metadata -D "$key=urn:$bad" urn:g
        done
    done
}

@test "boot stops at the failing lookup, erase or initialization and returns its status" {
    local response='{"head":{"vars":["agent"]},"results":{"bindings":[]}}'
    local query_rc=37 erase_rc=38 update_rc=39
    local expected='query ALT application/sparql-results+json'
    run --separate-stderr sd kees boot -D sid=ALT
    [[ "$status" == 37 && -z "$output" && "$(cat "$calls")" == "$expected" ]]

    : > "$calls"
    query_rc=0
    expected+=$'\nerase ALT'
    run --separate-stderr sd kees boot -s ALT
    [[ "$status" == 38 && -z "$output" && "$(cat "$calls")" == "$expected" ]]

    : > "$calls"
    erase_rc=0
    expected+=$'\n'"update ALT $ALT"
    run --separate-stderr sd kees boot -s ALT
    [[ "$status" == 39 && -z "$output" && "$stderr" == *'initialization failed'* ]]
    [[ "$(cat "$calls")" == "$expected" ]]
    [[ "$(cat "$payload")" != *'kees:isLockedBy <'* ]]
}

@test "boot rejects malformed, ambiguous and non-IRI lock responses before erase" {
    local response
    for response in '' 'invalid' '{}' '{"head":{"vars":["agent"]},"results":{}}' \
        '{"head":{"vars":["agent"]},"boolean":false,"results":{"bindings":[]}}' \
        '{"head":{"vars":["agent"]},"results":{"bindings":[{}]}}' \
        '{"head":{"vars":["agent"]},"results":{"bindings":[{"agent":{"type":"uri","value":"urn:a"}},{"agent":{"type":"uri","value":"urn:b"}}]}}' \
        '{"head":{"vars":["agent"]},"results":{"bindings":[{"agent":{"type":"literal","value":"urn:a"}}]}}' \
        '{"head":{"vars":["agent"]},"results":{"bindings":[{"agent":{"type":"uri","value":"urn:a>"}}]}}' \
        '{"head":{"vars":["agent"]},"results":{"bindings":[{"agent":{"type":"uri","value":"urn:a\n"}}]}}'; do
        : > "$calls"
        run --separate-stderr sd kees boot
        [[ "$status" -ne 0 && -z "$output" && "$(cat "$calls")" == 'query STORE application/sparql-results+json' ]]
    done
}

@test "boot restores exactly one inherited owner in the initialization without adopting it" {
    local response='{"head":{"vars":["agent"]},"results":{"bindings":[{"agent":{"type":"uri","value":"https://agent.example/id?a=1,b=2"}}]}}'
    sd kees boot -s ALT
    [[ "$(cat "$calls")" == "query ALT application/sparql-results+json
erase ALT
update ALT $ALT" ]]
    grep -Fq 'kees:isLockedBy <https://agent.example/id?a=1,b=2>' "$payload"
    [[ "${#_SD_KEES_LOCKS[@]}" == 0 ]]
}

@test "lock stops immediately on failed update, failed ASK or malformed ASK" {
    local update_rc=37 query_rc=38 response='{"head":{},"boolean":false}'
    run sd kees lock
    [[ "$status" == 37 && "$(cat "$calls")" == "update STORE $STORE" && ! -s "$slept" ]]
    : > "$calls"
    update_rc=0
    run sd kees lock
    [[ "$status" == 38 && ! -s "$slept" ]]
    [[ "$(cat "$calls")" == "update STORE $STORE
query STORE application/sparql-results+json" ]]
    query_rc=0
    for response in '' 'broken' '{}' '{"head":{},"boolean":"false"}' '{"head":{},"results":{"bindings":[]}}' \
        '{"head":{},"boolean":false,"results":{"bindings":[]}}'; do
        run sd kees lock
        [[ "$status" -ne 0 && ! -s "$slept" ]]
    done
}

@test "lock retries only false ASK and uses the selected owner for insert, ASK and cleanup" {
    run bash -ec '
        kees_fixture
        fixture_answer=false
        sd kees lock -s ALT -D agent=urn:unused -a urn:requested
    '
    [[ "$status" == 0 ]]
    [[ "$(cat "$slept")" =~ ^([5-9]|1[0-5])$ ]]
    [[ "$(cat "$calls")" == "update ALT $ALT
query ALT application/sparql-results+json
update ALT $ALT
query ALT application/sparql-results+json
update KEESTARGET $ALT" ]]
    [[ "$(grep -c 'kees:isLockedBy <urn:requested>' "$payload")" == 6 ]]
    grep -Fq 'DELETE { ?kb kees:isLockedBy <urn:requested> }' "$payload"
}

@test "cleanup survives reload and rebinding, preserves EXIT status and removes only MAIN" {
    run bash -ec '
        trap '\''echo "previous $?"'\'' EXIT
        kees_fixture
        MAIN=http://main.example
        MAIN_TYPE=testdriver
        MAINBACKUP=http://backup.example
        MAINBACKUP_TYPE=testdriver
        sd kees lock -s MAIN -a urn:main
        sd kees lock -s MAINBACKUP -a urn:backup
        sd_include -f kees
        sd kees unlock -s MAIN
        MAINBACKUP=http://changed.example
        MAINBACKUP_TYPE=missing
        SD_DEFAULT_CONTEXT=bad
        exit 42
    '
    [[ "$status" == 42 && "$output" == 'previous 42' ]]
    [[ "$(grep '^update KEESTARGET' "$calls")" == 'update KEESTARGET http://backup.example' ]]
    grep -Fq 'DELETE { ?kb kees:isLockedBy <urn:backup> }' "$payload"
    grep -Fq 'sd:endpoint <http://backup.example> ; kees:isLockedBy <urn:backup>' "$payload"
}

@test "a repeated acquisition and a failed manual unlock leave one pending cleanup" {
    run bash -ec '
        kees_fixture
        sd kees lock -a urn:same
        sd kees lock -a urn:same
        update_rc=39 sd kees unlock && exit 92
        exit 0
    '
    [[ "$status" == 0 ]]
    [[ "$(grep -c 'DELETE { ?kb kees:isLockedBy <urn:same> }' "$payload")" == 1 ]]
}

@test "metadata accepts known types, schemes, trust values and timestamps" {
    local value
    for value in Booting Learning Reasoning Enriching Publishing Deduction Abduction http://example.org/t https://example.org/t urn:t; do
        sd kees metadata -D "activity_type=$value" urn:g <<< '#' >/dev/null
    done
    for value in Axiom FirstPartyData SecondPartyData ThirdPartyData https://example.org/g urn:g; do
        sd kees metadata -D "graph_type=$value" file:///g <<< '#' >/dev/null
    done
    for value in 0.1 0.001 1 1.000; do
        sd kees metadata -D "trust=$value" ftp://example.org/g <<< '#' >/dev/null
    done
    for value in 1.1 0 a 0.a 2; do
        reject_kees_input sd kees metadata -D "trust=$value" urn:g
    done
    reject_kees_input sd kees metadata -D activity_type=Bad urn:g
    reject_kees_input sd kees metadata -D graph_type=Bad urn:g
    reject_kees_input sd kees metadata -D started_at=bad urn:g
    for value in 2024-03-19T11:13:37 2024-03-19T11:13:37Z 2024-03-19T11:13:37.999-03:00; do
        run sd kees metadata -D "started_at=$value" urn:g <<< '#'
        [[ "$status" == 0 && "$output" == *"startedAtTime> \"$value\""* ]]
    done
}

@test "metadata honors bundles, repeated overrides, graph operand and source fallback" {
    local SD_DEFAULT_CONTEXT='sid=ALT trust=0.1 graph=urn:unused'
    local source_uri='https://example.org/r?a=b&c=d'
    run sd kees metadata -D "source=$source_uri graph=urn:ignored trust=0.2" \
        -D 'graph_type=SecondPartyData trust=0.3 agent_id=urn:person' urn:test:graph <<< '#'
    [[ "$status" == 0 && "${lines[0]}" == '#' ]]
    [[ "${lines[1]}" == '<urn:graph:bb4dc3f478f1f20bf13442ce8169d171> '*'#SecondPartyData> .' ]]
    [[ "$output" == *'#name> <urn:test:graph> .'* && "$output" == *"source> <$source_uri> ."* ]]
    [[ "$output" == *'#value> "0.3"'* && "$output" == *'#wasAssociatedWith> <urn:person> .'* ]]
    run sd kees metadata -D "graph= source=$source_uri" <<< '#'
    [[ "$status" == 0 && "$output" == *"#name> <$source_uri> ."* ]]
}

@test "metadata keeps empty input empty and normalizes only the missing final newline" {
    local triple='<urn:x> <urn:y> <urn:z> .' data="$BATS_TEST_TMPDIR/input"
    local parsed expected
    run sd kees metadata urn:g </dev/null
    [[ "$status" == 0 && -z "$output" ]]
    sd_now() { echo 2026-01-02T03:04:05.123Z; }
    sd_uuid() { echo urn:quality; }
    printf '%s\n' "$triple" > "$data"
    run sd kees metadata -D 'activity_id=urn:activity' urn:g < "$data"
    [[ "$status" == 0 && "${lines[0]}" == "$triple" && "${#lines[@]}" == 13 ]]
    expected="$(rapper -q -i ntriples -o ntriples - urn:base <<< "$output")"
    printf '%s' "$triple" > "$data"
    run sd kees metadata -D 'activity_id=urn:activity' urn:g < "$data"
    [[ "$status" == 0 && "${lines[0]}" == "$triple" ]]
    parsed="$(rapper -q -i ntriples -o ntriples - urn:base <<< "$output")"
    [[ "$parsed" == "$expected" && "$parsed" == *'<urn:quality>'* ]]
    printf '  # keep spaces  \n%s' "$triple" > "$data"
    run sd kees metadata urn:g < "$data"
    [[ "$status" == 0 && "${lines[0]}" == '  # keep spaces  ' && "${lines[1]}" == "$triple" ]]
}

@test "metadata generates one UTC end and modified instant and propagates helper failures before output" {
    local ended modified
    run sd kees metadata -D started_at=2024-03-19T11:13:37Z urn:g <<< '#'
    [[ "$status" == 0 ]]
    ended="$(awk -F '"' '/#endedAtTime>/ {print $2}' <<< "$output")"
    modified="$(awk -F '"' '/terms\/modified>/ {print $2}' <<< "$output")"
    [[ "$ended" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$ ]]
    [[ "$ended" == "$modified" ]]

    sd_now() { return 36; }
    reject_kees_input sd kees boot
    reject_kees_input sd kees metadata urn:g
    reject_kees_input sd kees metadata -D started_at=2024-03-19T11:13:37Z urn:g
    sd_now() { echo 2026-01-02T03:04:05.123Z; }
    sd_uuid() { return 37; }
    reject_kees_input sd kees invalidate
    reject_kees_input sd kees metadata urn:g
    reject_kees_input sd kees metadata -D activity_id=urn:a urn:g
}

@test "Learn passes the selected store and literal metadata values to KEES and SPARQL" {
    local SD_DEFAULT_CONTEXT='sid=STORE trust=0.2 graph=urn:unused'
    sd learn rule -D 'sid=ALT activity_id=urn:job agent_id=urn:person' \
        -D 'trust=0.3 source=https://example.org/?x=y' 'urn:g=a' <<< 'CONSTRUCT {} WHERE {}'
    [[ "$(cat "$calls")" == 'query ALT application/n-triples
load ALT urn:g=a POST' ]]
    grep -Fq '#name> <urn:g=a> .' "$payload"
    grep -Fq 'source> <https://example.org/?x=y> .' "$payload"
    grep -Fq '#value> "0.3"' "$payload"
    grep -Fq '<urn:job> <http://www.w3.org/ns/prov#wasAssociatedWith> <urn:person> .' "$payload"
    : > "$calls"
    reject_kees_input sd learn rule -D 'activity_id=urn:bad>' urn:g
    reject_kees_input sd learn rule -D 'agent_id=urn:bad>' urn:g
    reject_kees_input sd learn resource -D 'graph=urn:bad>' https://example.org/
}

@test "Learn resource preserves the KEES store, graph, source and agent" {
    local SD_DEFAULT_CONTEXT='sid=STORE trust=0.2'
    sd_curl_rdf() { echo '<urn:a> <urn:b> <urn:c> .'; }
    sd_rapper() { cat; }
    sd learn resource -s ALT -D 'graph=urn:graph activity_id=urn:job agent_id=urn:person' \
        'https://data.example/dump.ttl?part=1'
    [[ "$(cat "$calls")" == 'load ALT urn:graph PUT' ]]
    grep -Fq 'source> <https://data.example/dump.ttl?part=1> .' "$payload"
    grep -Fq '<urn:job> <http://www.w3.org/ns/prov#wasAssociatedWith> <urn:person> .' "$payload"
}
