#!/usr/bin/env bash
# The argument error of every entry point comes from Nix itself, raised
# at the call site: between `error:` and the message stands the call site and
# nothing of caisson. nix-unit matches messages and cannot see frames,
# so this runs the real evaluator against each entry point with a
# wrong call and reads the trace. caisson-core refuses a registered
# module whose first argument requires more than the closure attrset,
# and this reads that message as well.
#
#   check.sh LIB_EXPR [nix eval flag...]
#
# LIB_EXPR is a Nix expression for the composed library; the flags
# follow `nix eval`. From a checkout, against the flake's library:
#
#   tests/argument-errors/check.sh \
#     'let f = builtins.getFlake "path:'"$PWD"'"; in f.lib' --impure
#
# The flake check composes the library from store paths instead.
set -euo pipefail

lib_expr="$1"
shift
flags=("$@")

# Every entry point takes `configModule` and requires nothing: each
# finds the configuration registered under the name of the
# configuration. None takes `pkgSets`: the configurations take their
# package sets from the composition.
namespaces=(
  nixos
  nixos-minimal
  nix-darwin
  hjem
  home-manager
  home-manager-minimal
  flake-parts
  structural
  caisson-colmena
  caisson-disko
  disko
  caisson-facter
  terranix
  system-manager
  treefmt-nix
  nvf
  nixvim
  nemacs
  nix-topology
  kubenix
  nixidy
)

failures=0

# The trace of a failing evaluation, with the warnings a dirty git
# working tree prints dropped.
trace_of() {
  local expr="let lib = $lib_expr; in $1"
  local out
  if out="$(nix eval "${flags[@]}" --expr "$expr" 2>&1)"; then
    printf 'evaluated without an error:\n%s\n' "$out"
    return 1
  fi
  grep -v '^warning: ' <<< "$out" || true
}

# The location line under each `…` frame of a trace.
frame_locations() {
  awk '/^[[:space:]]*… /{f=1;next} f&&/^[[:space:]]*at /{print;f=0}' <<< "$1"
}

# check LABEL CALL MESSAGE_REGEX: the trace of CALL contains a message
# matching MESSAGE_REGEX and exactly one frame, the call site in this
# expression.
check() {
  local label="$1" call="$2" want="$3"
  local trace frames
  if ! trace="$(trace_of "$call")"; then
    printf 'FAIL %s\n%s\n\n' "$label" "$trace"
    failures=$((failures + 1))
    return
  fi
  frames="$(grep -c '^[[:space:]]*… ' <<< "$trace" || true)"
  if ! grep -Eq "error: $want" <<< "$trace"; then
    printf 'FAIL %s: the message is not the native argument error\n%s\n\n' "$label" "$trace"
    failures=$((failures + 1))
  elif [ "$frames" != 1 ] || ! grep -q '^[[:space:]]*… from call site' <<< "$trace" \
    || ! frame_locations "$trace" | grep -q '«string»'; then
    printf 'FAIL %s: %s frame(s), expected the call site alone\n%s\n\n' "$label" "$frames" "$trace"
    failures=$((failures + 1))
  else
    printf 'ok   %s\n' "$label"
  fi
}

unexpected="function '[^']*%s' called with unexpected argument 'bogus'"

# The arguments a call passes beside the wrong argument.
given='configModule = { };'

for ns in "${namespaces[@]}"; do
  for fn in mkConfiguration mkConfigurationWithEcosystemArgs; do
    ep="lib.caisson.$ns.$fn"
    # shellcheck disable=SC2059
    check "$ns.$fn { bogus, ... }" \
      "$ep { bogus = 1; $given }" "$(printf "$unexpected" "$fn")"
  done
  # The `WithEcosystemArgs` variant admits `ecosystemArgs`, and the
  # entry point refuses it.
  # shellcheck disable=SC2059
  check "$ns.mkConfigurationWithEcosystemArgs { bogus, ecosystemArgs, ... }" \
    "lib.caisson.$ns.mkConfigurationWithEcosystemArgs { bogus = 1; $given ecosystemArgs = { }; }" \
    "$(printf "$unexpected" mkConfigurationWithEcosystemArgs)"
  check "$ns.mkConfiguration { ecosystemArgs, ... }" \
    "lib.caisson.$ns.mkConfiguration { $given ecosystemArgs = { }; }" \
    "function '[^']*mkConfiguration' called with unexpected argument 'ecosystemArgs'"
  # Special arguments go in `ecosystemArgs`, so neither entry point
  # takes `specialArgs` or `pkgSets`.
  for fn in mkConfiguration mkConfigurationWithEcosystemArgs; do
    for arg in specialArgs pkgSets; do
      check "$ns.$fn { $arg, ... }" \
        "lib.caisson.$ns.$fn { $given $arg = { }; }" \
        "function '[^']*$fn' called with unexpected argument '$arg'"
    done
  done
done

# shellcheck disable=SC2059
check "nixos.mkConfigurationFull { bogus, configModule }" \
  "lib.caisson.nixos.mkConfigurationFull { bogus = 1; configModule = { }; }" \
  "$(printf "$unexpected" mkConfigurationFull)"

# The upstream-compatible colmena entry points take the hive in place of
# `configModule`, and require it.
for fn in mkConfiguration mkConfigurationWithEcosystemArgs; do
  check "colmena.$fn { }" "lib.caisson.colmena.$fn { }" \
    "function '[^']*$fn' called without required argument 'hive'"
  # shellcheck disable=SC2059
  check "colmena.$fn { bogus, hive }" "lib.caisson.colmena.$fn { bogus = 1; hive = { }; }" \
    "$(printf "$unexpected" "$fn")"
done

# check_lines LABEL CALL LINE...: the trace of CALL contains each LINE
# as written. For an error that caisson raises, where the frames are
# those of caisson.
check_lines() {
  local label="$1" call="$2" trace line
  shift 2
  if ! trace="$(trace_of "$call")"; then
    printf 'FAIL %s\n%s\n\n' "$label" "$trace"
    failures=$((failures + 1))
    return
  fi
  for line in "$@"; do
    if ! grep -qF -- "$line" <<< "$trace"; then
      printf 'FAIL %s: the error does not contain\n  %s\n%s\n\n' "$label" "$line" "$trace"
      failures=$((failures + 1))
      return
    fi
  done
  printf 'ok   %s\n' "$label"
}

# A registered module written without the closure layer is refused
# with a message that names its file and the arguments it requires.
# The missing-argument error of Nix is lost under `nix eval` of a flake
# output, which reports the output as an attribute the flake does not
# provide.
check_lines "mkModule of a file without the closure layer" \
  'builtins.head (lib.caisson-core.mkModule "nixos" (builtins.toFile "without-closure.nix" "{ config, lib, ... }: { }")).imports' \
  'In module for the registry key `nixos` imported from `/nix/store/' \
  '-without-closure.nix`.' \
  'module requires `config` and `lib`, which the closure attrset does not hold.'

if [ "$failures" != 0 ]; then
  printf '%s check(s) failed\n' "$failures"
  exit 1
fi
printf 'every argument error is native and raised at the call site\n'
