#!/usr/bin/env bash
# Packs the untracked audit/ folder into one encrypted 7z archive for the
# handover (#55). The archive name holds the date and the commit of main the
# audit is based on: audit-<YYYY-MM-DD>-<commit>.7z
#
# Usage: tools/audit-pack.sh <commit>
#   <commit>  the commit of main the audit analyses (e.g. b112a53)
#
# Passphrase: AUDIT_PASSPHRASE from the environment, otherwise asked twice on
# the terminal. It is never stored, and it reaches 7-Zip on stdin, so it does
# not show in the process list. At least 24 characters (#55).
#
# Needs 7-Zip: 7zz (brew install sevenzip) or 7z.
set -euo pipefail

die() { echo "audit-pack: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "usage: tools/audit-pack.sh <commit of main analysed>"

root=$(git rev-parse --show-toplevel) || die "not inside the repository"
cd "$root"

# The commit must exist and be on main.
main=origin/main
git rev-parse --verify --quiet "$main" >/dev/null || main=main
commit=$(git rev-parse --verify --quiet "$1^{commit}") \
  || die "unknown commit: $1 (git fetch first?)"
git merge-base --is-ancestor "$commit" "$main" \
  || die "$1 is not on $main"
short=$(git rev-parse --short=7 "$commit")

# Sources: present, and never tracked.
[ -d audit ] && [ -n "$(ls -A audit)" ] || die "audit/ is missing or empty"
[ -z "$(git ls-files audit)" ] || die "files under audit/ are tracked by git"
[ -z "$(find audit -type l)" ] || die "audit/ contains symlinks"
[ -z "$(git log --all --oneline -- audit '*.7z' '*.zip')" ] \
  || die "audit/ or an archive appears in the git history"
archive="audit-$(date +%Y-%m-%d)-$short.7z"
[ ! -e "$archive" ] || die "$archive already exists"
git check-ignore -q "$archive" || die "$archive would not be ignored by git"

if command -v 7zz >/dev/null; then sevenzip=7zz
elif command -v 7z >/dev/null; then sevenzip=7z
else die "7-Zip not found: install 7zz (brew install sevenzip) or 7z"
fi

if [ -n "${AUDIT_PASSPHRASE:-}" ]; then
  pass=$AUDIT_PASSPHRASE
else
  [ -t 0 ] || die "no AUDIT_PASSPHRASE and no terminal to ask for it"
  read -rsp "Passphrase: " pass; echo >&2
  read -rsp "Again: " again; echo >&2
  [ "$pass" = "$again" ] || die "passphrases differ"
  unset again
fi
[ -n "$pass" ] || die "empty passphrase"
[ ${#pass} -ge 24 ] || die "passphrase shorter than 24 characters"

# -mhe=on encrypts the file names too; -p with no value reads the passphrase
# from stdin.
printf '%s\n' "$pass" \
  | "$sevenzip" a -t7z -mx=9 -mhe=on -p -bso0 -bsp0 "$archive" audit/ \
  || { rm -f "$archive"; die "7-Zip failed"; }
unset pass

if command -v shasum >/dev/null; then sum=$(shasum -a 256 "$archive")
else sum=$(sha256sum "$archive")
fi

echo "Archive: $archive (audit of main at $commit)"
echo "SHA-256: ${sum%% *}"
echo "Send the archive and, on another channel, the passphrase and the SHA-256."
