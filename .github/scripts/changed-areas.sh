#!/bin/sh
set -eu

# Reads the paths a pull request changes on stdin, one per line, and prints
# one key=true|false line per area of the repository, in the format of
# GITHUB_OUTPUT. A change to the CI itself turns every area on. With --all,
# stdin is not read and every area is on.

areas="ci go dart flutter semgrep osv swift shell"

if [ "${1:-}" = "--all" ]; then
  for area in $areas; do
    echo "$area=true"
  done
  exit 0
fi

paths=$(cat)

touches() {
  if printf '%s\n' "$paths" | grep -Eq "$1"; then echo true; else echo false; fi
}

if [ "$(touches '^\.github/(workflows|scripts)/')" = true ]; then
  exec "$0" --all
fi

echo "ci=false"
echo "go=$(touches '^registry-server/')"
echo "dart=$(touches '^(client|registry-server)/')"
echo "flutter=$(touches '^(app|client)/')"
echo "semgrep=$(touches '^(client|app)/|^\.github/semgrep/')"
echo "osv=$(touches '(^|/)(pubspec\.lock|go\.mod|go\.sum|Package\.resolved)$')"
echo "swift=$(touches '^app/(ios|macos)/|^app/pubspec\.(yaml|lock)$')"
echo "shell=$(touches '^tools/')"
