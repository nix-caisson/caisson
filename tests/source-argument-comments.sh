#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Fails when the comment beside a source argument that an entry point
# takes, such as `ecosystemSrc ? null` or `microvmSrc ? null`, does not
# say that the argument is a function of the dependencies passed to
# mkLib. Nix's argument error points to that comment, so it is the
# argument description that a user reads. A source given in
# place of the function is refused.
#
#   tests/source-argument-comments.sh [<root>]
#
# The script reads each .nix file under <root>/lib-overlays and
# <root>/modules. For each argument whose name ends in `Src` and that
# defaults to null, it joins the comment lines directly above it. An
# argument with no comment above it passes: it repeats an argument
# that a signature above describes.
set -euo pipefail

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$root"

failures=0
while IFS= read -r -d '' file; do
  report=$(
    awk -v file="$file" '
      /^[[:space:]]*#/ {
        line = $0
        sub(/^[[:space:]]*#[[:space:]]?/, "", line)
        block = block " " line
        next
      }
      /^[[:space:]]*[A-Za-z]+Src \? null,/ {
        if (block != "" && block !~ /a function of the dependencies passed to mkLib/) {
          printf "%s:%d: the comment beside this argument does not call it a function of the dependencies passed to mkLib:\n   %s\n", file, NR, block
        }
      }
      { block = "" }
    ' "$file"
  )
  if [ -n "$report" ]; then
    echo "$report"
    failures=$((failures + 1))
  fi
done < <(find lib-overlays modules -name '*.nix' -print0 | sort -z)

if [ "$failures" -ne 0 ]; then
  echo "source-argument-comments: $failures file(s) describe a source argument as something other than a function of the dependencies"
  exit 1
fi
echo "source-argument-comments: every commented source argument is described as a function of the dependencies"
