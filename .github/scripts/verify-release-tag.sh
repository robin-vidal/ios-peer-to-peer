#!/bin/sh
set -eu

# Refuses a release tag unless it is named vX.Y.Z, is an annotated tag and
# points to a commit of main. Reads main from refs/remotes/origin/main.

tag="$1"

if ! printf '%s\n' "$tag" | grep -Eqx 'v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)'; then
  echo "$tag is not a vX.Y.Z tag"
  exit 1
fi

if [ "$(git cat-file -t "refs/tags/$tag" 2>/dev/null)" != tag ]; then
  echo "$tag is not an annotated tag"
  exit 1
fi

if ! git merge-base --is-ancestor "refs/tags/$tag^{commit}" refs/remotes/origin/main; then
  echo "$tag does not point to a commit of main"
  exit 1
fi

echo "$tag is a valid release tag"
