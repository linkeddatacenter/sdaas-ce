#!/usr/bin/env bats
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###


@test "python and python3 are available on PATH" {
	run python --version
	[[ "$status" -eq 0 ]]
	[[ "$output" =~ ^Python\ 3\.[0-9]+\.[0-9]+$ ]]

	run python3 --version
	[[ "$status" -eq 0 ]]
	[[ "$output" == "$(python --version)" ]]
}


@test "python executes scripts and its standard library" {
	local script="$BATS_TEST_TMPDIR/hello.py"
	cat > "$script" <<'EOF'
#!/usr/bin/env python
import json
import sys

print(json.dumps({"argv": sys.argv[1:], "total": sum([1, 2, 3])}))
EOF
	chmod +x "$script"

	run "$script" "a b" c
	[[ "$status" -eq 0 ]]
	[[ "$output" == '{"argv": ["a b", "c"], "total": 6}' ]]
}


@test "python can create isolated environments" {
	local venv="$BATS_TEST_TMPDIR/python-venv"

	run python3 -m venv "$venv"
	[[ "$status" -eq 0 ]]

	run "$venv/bin/python" -c 'import sys; print(sys.prefix != sys.base_prefix)'
	[[ "$status" -eq 0 ]]
	[[ "$output" == "True" ]]

	run "$venv/bin/python" -m pip --version
	[[ "$status" -eq 0 ]]
	[[ "$output" == *"pip "* ]]
}


@test "uv is available on PATH with a managed Python" {
	run uv --version
	[[ "$status" -eq 0 ]]
	[[ "$output" =~ ^uv\ [0-9]+\.[0-9]+\.[0-9]+ ]]

	run uv python find
	[[ "$status" -eq 0 ]]
	[[ -x "$output" ]]

	run "$output" --version
	[[ "$status" -eq 0 ]]
	[[ "$output" == "$(python --version)" ]]
}


@test "uv creates isolated environments offline" {
	local venv="$BATS_TEST_TMPDIR/uv-venv"

	run uv venv --offline "$venv"
	[[ "$status" -eq 0 ]]

	run "$venv/bin/python" -c 'import sys; print(sys.prefix != sys.base_prefix)'
	[[ "$status" -eq 0 ]]
	[[ "$output" == "True" ]]

	run uv pip list --offline --python "$venv/bin/python"
	[[ "$status" -eq 0 ]]
}
