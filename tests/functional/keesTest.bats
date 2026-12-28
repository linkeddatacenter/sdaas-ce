#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

setup() {
    source "$SDAAS_INSTALL_DIR/core" NO_SPLASH || return
    export STORE="${SDAAS_TEST_STORE:-http://kb:8080/sdaas/sparql}"
    STORE_TYPE=w3c
    SD_DEFAULT_CONTEXT=sid=STORE
    SD_LOG_PRIORITY=3
    # A fragment provides a distinct endpoint IRI without changing the HTTP target.
    ALT="${SDAAS_TEST_ALT_STORE:-${STORE}#sdaas-alt}"
    ALT_TYPE=w3c
    prefixes='PREFIX kees: <http://linkeddata.center/kees/v1#>
        PREFIX sd: <http://www.w3.org/ns/sparql-service-description#>
        PREFIX prov: <http://www.w3.org/ns/prov#>
        PREFIX dct: <http://purl.org/dc/terms/>
        PREFIX xsd: <http://www.w3.org/2001/XMLSchema#>'
    sd_include kees || return
    sd_driver_erase STORE
}

assert_ask() {
    run sd sparql query -o boolean <<< "$prefixes ASK { $2 }"
    [[ "$status" == 0 && "$output" == "$1" ]]
}

assert_kees_status() {
    local expected="$1"
    shift
    run sd kees is "$@"
    [[ "$status" == "$expected" && -z "$output" ]]
}

assert_owners() {
    run sd sparql list <<< "$prefixes
        SELECT ?agent WHERE {
            [] a kees:KnowledgeGraph ; sd:endpoint <$STORE> ; kees:isLockedBy ?agent
        } ORDER BY ?agent"
    [[ "$status" == 0 && "$output" == "$1" ]]
}

assert_boot_metadata() {
    assert_ask true "
        ?kb a kees:KnowledgeGraph ; sd:endpoint <$STORE> ;
            sd:feature kees:Status, kees:Locking ; dct:created ?date .
        FILTER (datatype(?date) = xsd:dateTime)"
    run sd kees date created
    [[ "$status" == 0 && "${#lines[@]}" == 1 && "$output" == *T*Z ]]
}

@test "boot initializes an unlocked store and erases both default and named graph data" {
    assert_kees_status 0 empty
    assert_kees_status 1 created
    sd sparql update <<< 'INSERT DATA {
        <urn:before> <urn:p> <urn:default> .
        GRAPH <urn:g> { <urn:before> <urn:p> <urn:named> }
    }'
    sd kees boot
    assert_boot_metadata
    assert_ask false '<urn:before> <urn:p> ?o'
    assert_ask false 'GRAPH <urn:g> { ?s ?p ?o }'
    assert_kees_status 1 empty
    assert_kees_status 1 locked
    assert_owners ''
}

@test "boot restores another owner's lock without releasing it when the boot shell exits" {
    sd sparql update <<< "$prefixes INSERT DATA {
        <urn:old> a kees:KnowledgeGraph ; sd:endpoint <$STORE> ; kees:isLockedBy <urn:other> .
        <urn:seed> <urn:p> <urn:old> .
    }"
    run bash -ec 'source "$SDAAS_INSTALL_DIR/core" NO_SPLASH; sd kees boot'
    [[ "$status" == 0 ]]
    assert_boot_metadata
    assert_ask false '<urn:seed> <urn:p> <urn:old>'
    assert_owners urn:other
    assert_kees_status 0 locked
    sd kees unlock
    assert_kees_status 1 locked
    assert_owners ''
}

@test "boot refuses conflicting lock owners and preserves the store" {
    sd sparql update <<< "$prefixes INSERT DATA {
        <urn:old> a kees:KnowledgeGraph ; sd:endpoint <$STORE> ; kees:isLockedBy <urn:a>, <urn:b> .
        <urn:seed> <urn:p> <urn:old> .
    }"
    run sd kees boot
    [[ "$status" -ne 0 ]]
    assert_owners $'urn:a\nurn:b'
    assert_ask true '<urn:seed> <urn:p> <urn:old>'
}

@test "custom acquisitions are idempotent and EXIT releases the original target after rebinding" {
    run bash -ec '
        source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
        sd kees lock -a urn:requested
        sd kees lock -a urn:requested
        sd sparql list <<< "SELECT ?agent { [] <http://linkeddata.center/kees/v1#isLockedBy> ?agent }"
        STORE=http://changed.example/
        STORE_TYPE=missing
        exit 42
    '
    [[ "$status" == 42 && "$output" == urn:requested ]]
    assert_owners ''
}

@test "a competing writer backs off without replacing or releasing the first owner" {
    sd sparql update <<< "$prefixes INSERT DATA {
        <urn:kb> a kees:KnowledgeGraph ; sd:endpoint <$STORE> ; kees:isLockedBy <urn:first> .
    }"
    run bash -ec '
        source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
        sleep() { return 77; }
        sd kees lock -a urn:second
    '
    [[ "$status" == 77 ]]
    assert_owners urn:first
}

@test "automatic cleanup preserves a replacement owner and an unrelated endpoint" {
    run bash -ec '
        source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
        sd kees lock -a urn:original
        sd sparql update <<< "$1
            DELETE { ?kb kees:isLockedBy <urn:original> }
            INSERT {
                ?kb kees:isLockedBy <urn:replacement> .
                <urn:alt> a kees:KnowledgeGraph ; sd:endpoint <$2> ; kees:isLockedBy <urn:original> .
            } WHERE { ?kb kees:isLockedBy <urn:original> }"
    ' _ "$prefixes" "$ALT"
    [[ "$status" == 0 ]]
    assert_owners urn:replacement
    assert_ask true "<urn:alt> sd:endpoint <$ALT> ; kees:isLockedBy <urn:original>"
}

@test "created and invalid follow only the selected endpoint" {
    sd kees boot
    assert_kees_status 0 created
    assert_kees_status 1 invalid
    assert_kees_status 1 -s ALT created
    assert_kees_status 1 -s ALT invalid
    sd sparql update <<< "$prefixes INSERT DATA {
        <urn:alt> a kees:KnowledgeGraph ; sd:endpoint <$ALT> ; dct:created \"2024-01-01T00:00:00Z\"^^xsd:dateTime .
    }"
    assert_kees_status 0 -s ALT created
    sd kees invalidate -s ALT urn:alt-invalidation
    assert_kees_status 0 -s ALT invalid
    assert_kees_status 1 -s ALT created
    assert_kees_status 0 created
    assert_kees_status 1 invalid
    sd kees invalidate urn:target-invalidation
    assert_kees_status 0 invalid
    assert_kees_status 1 created
    assert_kees_status 1 stable
    assert_ask true "
        ?kb sd:endpoint <$STORE> ; prov:wasInvalidatedBy <urn:target-invalidation> .
        <urn:target-invalidation> a prov:Activity .
        <urn:alt> prov:wasInvalidatedBy <urn:alt-invalidation>"
}

@test "stable distinguishes no activities, a running activity and a completed activity" {
    sd kees boot
    assert_kees_status 0 stable
    sd activity start urn:work
    assert_kees_status 1 stable
    sd activity end urn:work
    assert_kees_status 0 stable
}

@test "each completion stage needs its own recorded timestamp on a valid graph" {
    local stage
    sd kees boot
    for stage in ingested reasoned enriched published versioned; do
        assert_kees_status 1 "$stage"
        sd kees now "$stage"
        assert_kees_status 0 "$stage"
        run sd kees date "$stage"
        [[ "$status" == 0 && "${#lines[@]}" == 1 && "$output" == *T* ]]
        assert_ask true "?kb sd:endpoint <$STORE> ; kees:$stage ?date . FILTER(datatype(?date) = xsd:dateTime)"
    done
    sd kees invalidate urn:end
    assert_kees_status 1 reasoned
}

@test "metadata describes the payload, activity, agent, source and quality using linked RDF terms" {
    sd kees metadata -D 'graph_type=SecondPartyData source=urn:test:source trust=0.3' \
        -D 'activity_id=urn:job agent_id=urn:person started_at=2024-03-19T11:13:37Z' urn:test:graph \
        <<< '<urn:a> <urn:b> <urn:c> .' | sd sparql graph urn:test:graph
    assert_ask true '
        GRAPH <urn:test:graph> {
            <urn:a> <urn:b> <urn:c> .
            <urn:graph:bb4dc3f478f1f20bf13442ce8169d171> a kees:SecondPartyData ;
                sd:name <urn:test:graph> ; prov:wasGeneratedBy <urn:job> ;
                dct:source <urn:test:source> ; dct:modified ?ended ;
                <http://www.w3.org/ns/dqv#hasQualityMeasurement> ?quality .
            ?quality <http://www.w3.org/ns/dqv#value> "0.3"^^xsd:decimal ;
                <http://www.w3.org/ns/dqv#isMeasurementOf> kees:trustLevel ;
                prov:wasGeneratedBy <urn:job> .
            <urn:job> a kees:Learning ; prov:startedAtTime "2024-03-19T11:13:37Z"^^xsd:dateTime ;
                prov:endedAtTime ?ended ; prov:wasAssociatedWith <urn:person> .
            FILTER (datatype(?ended) = xsd:dateTime)
        }'
}
