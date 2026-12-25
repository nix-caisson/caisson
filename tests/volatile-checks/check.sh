#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Builds the checks of tests/volatile-checks/default.nix into the local
# Nix store and reads the store after each build with `nix path-info`.
# A passing check writes its pass marker, at the output path its
# derivation declares, holding `pass`; building it again with
# `--rebuild` runs the program again and keeps the marker. A failing
# check fails to build, and no marker is valid at its output path. Two
# checks of the same name whose programs are two executables of one
# store path have two markers, and the failing one fails after the
# passing one has built. A program passed as the derivation
# `pkgs.writeShellApplication` returns runs and passes.
#
#   tests/volatile-checks/check.sh
#
# The pinned-world suite holds what evaluation shows of the derivation
# (its name, its fixed output and its `drvAttrs`); this script holds
# what only a build shows.

set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
nonce="run-$(date +%s)-$$"
failures=0

fail() {
  echo "check.sh: FAIL: $*" >&2
  failures=$((failures + 1))
}

checks=(--impure --file "$repo/tests/volatile-checks" --argstr nonce "$nonce")

output_of() {
  nix eval --raw "${checks[@]}" "$1.outPath"
}

passing=$(output_of passing)
failing=$(output_of failing)
probe_pass=$(output_of probe-pass)
probe_fail=$(output_of probe-fail)
application=$(output_of application)

for marker in "$passing" "$failing" "$probe_pass" "$probe_fail" "$application"; do
  if nix path-info "$marker" >/dev/null 2>&1; then
    fail "$marker is valid in the local store before any build"
  fi
done

# A pass writes the marker at the declared output path.
built=$(nix build --no-link --print-out-paths "${checks[@]}" passing) || fail "the passing check did not build"
[[ $built == "$passing" ]] || fail "the passing check built $built, not $passing"
nix path-info "$passing" >/dev/null 2>&1 || fail "$passing is not valid in the local store after a pass"
[[ $(cat "$passing") == pass ]] || fail "$passing does not hold pass"

# The program runs again with --rebuild, and the marker stays.
nix build --no-link --rebuild "${checks[@]}" passing || fail "the passing check did not build again with --rebuild"
nix path-info "$passing" >/dev/null 2>&1 || fail "$passing is not valid in the local store after the rebuild"

# A failure leaves no marker.
if nix build --no-link "${checks[@]}" failing; then
  fail "the failing check built"
fi
if nix path-info "$failing" >/dev/null 2>&1; then
  fail "$failing is valid in the local store after a failure"
fi

# Two executables of one store path have two markers, and the marker
# of the passing one does not stand for the failing one.
[[ $probe_pass != "$probe_fail" ]] || fail "the checks probe-pass and probe-fail have one marker, $probe_pass"
nix build --no-link "${checks[@]}" probe-pass || fail "the check probe-pass did not build"
if nix build --no-link "${checks[@]}" probe-fail; then
  fail "the check probe-fail built after probe-pass"
fi
if nix path-info "$probe_fail" >/dev/null 2>&1; then
  fail "$probe_fail is valid in the local store after a failure"
fi

# A derivation of pkgs.writeShellApplication runs its executable.
nix build --no-link "${checks[@]}" application || fail "the check application did not build"
[[ $(cat "$application" 2>/dev/null) == pass ]] || fail "$application does not hold pass"

if ((failures)); then
  echo "check.sh: $failures expectations failed" >&2
  exit 1
fi
echo "check.sh: every expectation holds"
