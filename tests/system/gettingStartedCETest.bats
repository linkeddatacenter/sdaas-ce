#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###


function on_script_startup {
	export STORE="${SDAAS_TEST_STORE:-http://kb:8080/sdaas/sparql}"
	STORE_TYPE="w3c"
	SD_LOG_PRIORITY=3
	LECCO_URL="https://dbpedia.org/data/Lecco.ttl"
	# Expected size of the live Lecco dataset and of the SDaaS metadata.
	BOOT_TRIPLES=5
	LECCO_TRIPLES=1230
	LEARN_METADATA_TRIPLES=13
	ONTOLOGY_TRIPLES=145
	LECCO_GRAPH_TRIPLES=$((LECCO_TRIPLES + LEARN_METADATA_TRIPLES))
	TOTAL_TRIPLES=$((BOOT_TRIPLES + LECCO_GRAPH_TRIPLES + ONTOLOGY_TRIPLES))
	source "$SDAAS_INSTALL_DIR/core" NO_SPLASH
}

on_script_startup



@test "step1: boot the KEES store" {
	sd kees boot
	[[ "$?" -eq 0 ]]
	sd kees is created
	[[ "$?" -eq 0 ]]
	sd kees is stable
	[[ "$?" -eq 0 ]]
	[[ "$(sd driver size STORE)" -eq "$BOOT_TRIPLES" ]]
}

@test "step2: learn a remote resource" {
	sd learn resource \
		-D 'graph=urn:graph:0 activity_id=urn:lecco-import agent_id=urn:test' \
		"$LECCO_URL"
	[[ "$?" -eq 0 ]]
	[[ "$(sd driver size STORE)" -eq $((BOOT_TRIPLES + LECCO_GRAPH_TRIPLES)) ]]

	run sd sparql query -o boolean <<SPARQL
		PREFIX kees: <http://linkeddata.center/kees/v1#>
		PREFIX prov: <http://www.w3.org/ns/prov#>
		PREFIX sd: <http://www.w3.org/ns/sparql-service-description#>
		PREFIX dct: <http://purl.org/dc/terms/>
		ASK {
			GRAPH <urn:graph:0> {
				?graph a kees:ThirdPartyData ; sd:name <urn:graph:0> ;
					dct:source <$LECCO_URL> ; prov:wasGeneratedBy <urn:lecco-import> .
				<urn:lecco-import> a kees:Learning ; prov:wasAssociatedWith <urn:test> .
			}
		}
SPARQL
	[[ "$status" -eq 0 && "$output" == true ]]
}

@test "step3: load from resource" {
	function pipe_load {
		sd view ontology | sd sparql graph "urn:graph:1"
	}
	
	run pipe_load
	[[ "$status" -eq 0 ]]
	[[ "$(sd driver size STORE)" -eq "$TOTAL_TRIPLES" ]]
}


@test "step4: query" {
	function pipe_load {
		echo "SELECT ?g (COUNT(?s) AS ?subjects) WHERE { GRAPH ?g { ?s ?p ?o } } GROUP BY ?g ORDER BY ?g" | sd sparql query -o csv
	}

	run pipe_load
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "g,subjects" ]]
	[[ "$(sd driver size STORE)" -eq "$TOTAL_TRIPLES" ]]
	[[ "$output" == *"urn:graph:0,$LECCO_GRAPH_TRIPLES"* ]]
	[[ "$output" == *"urn:graph:1,$ONTOLOGY_TRIPLES"* ]]
}

@test "step5: query by streamed command" {
	function pipe_load {
		echo "SELECT DISTINCT ?class WHERE { ?s a ?class} LIMIT 10" | sd sparql query -o csv 
	}

	run pipe_load
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "class" ]]
	[[ "${#lines[@]}" -eq 11 ]]
}



