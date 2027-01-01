#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Fails when a comment that says what a null or absent `configModule`
# takes does not say that a configuration with nothing registered
# under its name is refused, or does not name the top configuration that is
# not refused. A configuration given no `configModule` takes the
# configuration registered under its name, and is refused when
# nothing is registered there, unless it passes `configModule = { };`.
# A top configuration whose `mkLib` call passes no `name` is not refused
# when nothing is registered for its integration, and has no config
# module.
#
#   tests/config-module-comments.sh [<root>]
#
# The script reads each lib-overlays/<integration>/default.nix as one
# text, with each line's indentation and comment `#` joined into a
# single space. A sentence that begins "When null", "When absent",
# "When it is null", or "When `configModule` is null", followed by
# "the configuration registered under" or "the config module is the
# configuration registered under", is a `configModule` comment. It
# and the 400 characters after it must contain "nothing registered
# under its name is refused. A top configuration whose `mkLib` call passes
# no `name` is not refused when nothing is registered for the
# integration, and has no config module". A file that declares
# `configModule ? null` must hold one such comment or more. Two files
# are exempt: structural, whose nested configurations take no module when none is
# registered, and nixpkgs, whose package config `default` takes none.
set -euo pipefail

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$root"

failures=0
for file in lib-overlays/*/default.nix; do
  case "$file" in
    lib-overlays/structural/* | lib-overlays/nixpkgs/*) continue ;;
  esac
  report=$(
    awk -v file="$file" '
      BEGIN { RS = "^$" }
      {
        text = $0
        declares = index(text, "configModule ? null") > 0
        gsub(/\n[ \t]*#?[ \t]*/, " ", text)
        gsub(/[ \t]+/, " ", text)
        pattern = "When (it is )?(null|absent|`configModule` is null), the (config module is the )?configuration registered under"
        found = 0
        rest = text
        while (match(rest, pattern)) {
          found++
          window = substr(rest, RSTART, RLENGTH + 400)
          if (index(window, "nothing registered under its name is refused. A top configuration whose `mkLib` call passes no `name` is not refused when nothing is registered for the integration, and has no config module") == 0) {
            printf "%s: a `configModule` comment does not say that a configuration with nothing registered is refused, and that a top configuration with no name is not: %s\n", file, substr(window, 1, 160)
          }
          rest = substr(rest, RSTART + RLENGTH)
        }
        if (declares && found == 0) {
          printf "%s: no comment says what a null `configModule` takes\n", file
        }
      }
    ' "$file"
  )
  if [ -n "$report" ]; then
    echo "$report"
    failures=$((failures + 1))
  fi
done

if [ "$failures" -ne 0 ]; then
  echo "config-module-comments: $failures file(s) have a configModule comment that does not say a configuration with nothing registered is refused, and that a top configuration with no name is not"
  exit 1
fi
echo "config-module-comments: every configModule comment says a configuration with nothing registered is refused, and that a top configuration with no name is not"
