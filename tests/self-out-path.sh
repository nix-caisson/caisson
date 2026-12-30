#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Fails when Nix code reads the source tree of a flake through `self`,
# as `self.outPath` or as `self + "/..."`. Nix parses `"${self}/..."` to
# the second form, so the check refuses it too.
#
#   tests/self-out-path.sh [<root>]
#
# Reading `self` needs the names of the flake's outputs. caisson
# computes those names from the registries, so a read of `self` that
# a registry depends on recurses. A read in the value of a check does
# not, but the script does not tell the two apart and refuses both.
# The checks read the tree as `lib.caisson.root.path`, the path that
# flake.nix gives the root reader.
#
# The script parses each .nix file under <root> with
# `nix-instantiate --parse`. The parser's output holds no comments, and
# the script empties each string literal but for a leading `/`, so a
# mention of `self.outPath` in a comment or in a message passes.
#
# The files in `allowed` read `self` by design:
#
# - lib-overlays/framework/pins/default.nix and
#   lib-overlays/framework/roots.nix are the pin reader and the root
#   reader that flake.nix passes its `inputs` to. They read the lock and
#   the revision from `inputs.self`.
# - tests/unit/fixtures/hello-flake/flake.nix and
#   tests/unit/fixtures/follows-self/flake.nix are flakes that the unit
#   tests of the flake caller evaluate. Their `self` is what those tests
#   check.
set -euo pipefail

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$root"

allowed=(
  lib-overlays/framework/pins/default.nix
  lib-overlays/framework/roots.nix
  tests/unit/fixtures/hello-flake/flake.nix
  tests/unit/fixtures/follows-self/flake.nix
)

status=0
while IFS= read -r -d '' file; do
  file=${file#./}
  for entry in "${allowed[@]}"; do
    if [ "$file" = "$entry" ]; then
      continue 2
    fi
  done
  parsed=$(nix-instantiate --parse "$file")
  count=$(
    printf '%s\n' "$parsed" |
      sed -E 's/"(\/?)([^"\\]|\\.)*"/"\1"/g' |
      { grep -oE "(^|[^A-Za-z0-9_'-])\(?self\)?(\.outPath| \+ \"/\")" || true; } |
      wc -l
  )
  if [ "$count" -gt 0 ]; then
    echo "$file: $count reads of the tree through self"
    status=1
  fi
done < <(find . -name .git -prune -o -name '*.nix' -print0 | sort -z)

if [ "$status" -ne 0 ]; then
  echo "Read the tree as lib.caisson.root.path."
fi
exit "$status"
