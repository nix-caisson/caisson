#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Fails when the comment of the `configModule` argument of an
# integration says that a null or absent `configModule` takes the
# configuration registered under the configuration's name "if any".
# Such a configuration is refused when nothing is registered under its
# name, unless it passes `configModule = { };`.
#
#   tests/config-module-comments.sh [<root>]
#
# The script reads each lib-overlays/<integration>/default.nix by
# paragraph, a paragraph being lines between blank lines. A paragraph
# that names the registered configurations, as `configs/<integration>`
# or `lib.caisson.configs.<integration>`, and says "if any", possibly
# across a line break, is reported. structural is exempt: it takes no
# module when none is registered.
set -euo pipefail

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$root"

failures=0
for file in lib-overlays/*/default.nix; do
  case "$file" in
    lib-overlays/structural/*) continue ;;
  esac
  report=$(
    awk -v file="$file" '
      BEGIN { RS = "" }
      /configs[\/.]/ && /if[[:space:]#]+any/ {
        printf "%s: a `configModule` comment says \"if any\"\n", file
      }
    ' "$file"
  )
  if [ -n "$report" ]; then
    echo "$report"
    failures=$((failures + 1))
  fi
done

if [ "$failures" -ne 0 ]; then
  echo "config-module-comments: $failures file(s) say a configuration with nothing registered takes none"
  exit 1
fi
echo "config-module-comments: every configModule comment says a configuration with nothing registered is refused"
