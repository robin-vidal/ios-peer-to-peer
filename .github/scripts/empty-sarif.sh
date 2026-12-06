#!/bin/sh
set -eu

# Writes a SARIF 2.1.0 log with no result for the named tool. A scanner that a
# pull request does not concern uploads this instead of running, so the code
# scanning merge rule still receives a result from every tool it requires.

tool="$1"
out="$2"

jq -n --arg tool "$tool" '{
  version: "2.1.0",
  "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
  runs: [{ tool: { driver: { name: $tool, rules: [] } }, results: [] }]
}' > "$out"
