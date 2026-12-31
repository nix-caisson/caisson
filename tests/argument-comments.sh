#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Fails when an argument of the entry point of an integration, such
# as `tags ? null`, has no comment directly above it. Nix's argument
# error points to the line of the argument, so the comment above it
# is the argument description that a user reads.
#
#   tests/argument-comments.sh [<root>]
#
# The script reads each lib-overlays/<integration>/default.nix. In the
# first `mkConfiguration =` pattern of the file, from that line to the
# end of the pattern, such as `}@args:`, every argument line, such as
# `tags ? null,`, `cacheableOutputs ? { },`, or `hive,`, has a comment
# line directly above it. A later pattern repeats the arguments of
# the first and is not read. Three files are exempt: nixos-minimal and
# home-manager-minimal, whose pattern is documented by the pattern of
# the integration it repeats, and nixpkgs, whose configurations are
# package configs.
set -euo pipefail

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$root"

failures=0
for file in lib-overlays/*/default.nix; do
  case "$file" in
    lib-overlays/nixos-minimal/* | lib-overlays/home-manager-minimal/* | lib-overlays/nixpkgs/*) continue ;;
  esac
  report=$(
    awk -v file="$file" '
      done { next }
      !inside && /mkConfiguration =/ { inside = 1; previous = ""; next }
      !inside { next }
      /}@[A-Za-z]+:/ { done = 1; next }
      /^[[:space:]]*$/ { next }
      /^[[:space:]]*[A-Za-z_][A-Za-z0-9_-]*[[:space:]]*(\?|,)/ {
        if (previous !~ /^[[:space:]]*#/) {
          line = $0
          sub(/^[[:space:]]*/, "", line)
          printf "%s:%d: no comment above the argument `%s`\n", file, NR, line
        }
      }
      { previous = $0 }
    ' "$file"
  )
  if [ -n "$report" ]; then
    echo "$report"
    failures=$((failures + 1))
  fi
done

if [ "$failures" -ne 0 ]; then
  echo "argument-comments: $failures file(s) have an argument with no comment above it"
  exit 1
fi
echo "argument-comments: every argument of each entry point has a comment above it"
