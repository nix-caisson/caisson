#!/usr/bin/env bash
# The entries of `evalDataDirs` and `sourceDirs`, read by a
# configuration in a read-only evaluation, the mode
# `nix flake check --no-build` runs in, with no entry in the store. In
# that mode Nix computes the store path of a copy without making it,
# so a read through a copy of an entry fails with "path '…' is not
# valid", and only a read through the path itself succeeds. nix-unit
# evaluates with a writable store, so this runs the real evaluator in
# read-only mode on a tree that the script writes, whose files hold a
# value made for this run, so no copy of an entry is in the store.
#
#   check.sh LIB_EXPR [nix eval flag...]
#
# LIB_EXPR is a Nix expression for a function from the root of a tree
# to the composed library, with the registries of `eval-data-dirs` and
# `source-dirs` under that root. The flags follow `nix eval` and must
# include `--impure`; the script adds `--read-only`. The flake check
# composes the library from store paths, as the check of
# tests/argument-errors does.
set -euo pipefail

lib_expr="$1"
shift
flags=("$@" --read-only)

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0

# A case whose expression must evaluate to true.
holds() {
  local name="$1" expr="$2" out
  if out="$(nix eval "${flags[@]}" --expr "let lib = ($lib_expr) $tree; in $expr" 2>"$work/stderr")" \
    && [ "$out" = true ]; then
    printf 'ok   %s\n' "$name"
  else
    printf 'FAIL %s: evaluated to %s\n%s\n\n' "$name" "${out:-nothing}" "$(cat "$work/stderr")"
    failures=$((failures + 1))
  fi
}

# A case whose expression must fail with an error that contains
# `message` as written.
refuses() {
  local name="$1" expr="$2" message="$3" out
  if out="$(nix eval "${flags[@]}" --expr "let lib = ($lib_expr) $tree; in builtins.deepSeq ($expr) true" 2>&1)"; then
    printf 'FAIL %s: evaluated without an error:\n%s\n\n' "$name" "$out"
    failures=$((failures + 1))
  elif grep -qF -- "$message" <<< "$out"; then
    printf 'ok   %s\n' "$name"
  else
    printf 'FAIL %s: the error does not contain\n  %s\n%s\n\n' "$name" "$message" "$out"
    failures=$((failures + 1))
  fi
}

# The tree: a flake whose lock pins a flake beside it by a relative
# path, which `pins.flake-compat` reads, and a key file, both eval data
# directories, and a source directory.
nonce="run-$(date +%s%N)-$$-$RANDOM"
tree="$work/tree"
pins="$tree/eval-data-dirs/flake-pins/pins"
mkdir -p "$pins/sub" "$tree/eval-data-dirs/ssh-keys/admins" "$tree/source-dirs/rust-crates/app"
printf '{ inputs.sub.url = "path:./sub"; outputs = _: { }; }\n' > "$pins/flake.nix"
cat > "$pins/flake.lock" <<'LOCK'
{
  "nodes": {
    "root": { "inputs": { "sub": "sub" } },
    "sub": {
      "locked": { "path": "./sub", "type": "path" },
      "original": { "path": "./sub", "type": "path" },
      "parent": []
    }
  },
  "root": "root",
  "version": 7
}
LOCK
printf '{ outputs = _: { marker = "%s"; }; }\n' "$nonce" > "$pins/sub/flake.nix"
printf 'ssh-ed25519 %s\n' "$nonce" > "$tree/eval-data-dirs/ssh-keys/admins/key.pub"
printf 'fn main() { println!("%s"); }\n' "$nonce" > "$tree/source-dirs/rust-crates/app/main.rs"

# A structural configuration that reads the entries: the pins of a
# flake and a key file from eval data directories, and a source
# directory as the `src` of a derivation, whose path it computes as
# `nix flake check --no-build` computes the derivation of a check.
probe='
  (lib.caisson.structural.mkTopConfiguration {
    configModule = { lib, ... }: {
      options.probe = lib.mkOption { type = lib.types.raw; };
      config.probe = {
        marker = (lib.caisson.pins.flake-compat lib.caisson.evalDataDirs.flake-pins.pins).sub.marker;
        key = builtins.readFile (lib.caisson.evalDataDirs.ssh-keys.admins + "/key.pub");
        drvPath = (derivation {
          name = "probe";
          system = builtins.currentSystem;
          builder = "/bin/sh";
          args = [ "-c" "echo > $out" ];
          src = lib.caisson.sourceDirs.rust-crates.app;
        }).drvPath;
        src = lib.caisson.sourceDirs.rust-crates.app;
      };
    };
  }).caisson.manifest.value.config.probe'

holds "a configuration reads the pins of a flake in an eval data directory through its path" \
  "($probe).marker == \"$nonce\""

holds "a configuration reads a file of an eval data directory through its path" \
  "($probe).key == \"ssh-ed25519 $nonce\n\""

holds "a source directory is a path, which a derivation takes as src" \
  "let probe = $probe; in builtins.isPath probe.src && builtins.isString probe.drvPath"

holds "a configuration reads a file of a source directory through its path" \
  "builtins.readFile (lib.caisson.sourceDirs.rust-crates.app + \"/main.rs\") == \"fn main() { println!(\\\"$nonce\\\"); }\n\""

# The conditions of the cases above: in this evaluation the copy of an
# entry is not in the store, so a read through it fails as it fails
# under `nix flake check --no-build`.
refuses "a read through a store copy of an eval data directory fails" \
  "builtins.readFile \"\${lib.caisson.evalDataDirs.ssh-keys.admins}/key.pub\"" \
  "is not valid"

refuses "a read through the store copy of a source directory fails" \
  "builtins.readFile \"\${lib.caisson.sourceDirs.rust-crates.app}/main.rs\"" \
  "is not valid"

if [ "$failures" -ne 0 ]; then
  printf '%s case(s) failed\n' "$failures"
  exit 1
fi
