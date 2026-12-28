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
    sd store erase
}

@test "boot a CE store, learn local RDF, derive a fact and query its provenance" {
    local input="$BATS_TEST_TMPDIR/local data.ttl"
    echo '<urn:city> <urn:in> <urn:region> .' > "$input"

    sd kees boot
    sd kees is created
    sd learn file -D 'graph=urn:source activity_id=urn:import' "$input"
    sd kees now ingested
    sd kees is ingested

    sd learn rule -D 'activity_id=urn:derive agent_id=urn:reasoner' urn:derived <<'SPARQL'
        CONSTRUCT { ?region <urn:contains> ?city }
        WHERE { GRAPH <urn:source> { ?city <urn:in> ?region } }
SPARQL
    sd kees now reasoned
    sd kees is reasoned

    run sd sparql query -o boolean <<'SPARQL'
        PREFIX kees: <http://linkeddata.center/kees/v1#>
        PREFIX prov: <http://www.w3.org/ns/prov#>
        PREFIX sd: <http://www.w3.org/ns/sparql-service-description#>
        ASK {
            GRAPH <urn:source> {
                <urn:city> <urn:in> <urn:region> .
                ?input sd:name <urn:source> ; prov:wasGeneratedBy <urn:import> ;
                       <http://purl.org/dc/terms/source> ?path .
                FILTER (STRENDS(STR(?path), "/local%20data.ttl"))
            }
            GRAPH <urn:derived> {
                <urn:region> <urn:contains> <urn:city> .
                ?result sd:name <urn:derived> ; prov:wasGeneratedBy <urn:derive> .
                <urn:derive> a kees:Reasoning ; prov:wasAssociatedWith <urn:reasoner> .
            }
        }
SPARQL
    [[ "$status" == 0 && "$output" == true ]]
}
