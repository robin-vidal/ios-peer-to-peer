#!/bin/sh
set -eu

# Brings the registry server up as a red team target, from a clean checkout,
# on macOS and Linux: generates a certificate, builds and starts the server,
# seeds two identities and runs one publish and fetch against it. Everything it
# generates lives in redteam/, which is ignored by git.
#
#   REDTEAM_HOST  address to bind and put in the certificate (127.0.0.1), which
#                 is also the address the testers dial. The default keeps the
#                 target on loopback: exposing it to a network is explicit
#   REDTEAM_PORT  port to listen on (8443)
#
# Stop the target with: kill "$(cat redteam/server.pid)"

host="${REDTEAM_HOST:-127.0.0.1}"
port="${REDTEAM_PORT:-8443}"

root=$(cd "$(dirname "$0")/.." && pwd)
state="$root/redteam"

fail() {
  echo "redteam-up: $*" >&2
  exit 1
}

for tool in go openssl dart; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"
done

if [ -f "$state/server.pid" ] && kill -0 "$(cat "$state/server.pid")" 2>/dev/null; then
  fail "a target is already running, stop it with: kill \"\$(cat redteam/server.pid)\""
fi

mkdir -p "$state"
chmod 700 "$state"

case "$host" in
  *[!0-9.]*) san="DNS:$host" ;;
  *) san="IP:$host" ;;
esac

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
  -keyout "$state/server.key" -out "$state/server.crt" -days 30 -nodes \
  -subj "/CN=ios-registry-redteam" -addext "subjectAltName=$san" 2>/dev/null \
  || fail "openssl could not generate the certificate"
chmod 600 "$state/server.key"

fingerprint=$(openssl x509 -in "$state/server.crt" -noout -fingerprint -sha256 \
  | sed 's/.*=//' | tr -d ':' | tr 'A-F' 'a-f')

(cd "$root/registry-server" && go build -o "$state/registry-server" .) \
  || fail "the registry server does not build"

# The target is torn down unless the script reaches the end: a half started or
# failing run never leaves a listener behind.
server_pid=""
cleanup() {
  [ -n "$server_pid" ] || return 0
  kill "$server_pid" 2>/dev/null || true
  rm -f "$state/server.pid"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

REGISTRY_ADDR="$host:$port" \
REGISTRY_TLS_CERT="$state/server.crt" \
REGISTRY_TLS_KEY="$state/server.key" \
  nohup "$state/registry-server" > "$state/server.log" 2>&1 &
server_pid=$!
echo "$server_pid" > "$state/server.pid"

tries=0
until grep -q 'listening' "$state/server.log" 2>/dev/null; do
  tries=$((tries + 1))
  if [ "$tries" -gt 50 ] || ! kill -0 "$server_pid" 2>/dev/null; then
    cat "$state/server.log" >&2
    fail "the registry server did not start, the log above says why. If the port is taken, pick another with REDTEAM_PORT"
  fi
  sleep 0.2
done

# --enforce-lockfile, so a Dart older than the one the lockfile was resolved
# with fails here instead of silently downgrading the dependencies the red team
# is meant to audit.
(cd "$root/client" && dart pub get --enforce-lockfile >/dev/null && \
  dart run tool/redteam_driver.dart "$host" "$port" "$fingerprint" "$state") \
  || fail "the smoke test against the target failed. If pub refused the lockfile, install the Dart version SCOPE.md states"

server_pid=""

cat <<EOF

Red team target is up.
  address      $host:$port
  fingerprint  $fingerprint (SHA-256 of the certificate, pin it)
  scope        SCOPE.md
  log          redteam/server.log
  stop         kill "\$(cat redteam/server.pid)"
EOF
