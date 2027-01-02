#!/usr/bin/env bash
# What caisson gives an impure evaluation, and the trees its root and
# pin readers fetch from local repositories: `roots.git` in the
# top-level directory of a git working tree and in a directory below
# it, clean and dirty; `pins.npins` fetching each pin under the store
# name npins' generated default.nix gives it, and replacing a pin with
# the local path in NPINS_OVERRIDE_<name> as that default.nix does; the
# warning of `callConsumerFlake` for an override that names no input of
# the flake; and
# `lib.caisson.nixpkgs.mkTopPkgSet` of a package config that builds no
# set for the current system, called by an expression with `system` or
# `localSystem` and by a command that evaluates a file; and the
# source-info names of the `self` of a flake-parts top configuration against
# those Nix gives a git flake, clean and dirty, and a path flake; the
# root of a flake that passes its `self` to `roots.flake`; the refusal
# of the default.nix of caisson for a lock it cannot resolve; and
# `positionAt` on a store directory of another depth. nix-unit evaluates purely and cannot
# make a git repository, so this makes the repositories and runs the
# real evaluator on each case.
#
#   check.sh LIB_EXPR [nix eval flag...]
#
# LIB_EXPR is a Nix expression for the composed library; the flags
# follow `nix eval` and must include `--impure`. CALL_FLAKE_NIX in the
# environment is the path of `src/libflake/call-flake.nix` in the Nix
# source, and FLAKE_PARTS the source of flake-parts. From a checkout,
# against the flake's library:
#
#   CALL_FLAKE_NIX=<nix source>/src/libflake/call-flake.nix \
#   FLAKE_PARTS=<flake-parts source> \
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

gitRoot="lib.caisson.roots.git"

holds "roots.git in the top-level directory of a clean working tree has its revision" \
  "let r = $gitRoot (/. + \"$repo\"); in
     r.rev == \"$rev\" && !r.dirty && r.dirtyRev == null
     && r.revCount == 1 && r.submodules == false
     && builtins.readFile (r.outPath + \"/top\") == \"top\n\""

holds "roots.git below the top-level directory of a clean working tree has its revision and the directory" \
  "let r = $gitRoot (/. + \"$repo/sub\"); in
     r.rev == \"$rev\" && !r.dirty && r.dirtyRev == null
     && builtins.readFile (r.outPath + \"/file\") == \"one\n\""

holds "roots.git of a directory in no working tree is the directory" \
  "let r = $gitRoot (/. + \"$work\"); in
     r.rev == null && !r.dirty && r.outPath == /. + \"$work\" && r.path == /. + \"$work\""

rootNames='[ "dirty" "dirtyRev" "dirtyShortRev" "lastModified" "lastModifiedDate" "narHash" "outPath" "path" "rev" "revCount" "shortRev" "submodules" ]'
holds "roots.git has the fixed names of a root, in a working tree and in none, and the directory in the working tree as its path" \
  "builtins.attrNames ($gitRoot (/. + \"$repo/sub\")) == $rootNames
     && builtins.attrNames ($gitRoot (/. + \"$work\")) == $rootNames
     && ($gitRoot (/. + \"$repo/sub\")).path == /. + \"$repo/sub\""

mkdir "$repo/untracked"
printf 'x\n' > "$repo/untracked/file"
refuses "roots.git of a directory git does not track is refused" \
  "($gitRoot (/. + \"$repo/untracked\")).outPath" \
  "which is in the git"

# The `path` of a root from `roots.flake` or `roots.mkRoot` reads
# nothing else: not `self`, and not the `outPath` of the info.
holds "the path of roots.flake and roots.mkRoot reads nothing else" \
  "(lib.caisson.roots.flake { self = throw \"self read\"; } (/. + \"$repo/untracked\")).path
     == /. + \"$repo/untracked\"
   && (lib.caisson.roots.mkRoot { outPath = throw \"outPath read\"; } (/. + \"$repo/untracked\")).path
     == /. + \"$repo/untracked\""

# A flake in a git working tree whose output `received` is the set its
# `outputs` receives, `self` included. `roots.flake` of that set is the
# root that `roots.mkRoot` builds from the fields of `self`, with
# `dirty` true where `self` has a `dirtyRev`: clean, with the revision
# of the commit, and dirty, with a `dirtyRev`.
flakeRepo="$work/flake-repo"
mkdir "$flakeRepo"
printf '{ outputs = inputs: { received = inputs; }; }\n' > "$flakeRepo/flake.nix"
git -C "$flakeRepo" init -q
git -C "$flakeRepo" add flake.nix
git -C "$flakeRepo" commit -q -m init
flakeRev="$(git -C "$flakeRepo" rev-parse HEAD)"
rootOfInputs="check: let
    inputs = (builtins.getFlake \"git+file://$flakeRepo\").received;
    inherit (inputs) self;
    path = /. + \"$flakeRepo\";
    root = lib.caisson.roots.flake inputs path;
  in
    root == lib.caisson.roots.mkRoot (self // { dirty = self ? dirtyRev; }) path
    && check root"

NIX_CONFIG="extra-experimental-features = flakes" holds \
  "roots.flake of the inputs of a clean git flake reads its revision from inputs.self" \
  "($rootOfInputs) (root: root.rev == \"$flakeRev\" && !root.dirty)"

printf '# dirty\n' >> "$flakeRepo/flake.nix"
NIX_CONFIG="extra-experimental-features = flakes" holds \
  "roots.flake of the inputs of a dirty git flake is dirty" \
  "($rootOfInputs) (root: root.dirty && root.dirtyRev != null && root.rev == null)"

# A flake-parts top configuration that passes its `self` to `roots.flake` in
# place of its `inputs`, so its outputs come from a `mkLib` call whose
# root is `roots.flake self ./.`. Its library evaluates, since `mkLib`
# reads the root's `path` alone while it computes the outputs, and
# reading the root's `outPath` gives the refusal that names
# `inputs.self`. FLAKE_PARTS in the environment is the source of
# flake-parts.
selfAsInputs="$work/self-as-inputs"
mkdir -p "$selfAsInputs/configs/flake-parts/probe"
printf '{ ... }: { }\n' > "$selfAsInputs/configs/flake-parts/probe/default.nix"
cat > "$selfAsInputs/flake.nix" <<EOF
{
  outputs =
    { self }:
    let
      base = ($lib_expr);
      lib = base.caisson.mkLib {
        dependencies = {
          inherit (base.caisson-core.libManifest.dependencies) nixpkgs-lib;
          flake-parts = /. + "$FLAKE_PARTS";
        };
        root = base.caisson.roots.flake self ./.;
        projects = _dependencies: { };
        name = "probe";
        systems = [ "x86_64-linux" ];
        modules = _: base.caisson-core.libManifest.modules;
        libOverlays =
          _:
          builtins.removeAttrs base.caisson-core.libManifest.libOverlays (
            builtins.filter (name: builtins.substring 0 13 name == "caisson-core/") (
              builtins.attrNames base.caisson-core.libManifest.libOverlays
            )
          );
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration { };
}
EOF
selfAsInputsLib="(builtins.getFlake \"path:$selfAsInputs\").lib"

NIX_CONFIG="extra-experimental-features = flakes" holds \
  "the library of a flake that passes its self to roots.flake evaluates" \
  "$selfAsInputsLib.caisson-core.libManifest.name == \"probe\""

NIX_CONFIG="extra-experimental-features = flakes" refuses \
  "the root of a flake that passes its self to roots.flake refuses its outPath and names inputs.self" \
  "$selfAsInputsLib.caisson.root.outPath" \
  "takes the revision from \`inputs.self\`, but got"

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
  "let d = lib.caisson.pins.npins (/. + \"$work/npins\"); in
     lib.hasSuffix \"-source\" d.file.outPath
     && builtins.readFile d.file.outPath == \"hello\n\""

holds "npins fetches a PyPI package under the name source, as npins does" \
  "let d = lib.caisson.pins.npins (/. + \"$work/npins\"); in
     lib.hasSuffix \"-source\" d.package.outPath
     && builtins.readFile d.package.outPath == \"hello\n\""

holds "npins fetches a tarball under the name source" \
  "let d = lib.caisson.pins.npins (/. + \"$work/npins\"); in
     lib.hasSuffix \"-source\" d.tarball.outPath
     && builtins.readFile (d.tarball.outPath + \"/file\") == \"hello\n\""

holds "npins fetches a git pin under the name npins gives it" \
  "let d = lib.caisson.pins.npins (/. + \"$work/npins\"); in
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
overridden="(lib.caisson.pins.npins (/. + \"$work/npins-override\")).\"local-repo.v2\""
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

# A name in `overrides` that the flake does not declare is ignored with
# a warning, as Nix warns of an `--override-input` that matches no
# input. The warning is a trace, which a nix-unit test cannot match.
strictInputs="$(cd "$(dirname "$0")/../unit/fixtures/strict-inputs" && pwd)"
holds "callConsumerFlake ignores an override that names no input of the flake" \
  "(lib.caisson.callConsumerFlake {
     path = /. + \"$strictInputs\";
     pool.nixpkgs.text = \"nixpkgs\";
     overrides.extra = 1;
   }).value == \"nixpkgs\""

name="callConsumerFlake warns of an override that names no input of the flake"
if grep -qF -- 'warning: callConsumerFlake: `overrides` of' "$work/stderr" \
  && grep -qF -- 'has `extra`, which the flake does not declare as an input' "$work/stderr"; then
  printf 'ok   %s\n' "$name"
else
  printf 'FAIL %s: the trace does not name the override\n%s\n\n' "$name" "$(cat "$work/stderr")"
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

holds "roots.git below the top-level directory of a dirty working tree is marked dirty and holds the change" \
  "let r = $gitRoot (/. + \"$repo/sub\"); in
     r.rev == null && r.dirty && r.dirtyRev == \"$rev-dirty\"
     && r.revCount == null && r.submodules == false
     && builtins.readFile (r.outPath + \"/file\") == \"two\n\""

# A flakeless top configuration whose root is `roots.git` of its working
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
  "a flake-compat pin beside the root of roots.git records its files relative to the root, and its url without the flakes feature" \
  "let pin = ($recordedPin) lib.caisson.pins.flake-compat \"input\"; in
     !(pin ? dir) && !pin.workingTreeNamed
     && pin.files == { refs = \"flake.nix\"; revisions = \"flake.lock\"; }
     && pin.url == \"path:./input\""

NPINS_OVERRIDE_local_repo_v2="$work/local" holds \
  "an npins pin in the working tree of roots.git records its files relative to the root" \
  "let pin = ($recordedPin) (dir: lib.caisson.pins.npins (dir + \"/npins\")) \"local-repo.v2\"; in
     !(pin ? dir) && !pin.workingTreeNamed
     && pin.files == { refs = \"npins/sources.json\"; revisions = \"npins/sources.json\"; }"

# A flakeless top configuration whose root is `roots.git` of its working
# tree, with the nix-unit configurations `t` and `u` registered from
# that tree. The record of `t` names its files at the same positions
# in the root's store copy. The file of the tests of `u` is not
# tracked, so the root's copy does not hold it, and the record of `u`
# refuses it. The package set is a stand-in whose `writeText` is
# `builtins.toFile`, so the record is written without a build.
unit="$work/nix-unit"
mkdir -p "$unit/configs/nix-unit/t" "$unit/configs/nix-unit/u"
printf '{ ... }: { testTrue = { expr = true; expected = true; }; }\n' > "$unit/configs/nix-unit/t/tests.nix"
printf '{ ... }: { tests = ./tests.nix; }\n' > "$unit/configs/nix-unit/t/default.nix"
printf '{ ... }: { tests = ./untracked.nix; }\n' > "$unit/configs/nix-unit/u/default.nix"
git -C "$unit" init -q
git -C "$unit" add configs
git -C "$unit" commit -q -m init
printf '{ ... }: { }\n' > "$unit/configs/nix-unit/u/untracked.nix"

unitRecord="name: let
    base = lib.caisson-core.libManifest;
    root = $gitRoot (/. + \"$unit\");
    composed = lib.caisson-core.mkLib {
      dependencies = { inherit (base.dependencies) nixpkgs-lib; };
      inherit root;
      systems = [ \"x86_64-linux\" ];
      modules = _: base.modules;
      libOverlays = _: lib.filterAttrs (name: _: !(lib.hasPrefix \"caisson-core/\" name)) base.libOverlays;
      configs = composed: composed.caisson-core.mkModules (/. + \"$unit/configs\");
      pkgSets = _: {
        default = { name, parent }: {
          _type = \"caisson-manifest\";
          type = \"nixpkgs\";
          inherit name parent;
          children.nixpkgs.x86_64-linux = {
            _type = \"caisson-manifest\";
            type = \"nixpkgs\";
            name = \"x86_64-linux\";
            value.writeText = builtins.toFile;
          };
        };
      };
    };
    top = composed.caisson.structural.mkTopConfiguration {
      configModule = { lib, ... }: {
        caisson.children.nix-unit = lib.caisson.nix-unit.mkConfigurations { };
      };
    };
    unit = top.caisson.manifest.children.system.x86_64-linux.children.nix-unit.\${name};
    expression = builtins.readFile unit.outputs.expression;
    data = builtins.elemAt (builtins.match \".*data = ([^;]+); .*\" expression) 0;
  in { inherit root; record = builtins.fromJSON (builtins.unsafeDiscardStringContext (builtins.readFile data)); }"

holds "a nix-unit record names a file in the working tree of roots.git at its position in the root's copy, and the root's path as the copy" \
  "let
     inherit (($unitRecord) \"t\") root record;
     copy = builtins.unsafeDiscardStringContext (toString root.outPath);
   in
     record.tests == \"\${copy}/configs/nix-unit/t/tests.nix\"
     && record.composition.configs.nix-unit.t == \"\${copy}/configs/nix-unit/t\"
     && record.composition.root.storePath == copy
     && record.composition.root.path == copy"

holds "conventions reads the registrations under the path of roots.git, the directory in the working tree" \
  "let
     manifest = (lib.caisson-core.mkLib {
       dependencies = { };
       root = $gitRoot (/. + \"$unit\");
       conventions = lib.caisson-core.defaultDirs;
     }).caisson-core.libManifest;
   in
     builtins.attrNames manifest.configs.nix-unit == [ \"t\" \"u\" ]
     && manifest.root.path == /. + \"$unit\""

refuses "a nix-unit record refuses a file in the working tree of roots.git that git does not track" \
  "(($unitRecord) \"u\").record" \
  "is the file \`$unit/configs/nix-unit/u/untracked.nix\`, which is in the working"

# The same lock read by `pins.flake-compat` and by call-flake.nix of
# the Nix source, the expression flake-compat follows, in CALL_FLAKE_NIX:
# a relative path input of the flake itself (`sub`), and one inside an
# input that the lock records with a narHash (`remote`), which the
# input `inner` follows. A relative path input has the `sourceInfo` of
# the flake that declares it, so `inner` carries the narHash and the
# lastModified of `remote`, and its `pin` records them.
compat="$work/compat"
mkdir -p "$compat/root/sub" "$compat/remote/inner"
printf 'sub\n' > "$compat/root/sub/file"
printf 'inner\n' > "$compat/remote/inner/file"
printf '{ outputs = _: { }; }\n' > "$compat/root/flake.nix"
printf '{ inputs.inner = { url = "path:./inner"; flake = false; }; outputs = _: { }; }\n' \
  > "$compat/remote/flake.nix"
remoteHash="$(nix hash path --extra-experimental-features nix-command "$compat/remote")"
printf '{"nodes":{"inner":{"flake":false,"locked":{"path":"./inner","type":"path"},"original":{"path":"./inner","type":"path"},"parent":["remote"]},"remote":{"inputs":{"inner":"inner"},"locked":{"lastModified":1,"narHash":"%s","path":"%s","type":"path"},"original":{"path":"%s","type":"path"}},"root":{"inputs":{"inner":["remote","inner"],"remote":"remote","sub":"sub"}},"sub":{"flake":false,"locked":{"path":"./sub","type":"path"},"original":{"path":"./sub","type":"path"},"parent":[]}},"root":"root","version":7}\n' \
  "$remoteHash" "$compat/remote" "$compat/remote" > "$compat/root/flake.lock"

# `builtins.fetchTree`, which fetches `remote`, needs the flakes
# feature.
NIX_CONFIG="extra-experimental-features = flakes" holds \
  "a flake-compat relative path input has the sourceInfo that call-flake.nix gives it, at the root and inside an input" \
  "let
     dir = /. + \"$compat/root\";
     caisson = lib.caisson.pins.flake-compat dir;
     nix = import (/. + \"$CALL_FLAKE_NIX\") (builtins.readFile (dir + \"/flake.lock\")) {
       root = { sourceInfo.outPath = dir; dir = \"\"; };
     } builtins.fetchTree;
     same = source: input: builtins.removeAttrs source [ \"pin\" ] == input;
   in
     same caisson.sub nix.inputs.sub
     && same caisson.inner nix.inputs.inner
     && caisson.remote.inputs.inner == nix.inputs.remote.inputs.inner
     && caisson.sub.sourceInfo == { outPath = dir; }
     && nix.inputs.inner.sourceInfo.narHash == \"$remoteHash\"
     && caisson.inner.pin.narHash == \"$remoteHash\"
     && caisson.inner.pin.lastModified == 1
     && !(caisson.sub.pin ? narHash)"

# A flake whose relative path input `sub` and whose input `remote`,
# which the lock records with a narHash, are each replaced by
# `--override-input`. `pins.flake` reports both as overridden, and
# neither when nothing replaces them.
over="$work/override"
mkdir -p "$over/flake/sub" "$over/remote" "$over/other"
printf 'sub\n' > "$over/flake/sub/file"
printf 'remote\n' > "$over/remote/file"
printf 'other\n' > "$over/other/file"
printf '{ inputs.sub = { url = "./sub"; flake = false; }; inputs.remote = { url = "path:%s"; flake = false; }; outputs = inputs: { pinInputs = inputs; }; }\n' \
  "$over/remote" > "$over/flake/flake.nix"
nix flake lock "${flags[@]}" --extra-experimental-features flakes "path:$over/flake" 2>/dev/null

overriddenCase() {
  local name="$1" expected="$2" out
  shift 2
  if out="$(nix eval "${flags[@]}" --extra-experimental-features flakes --json "path:$over/flake#pinInputs" "$@" \
    --apply "inputs: let lib = $lib_expr; s = lib.caisson.pins.flake inputs; in
      { sub = s.sub.pin.overridden; remote = s.remote.pin.overridden; }" 2>"$work/stderr")" \
    && [ "$out" = "$expected" ]; then
    printf 'ok   %s\n' "$name"
  else
    printf 'FAIL %s: evaluated to %s\n%s\n\n' "$name" "${out:-nothing}" "$(cat "$work/stderr")"
    failures=$((failures + 1))
  fi
}

overriddenCase "pins.flake reports no input as overridden when nothing replaces it" \
  '{"remote":false,"sub":false}'
overriddenCase "pins.flake reports a relative path input that --override-input replaced as overridden" \
  '{"remote":true,"sub":true}' \
  --override-input sub "path:$over/other" --override-input remote "path:$over/other"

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
  "caisson.nixpkgs: the package config \`elsewhere\` has no set for"

holds "mkTopPkgSet gives the set of the system of a localSystem" \
  "$elsewhere (top { localSystem = other; }).marker == other
     && (top { localSystem = { system = other; }; }).marker == other"

refuses "mkTopPkgSet refuses system and localSystem together" \
  "$elsewhere (top { system = other; localSystem = other; }).marker" \
  "caisson.nixpkgs: \`system\` and \`localSystem\` name the same platform"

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
elif grep -qF -- "caisson.nixpkgs: the package config \`elsewhere\` has no set for" <<< "$out"; then
  printf 'ok   %s\n' "$name"
else
  printf 'FAIL %s: the error does not name the missing set\n%s\n\n' "$name" "$out"
  failures=$((failures + 1))
fi

# The `self` of a flake-parts top configuration whose root is `roots.flake`
# of inputs that hold the `self` Nix gives a flake: its source
# information has the
# names of the source information Nix gives that flake, for a clean
# git flake, a dirty one, and a path flake. FLAKE_PARTS in the
# environment is the source of flake-parts.
selfFlake="$work/self-flake"
mkdir "$selfFlake"
printf '{ outputs = _: { }; }\n' > "$selfFlake/flake.nix"
git -C "$selfFlake" init -q
git -C "$selfFlake" add flake.nix
git -C "$selfFlake" commit -q -m init

selfNamesMatch="flakeRef: let
    nixSelf = builtins.getFlake flakeRef;
    base = lib.caisson-core.libManifest;
    composed = lib.caisson-core.mkLib {
      dependencies = {
        inherit (base.dependencies) nixpkgs-lib;
        flake-parts = /. + \"$FLAKE_PARTS\";
      };
      root = lib.caisson.roots.flake { self = nixSelf; } null;
      modules = _: base.modules;
      libOverlays = _: lib.filterAttrs (name: _: !(lib.hasPrefix \"caisson-core/\" name)) base.libOverlays;
    };
    top = composed.caisson.flake-parts.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule = { self, ... }: {
        systems = [ ];
        flake.names = builtins.attrNames self.sourceInfo;
      };
    };
  in top.names == builtins.attrNames nixSelf.sourceInfo"

NIX_CONFIG="extra-experimental-features = flakes" holds \
  "the self of a flake-parts top configuration has the source-info names Nix gives a clean git flake" \
  "($selfNamesMatch) \"git+file://$selfFlake\""

NIX_CONFIG="extra-experimental-features = flakes" holds \
  "the self of a flake-parts top configuration has the source-info names Nix gives a path flake" \
  "($selfNamesMatch) \"path:$selfFlake\""

printf 'x\n' > "$selfFlake/other"
git -C "$selfFlake" add other

NIX_CONFIG="extra-experimental-features = flakes" holds \
  "the self of a flake-parts top configuration has the source-info names Nix gives a dirty git flake" \
  "($selfNamesMatch) \"git+file://$selfFlake\""

# A copy of the default.nix of caisson beside a lock whose input
# `caisson-core` follows an input the lock does not have. default.nix
# reads the node of caisson-core as `pins.flake-compat` reads a lock,
# and its refusal names that reader.
source="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
defaultNix="$work/default-nix"
mkdir -p "$defaultNix/lib-overlays"
cp "$source/default.nix" "$source/systems.nix" "$defaultNix/"
cp -r "$source/lib-overlays/framework" "$defaultNix/lib-overlays/"
chmod -R u+w "$defaultNix"
printf '%s\n' '{"nodes":{"root":{"inputs":{"caisson-core":["nothing"]}}},"root":"root","version":7}' \
  > "$defaultNix/flake.lock"

NIX_CONFIG="extra-experimental-features = flakes" refuses \
  "the default.nix of caisson refuses a lock it cannot resolve as pins.flake-compat" \
  "(import (/. + \"$defaultNix\")).caisson" \
  "lib.caisson.pins.flake-compat: in \`$defaultNix/flake.lock\`, the input \`caisson-core\` follows"

# A file in a source in the store, as the record names it, on a store
# whose directory is not two levels deep: the path under the source,
# whatever the depth of `builtins.storeDir`.
positionInSource='(lib.caisson.integrations.positionAt "${builtins.storeDir}/0000-source/sub/a.nix" 1).file == "sub/a.nix"'
holds "positionAt names a file in a source relative to the source on the default store" \
  "$positionInSource"

storeFlags=("${flags[@]}")
flags+=(--store "dummy://?store=/opt/nix/store&read-only=false")
holds "positionAt names a file in a source relative to the source on a store in /opt/nix/store" \
  "builtins.storeDir == \"/opt/nix/store\" && $positionInSource"
flags=("${storeFlags[@]}")

if [ "$failures" -ne 0 ]; then
  printf '%d case(s) failed\n' "$failures"
  exit 1
fi
