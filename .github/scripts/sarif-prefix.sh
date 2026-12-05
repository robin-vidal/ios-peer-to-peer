#!/bin/sh
set -eu

# Prefixes every relative path of a SARIF log with the directory the tool ran
# in. A Go tool runs inside registry-server/ and reports main.go, which code
# scanning cannot match to a changed file, so an alert in a pull request would
# never count as new and never block the merge.

dir="$1"
sarif="$2"

jq --arg dir "$dir" '
  walk(
    if type == "object" and (.uri | type) == "string"
       and (.uri | test("^[A-Za-z][A-Za-z0-9+.-]*:|^/") | not)
       and (.uri | startswith($dir) | not)
    then .uri = $dir + .uri
    else . end
  )
' "$sarif" > "$sarif.prefixed"
mv "$sarif.prefixed" "$sarif"
