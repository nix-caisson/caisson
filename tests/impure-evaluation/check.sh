#!/usr/bin/env bash
# What caisson gives an impure evaluation, and the trees its pin
# readers fetch from local repositories: `pins.gitRoot` in the
# top-level directory of a git working tree and in a directory below
# it, clean and dirty; `pins.npins` fetching each pin under the store
# name npins' generated default.nix gives it, and replacing a pin with
# the local path in NPINS_OVERRIDE_<name> as that default.nix does; and
# `lib.caisson.nixpkgs.mkTopPkgSet` of a package config that builds no
# set for the current system, called by an expression with `system` or
# `localSystem` and by a command that evaluates a file. nix-unit evaluates purely and cannot
# make a git repository, so this makes the repositories and runs the
# real evaluator on each case.
#
#   check.sh LIB_EXPR [nix eval flag...]
#
# LIB_EXPR is a Nix expression for the composed library; the flags
# follow `nix eval` and must include `--impure`. From a checkout,
# against the flake's library:
#
#   tests/impure-evaluation/check.sh \
#     'let f = builtins.getFlake "path:'"$PWD"'"; in f.lib' --impure
#
# The flake check composes the library from store paths, as the check
# of tests/argument-errors does.
set -euo pipefail

lib_expr="$1"
shift
flags=("$@")

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export GIT_AUTHOR_NAME=caisson GIT_AUTHOR_EMAIL=caisson@example.invalid
export GIT_COMMITTER_NAME=caisson GIT_COMMITTER_EMAIL=caisson@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

failures=0

# A case whose expression must evaluate to true.
holds() {
  local name="$1" expr="$2" out
  if out="$(nix eval "${flags[@]}" --expr "let lib = $lib_expr; in $expr" 2>"$work/stderr")" \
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
  if out="$(nix eval "${flags[@]}" --expr "let lib = $lib_expr; in builtins.deepSeq ($expr) true" 2>&1)"; then
    printf 'FAIL %s: evaluated without an error:\n%s\n\n' "$name" "$out"
    failures=$((failures + 1))
  elif grep -qF -- "$message" <<< "$out"; then
    printf 'ok   %s\n' "$name"
  else
    printf 'FAIL %s: the error does not contain\n  %s\n%s\n\n' "$name" "$message" "$out"
    failures=$((failures + 1))
  fi
}

# A git repository with the file `top` in its top-level directory and
# the file `sub/file` below it.
repo="$work/repo"
mkdir -p "$repo/sub"
printf 'top\n' > "$repo/top"
printf 'one\n' > "$repo/sub/file"
git -C "$repo" init -q
git -C "$repo" add top sub/file
git -C "$repo" commit -q -m init
rev="$(git -C "$repo" rev-parse HEAD)"

gitRoot="lib.caisson.pins.gitRoot"

holds "gitRoot in the top-level directory of a clean working tree has its revision" \
  "let r = $gitRoot (/. + \"$repo\"); in
     r.rev == \"$rev\" && !r.dirty && r.dirtyRev == null
     && builtins.readFile (r.outPath + \"/top\") == \"top\n\""

holds "gitRoot below the top-level directory of a clean working tree has its revision and the directory" \
  "let r = $gitRoot (/. + \"$repo/sub\"); in
     r.rev == \"$rev\" && !r.dirty && r.dirtyRev == null
     && builtins.readFile (r.outPath + \"/file\") == \"one\n\""

holds "gitRoot of a directory in no working tree is the directory" \
  "let r = $gitRoot (/. + \"$work\"); in
     r.rev == null && !r.dirty && r.outPath == /. + \"$work\" && r.workingTree == null"

rootNames='[ "dirty" "dirtyRev" "dirtyShortRev" "lastModified" "lastModifiedDate" "narHash" "outPath" "rev" "shortRev" "workingTree" ]'
holds "gitRoot has the fixed names of a root, in a working tree and in none" \
  "builtins.attrNames ($gitRoot (/. + \"$repo/sub\")) == $rootNames
     && builtins.attrNames ($gitRoot (/. + \"$work\")) == $rootNames
     && ($gitRoot (/. + \"$repo/sub\")).workingTree == /. + \"$repo/sub\""

mkdir "$repo/untracked"
printf 'x\n' > "$repo/untracked/file"
refuses "gitRoot of a directory git does not track is refused" \
  "($gitRoot (/. + \"$repo/untracked\")).outPath" \
  "which is in the git"

# npins pins of a file, a PyPI package, a tarball and the git
# repository, as npins writes them.
printf 'hello\n' > "$work/hello-1.0.txt"
fileHash="$(nix hash file --extra-experimental-features nix-command "$work/hello-1.0.txt")"
mkdir "$work/tarball"
printf 'hello\n' > "$work/tarball/file"
tar -C "$work" -czf "$work/hello-1.0.tar.gz" tarball
tarballHash="$(nix hash path --extra-experimental-features nix-command "$work/tarball")"
treeHash="$(nix eval "${flags[@]}" --raw --expr "(builtins.fetchGit { url = \"file://$repo\"; rev = \"$rev\"; }).narHash")"
mkdir "$work/npins"
cat > "$work/npins/sources.json" <<EOF
{
  "pins": {
    "file": {
      "type": "Url",
      "url": "file://$work/hello-1.0.txt",
      "unpack": false,
      "hash": "$fileHash"
    },
    "package": {
      "type": "PyPi",
      "name": "hello",
      "version": "1.0",
      "url": "file://$work/hello-1.0.txt",
      "hash": "$fileHash"
    },
    "tarball": {
      "type": "Url",
      "url": "file://$work/hello-1.0.tar.gz",
      "unpack": true,
      "hash": "$tarballHash"
    },
    "repo": {
      "type": "Git",
      "repository": { "type": "Git", "url": "file://$repo" },
      "branch": "main",
      "submodules": false,
      "revision": "$rev",
      "url": null,
      "hash": "$treeHash"
    }
  },
  "version": 8
}
EOF

holds "npins fetches a file under the name source, as npins does" \
  "let d = (lib.caisson.pins.npins (/. + \"$work/npins\")).dependencies; in
     lib.hasSuffix \"-source\" d.file.outPath
     && builtins.readFile d.file.outPath == \"hello\n\""

holds "npins fetches a PyPI package under the name source, as npins does" \
  "let d = (lib.caisson.pins.npins (/. + \"$work/npins\")).dependencies; in
     lib.hasSuffix \"-source\" d.package.outPath
     && builtins.readFile d.package.outPath == \"hello\n\""

holds "npins fetches a tarball under the name source" \
  "let d = (lib.caisson.pins.npins (/. + \"$work/npins\")).dependencies; in
     lib.hasSuffix \"-source\" d.tarball.outPath
     && builtins.readFile (d.tarball.outPath + \"/file\") == \"hello\n\""

holds "npins fetches a git pin under the name npins gives it" \
  "let d = (lib.caisson.pins.npins (/. + \"$work/npins\")).dependencies; in
     lib.hasSuffix \"-repo-${rev:0:7}\" d.repo.outPath"

# A pin whose repository does not exist, so only an override gives
# it a tree. npins' generated default.nix reads the override of
# `local-repo.v2` from NPINS_OVERRIDE_local_repo_v2.
mkdir "$work/npins-override" "$work/local"
printf 'local\n' > "$work/local/file"
cat > "$work/npins-override/sources.json" <<EOF
{
  "pins": {
    "local-repo.v2": {
      "type": "Git",
      "repository": { "type": "Git", "url": "file://$work/missing" },
      "branch": "main",
      "submodules": false,
      "revision": "$rev",
      "url": null,
      "hash": "$treeHash"
    }
  },
  "version": 8
}
EOF
overridden="(lib.caisson.pins.npins (/. + \"$work/npins-override\")).dependencies.\"local-repo.v2\""
overrideTrace="Overriding path of \"local-repo.v2\" with \"$work/local\" due to set \"NPINS_OVERRIDE_local_repo_v2\""

NPINS_OVERRIDE_local_repo_v2="$work/local" holds \
  "npins replaces a pin with the absolute path in NPINS_OVERRIDE_<name>, unfetched" \
  "let d = $overridden; in
     d.outPath == /. + \"$work/local\"
     && builtins.readFile (d.outPath + \"/file\") == \"local\n\"
     && d.pin.overridden && !(d.pin ? rev) && !(d.pin ? narHash)
     && d.pin.url == \"file://$work/missing\""

if grep -qF -- "$overrideTrace" "$work/stderr"; then
  printf 'ok   %s\n' "npins traces an override as npins' generated default.nix does"
else
  printf 'FAIL %s: the trace does not contain\n  %s\n%s\n\n' \
    "npins traces an override as npins' generated default.nix does" "$overrideTrace" "$(cat "$work/stderr")"
  failures=$((failures + 1))
fi

cd "$work"
NPINS_OVERRIDE_local_repo_v2=local holds \
  "npins reads a relative NPINS_OVERRIDE_<name> from the directory in PWD" \
  "($overridden).outPath == /. + \"$work/local\""
cd - > /dev/null

refuses "npins fetches a pin when NPINS_OVERRIDE_<name> is not set" \
  "($overridden).outPath" \
  "missing"

# The working tree, dirty.
printf 'two\n' > "$repo/sub/file"

holds "gitRoot below the top-level directory of a dirty working tree is marked dirty and holds the change" \
  "let r = $gitRoot (/. + \"$repo/sub\"); in
     r.rev == null && r.dirty && r.dirtyRev == \"$rev-dirty\"
     && builtins.readFile (r.outPath + \"/file\") == \"two\n\""

# A flakeless caisson top whose root is `pins.gitRoot` of its working
# tree and whose pins are in that tree, as the default.nix of caisson
# reads them (`pins.flake-compat ./.`, a flake.lock beside it whose
# input is a relative path, located and not fetched), and as a project
# pinned with npins reads them (`pins.npins ./npins`). The manifest
# records each pin file relative to the root, and no `dir`, the path
# of the pin directory in the working tree.
mkdir "$repo/npins" "$repo/input"
cp "$work/npins-override/sources.json" "$repo/npins/sources.json"
printf '{ outputs = _: { }; }\n' > "$repo/input/flake.nix"
printf '{ inputs.input.url = "path:./input"; outputs = _: { }; }\n' > "$repo/flake.nix"
printf '%s\n' '{"nodes":{"input":{"locked":{"path":"./input","type":"path"},"original":{"path":"./input","type":"path"},"parent":[]},"root":{"inputs":{"input":"input"}}},"root":"root","version":7}' \
  > "$repo/flake.lock"
git -C "$repo" add npins/sources.json input/flake.nix flake.nix flake.lock

recordedPin="pin: name: let
    manifest = (lib.caisson-core.mkLib {
      dependencies = pin (/. + \"$repo\");
      root = $gitRoot (/. + \"$repo\");
    }).caisson-core.libManifest;
    recorded = manifest.dependencies.\${name}.pin;
  in recorded // { workingTreeNamed = lib.hasInfix \"$repo\" (builtins.toJSON recorded.files); }"

# `pins.flake-compat` reads a lock with the flakes feature off, as
# NIX_CONFIG sets it here, and the `url` of the pin is the ref of the
# input as the lock writes it.
NIX_CONFIG="experimental-features = nix-command" holds \
  "a flake-compat pin beside the root of a gitRoot records its files relative to the root, and its url without the flakes feature" \
  "let pin = ($recordedPin) (dir: (lib.caisson.pins.flake-compat dir).dependencies) \"input\"; in
     !(pin ? dir) && !pin.workingTreeNamed
     && pin.files == { refs = \"flake.nix\"; revisions = \"flake.lock\"; }
     && pin.url == \"path:./input\""

NPINS_OVERRIDE_local_repo_v2="$work/local" holds \
  "an npins pin in the working tree of a gitRoot records its files relative to the root" \
  "let pin = ($recordedPin) (dir: (lib.caisson.pins.npins (dir + \"/npins\")).dependencies) \"local-repo.v2\"; in
     !(pin ? dir) && !pin.workingTreeNamed
     && pin.files == { refs = \"npins/sources.json\"; revisions = \"npins/sources.json\"; }"

# A package config that builds a set for a system other than the
# current one.
elsewhere="let
    other = if builtins.currentSystem == \"aarch64-linux\" then \"x86_64-linux\" else \"aarch64-linux\";
    top = lib.caisson.nixpkgs.mkTopPkgSet {
      name = \"elsewhere\";
      children.nixpkgs.\${other}.value.marker = other;
    };
  in"

holds "mkTopPkgSet gives the set of another system when the current system has none" \
  "$elsewhere (top { system = other; }).marker == other && !(top ? marker)"

refuses "mkTopPkgSet refuses the current system when it has no set" \
  "$elsewhere (top { }).marker" \
  "lib.caisson.nixpkgs.mkTopPkgSet: the package config \`elsewhere\` has no set for"

holds "mkTopPkgSet gives the set of the system of a localSystem" \
  "$elsewhere (top { localSystem = other; }).marker == other
     && (top { localSystem = { system = other; }; }).marker == other"

refuses "mkTopPkgSet refuses system and localSystem together" \
  "$elsewhere (top { system = other; localSystem = other; }).marker" \
  "lib.caisson.nixpkgs.mkTopPkgSet: \`system\` and \`localSystem\` name the same platform"

# The same package config as the `default.nix` of a directory, read by
# a command that evaluates a file. The command calls the functor with
# the arguments of `--argstr`, so `system` gives the set of that
# system. With no arguments it calls the functor for the current
# system, which is refused. The set it would read without the call
# has no `marker` either.
mkdir "$work/top"
printf 'let lib = %s; in\n%s top\n' "$lib_expr" "$elsewhere" > "$work/top/default.nix"
other="$(nix eval "${flags[@]}" --raw --expr \
  'if builtins.currentSystem == "aarch64-linux" then "x86_64-linux" else "aarch64-linux"')"

name="a command calls mkTopPkgSet with the system of --argstr"
if out="$(nix eval "${flags[@]}" --raw --file "$work/top" marker --argstr system "$other" 2>"$work/stderr")" \
  && [ "$out" = "$other" ]; then
  printf 'ok   %s\n' "$name"
else
  printf 'FAIL %s: evaluated to %s\n%s\n\n' "$name" "${out:-nothing}" "$(cat "$work/stderr")"
  failures=$((failures + 1))
fi

name="a command calls mkTopPkgSet for the current system"
if out="$(nix eval "${flags[@]}" --raw --file "$work/top" marker 2>&1)"; then
  printf 'FAIL %s: evaluated without an error:\n%s\n\n' "$name" "$out"
  failures=$((failures + 1))
elif grep -qF -- "lib.caisson.nixpkgs.mkTopPkgSet: the package config \`elsewhere\` has no set for" <<< "$out"; then
  printf 'ok   %s\n' "$name"
else
  printf 'FAIL %s: the error does not name the missing set\n%s\n\n' "$name" "$out"
  failures=$((failures + 1))
fi

if [ "$failures" -ne 0 ]; then
  printf '%d case(s) failed\n' "$failures"
  exit 1
fi
