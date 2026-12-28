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
    prefixes='PREFIX kees: <http://linkeddata.center/kees/v1#>
        PREFIX sd: <http://www.w3.org/ns/sparql-service-description#>
        PREFIX prov: <http://www.w3.org/ns/prov#>
        PREFIX dct: <http://purl.org/dc/terms/>'
    sd_include learn || return
    sd_driver_erase STORE
}

assert_ask() {
    run sd sparql query -o boolean <<< "$prefixes ASK { $2 }"
    [[ "$status" == 0 && "$output" == "$1" ]]
}

# Bind an ephemeral loopback port. A short HTTP body exercises a real curl
# failure after the parser has received a complete, valid Turtle statement.
start_rdf_server() {
    local ready="$BATS_TEST_TMPDIR/url" attempt
    python3 -u - > "$ready" 3>&- <<'PYTHON' &
from http.server import BaseHTTPRequestHandler, HTTPServer

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in ("/data[1-3].ttl?tag=a=b", "/short.ttl"):
            self.send_error(404)
            return
        body = b"@prefix ex: <urn:> .\nex:remote ex:p ex:o .\n"
        self.send_response(200)
        self.send_header("Content-Type", "text/turtle")
        self.send_header("Content-Length", str(len(body) + int(self.path == "/short.ttl")))
        self.end_headers()
        self.wfile.write(body)

with HTTPServer(("127.0.0.1", 0), Handler) as server:
    print(f"http://127.0.0.1:{server.server_port}")
    server.serve_forever()
PYTHON
    server_pid=$!
    for attempt in {1..100}; do
        if [[ -s "$ready" ]]; then
            read -r base_url < "$ready"
            return
        fi
        kill -0 "$server_pid" || return 1
        sleep 0.05
    done
    return 1
}

teardown() {
    if [[ -n "${server_pid-}" ]]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
}

@test "malformed Turtle preserves the original graph and a valid file replaces it with KEES provenance" {
    local input="$BATS_TEST_TMPDIR/two words.ttl"
    sd sparql graph -a PUT urn:test:replacement <<< '<urn:existing> <urn:p> <urn:o> .'
    printf '%s\n' '<urn:partial> <urn:p> <urn:o> .' 'this is malformed Turtle' > "$input"
    run sd learn file -D graph=urn:test:replacement "$input"
    [[ "$status" -ne 0 ]]
    assert_ask true 'GRAPH <urn:test:replacement> { <urn:existing> <urn:p> <urn:o> }'
    assert_ask false 'GRAPH <urn:test:replacement> { <urn:partial> ?p ?o }'
    assert_ask false 'GRAPH <urn:test:replacement> { ?s sd:name ?g }'

    echo '<urn:complete> <urn:p> <urn:o> .' > "$input"
    sd learn file -D 'graph=urn:test:replacement activity_id=urn:import agent_id=urn:reader' "$input"
    assert_ask false 'GRAPH <urn:test:replacement> { <urn:existing> ?p ?o }'
    assert_ask true "GRAPH <urn:test:replacement> {
        <urn:complete> <urn:p> <urn:o> .
        ?g a kees:FirstPartyData ; sd:name <urn:test:replacement> ;
           dct:source <file://localhost$BATS_TEST_TMPDIR/two%20words.ttl> ;
           prov:wasGeneratedBy <urn:import> .
        <urn:import> a kees:Learning ; prov:wasAssociatedWith <urn:reader> .
    }"
}

@test "rule appends a derived triple and records the reasoning activity in the same graph" {
    sd sparql graph -a PUT urn:facts <<< '<urn:city> <urn:in> <urn:region> .'
    sd learn rule -D 'activity_id=urn:derive agent_id=urn:agent' urn:facts <<'SPARQL'
        CONSTRUCT { ?region <urn:contains> ?city }
        WHERE { GRAPH <urn:facts> { ?city <urn:in> ?region } }
SPARQL
    assert_ask true 'GRAPH <urn:facts> {
        <urn:city> <urn:in> <urn:region> .
        <urn:region> <urn:contains> <urn:city> .
        ?g sd:name <urn:facts> ; prov:wasGeneratedBy <urn:derive> .
        <urn:derive> a kees:Reasoning ; prov:wasAssociatedWith <urn:agent> .
    }'
}

@test "resource fetches a single literal URL and records it as the graph and source" {
    start_rdf_server
    local url="$base_url/data[1-3].ttl?tag=a=b"
    sd learn resource -D 'activity_id=urn:download agent_id=urn:loader' "$url"
    assert_ask true "GRAPH <$url> {
        <urn:remote> <urn:p> <urn:o> .
        ?g a kees:ThirdPartyData ; sd:name <$url> ; dct:source <$url> ;
           prov:wasGeneratedBy <urn:download> .
        <urn:download> a kees:Learning ; prov:wasAssociatedWith <urn:loader> .
    }"
}

@test "a truncated HTTP response cannot replace a graph even when its Turtle is valid" {
    start_rdf_server
    sd sparql graph -a PUT urn:download <<< '<urn:existing> <urn:p> <urn:o> .'
    run sd learn resource -D graph=urn:download "$base_url/short.ttl"
    [[ "$status" == 1 && "$output" == *"$base_url/short.ttl"*urn:download* ]]
    assert_ask true 'GRAPH <urn:download> { <urn:existing> <urn:p> <urn:o> }'
    assert_ask false 'GRAPH <urn:download> { <urn:remote> ?p ?o }'
}
