#!/usr/bin/env bash
# Builds a CycloneDX SBOM per component into the untracked audit/sbom/ folder
# (#53), then checks the packages they list for known vulnerabilities.
#
# Usage: tools/sbom.sh
#
# Writes, and overwrites on every run:
#   <component>.cdx.json              the SBOM, by syft; a package only the dev
#                                     dependencies pull in has scope "excluded"
#   <component>.osv.txt               osv-scanner over that SBOM
#   <component>.outdated.txt          pub outdated, for the Dart components
#   registry-server.govulncheck.txt   govulncheck over the Go code
#   GENERATED.md                      the command behind each file, the tool
#                                     versions and the commit
# The hand written files next to them, such as dependencies.md, are never
# touched.
#
# Needs syft, osv-scanner, govulncheck, jq, dart and flutter. govulncheck must
# be built with a Go at least as recent as registry-server/go.mod, or it cannot
# load the standard library.
set -euo pipefail

die() { echo "sbom: $*" >&2; exit 1; }

root=$(git rev-parse --show-toplevel) || die "not inside the repository"
cd "$root"

out=audit/sbom
git check-ignore -q "$out/probe.cdx.json" || die "audit/ is not ignored by git"
[ -z "$(git ls-files audit)" ] || die "files under audit/ are tracked by git"

need() { command -v "$1" >/dev/null || die "$1 not found, install it: $2"; }
need syft "https://github.com/anchore/syft#installation"
need osv-scanner "go install github.com/google/osv-scanner/v2/cmd/osv-scanner@latest"
need govulncheck "go install golang.org/x/vuln/cmd/govulncheck@latest"
need jq "https://jqlang.org/download/"
need dart "https://dart.dev/get-dart"
need flutter "https://docs.flutter.dev/get-started/install"

mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

commit=$(git rev-parse --short=7 HEAD)
state="clean"
[ -z "$(git status --porcelain -- client app registry-server)" ] \
  || state="with uncommitted changes in the components"

rows="$work/rows.md"
: > "$rows"
record() { printf '| `%s` | `%s` |\n' "$1" "$2" >> "$rows"; }

# run <expected exit codes> <command...>: a scanner exits non zero when it
# finds something, which is a result here, not a failure.
run() {
  local allowed=$1 status=0
  shift
  "$@" || status=$?
  case " $allowed " in
    *" $status "*) ;;
    *) die "$* failed with exit code $status" ;;
  esac
}

# Marks every package the dev dependencies alone pull in with scope
# "excluded", and every other package with scope "required". syft reads
# pubspec.lock, which does not say which packages ship.
scope_dart() {
  local sbom=$1 deps=$2
  jq --slurpfile deps "$deps" '
    ($deps[0]) as $graph
    | ($graph.packages | map({key: .name, value: .}) | from_entries) as $by
    | ({seen: {}, todo: [$by[$graph.root].dependencies[]
                         | select($by[.].kind == "direct")]}
       | until(.todo | length == 0;
           .todo[0] as $name
           | .todo |= .[1:]
           | if .seen[$name] then .
             else .seen[$name] = true
                  | .todo += ($by[$name].dependencies // [])
             end)
       | .seen) as $shipped
    | .components |= map(
        if (.purl // "" | startswith("pkg:pub/")) and .name != $graph.root
        then .scope = (if $shipped[.name] then "required" else "excluded" end)
        else . end)
  ' "$sbom" > "$sbom.tmp"
  mv "$sbom.tmp" "$sbom"
}

dart_component() {
  local name=$1 pub=$2
  local sbom="$out/$name.cdx.json"

  syft "dir:$name" -q -o "cyclonedx-json=$sbom"
  (cd "$name" && $pub pub deps --json) > "$work/$name.deps.json"
  scope_dart "$sbom" "$work/$name.deps.json"
  record "$name.cdx.json" "syft dir:$name -o cyclonedx-json, then scope from (cd $name && $pub pub deps --json)"

  run "0 1" osv-scanner scan -L "$sbom" > "$out/$name.osv.txt" 2>&1
  record "$name.osv.txt" "osv-scanner scan -L $name.cdx.json"

  (cd "$name" && $pub pub outdated) > "$out/$name.outdated.txt" 2>&1
  record "$name.outdated.txt" "(cd $name && $pub pub outdated)"
}

dart_component client dart
dart_component app flutter

sbom="$out/registry-server.cdx.json"
syft dir:registry-server -q -o "cyclonedx-json=$sbom"
record "registry-server.cdx.json" "syft dir:registry-server -o cyclonedx-json"
run "0 1" osv-scanner scan -L "$sbom" > "$out/registry-server.osv.txt" 2>&1
record "registry-server.osv.txt" "osv-scanner scan -L registry-server.cdx.json"
# Run from inside the module: go then switches to the toolchain go.mod names,
# where -C would scan against the standard library of whatever go is first on
# the PATH.
(cd registry-server && run "0 3" govulncheck -show verbose ./...) \
  > "$out/registry-server.govulncheck.txt" 2>&1
record "registry-server.govulncheck.txt" "(cd registry-server && govulncheck -show verbose ./...)"

summary() {
  jq -r '[.components[] | select(.type == "library")] as $all
    | "\($all | length) packages, \([$all[] | select(.scope == "excluded")] | length) of them dev only"' "$1"
}

{
  echo "# SBOM"
  echo
  echo "Generated by \`tools/sbom.sh\` on $(date -u +%Y-%m-%dT%H:%M:%SZ), from commit \`$commit\` ($state)."
  echo "Overwritten on every run: do not edit."
  echo
  echo "| File | Command |"
  echo "|---|---|"
  cat "$rows"
  echo
  echo "## Contents"
  echo
  for name in client app registry-server; do
    echo "- \`$name.cdx.json\`: $(summary "$out/$name.cdx.json")"
  done
  echo
  echo "## iOS"
  echo
  echo "No separate SBOM. The native iOS code of the Flutter plugins ships inside"
  echo "their pub packages, which \`app.cdx.json\` already lists. The only Swift"
  echo "package is the one Flutter generates at build time"
  echo "(FlutterGeneratedPluginSwiftPackage), with no Package.resolved for syft to read."
  echo
  echo "## Tools"
  echo
  echo '```'
  syft version 2>&1 | grep -E '^(Application|Version)' || true
  osv-scanner --version 2>&1 | head -n 1
  (cd registry-server && govulncheck -version 2>&1) \
    | grep -E '^(Go|Scanner|DB updated):' || true
  dart --version 2>&1
  flutter --version 2>&1 | head -n 1
  jq --version
  echo '```'
} > "$out/GENERATED.md"

echo "sbom: wrote $out/ from commit $commit ($state)"
