# SPDX-License-Identifier: MIT
#
# The pin readers: a function per pin system that reads its files into
# the dependencies, the pinned source trees a project is built from,
# each carrying the identity its pin files record. Each reader returns
# the dependencies by name, the set `mkLib` takes as `dependencies`.
# Everything caisson does with a dependency is the same under every pin
# system; a reader is the whole of what a pin system contributes. The
# `root` of a top configuration comes from the root readers (../roots.nix).
# The readers `flake`, `flake-compat`, and `npins` carry doc comments
# at the end of this file.
#
# A source is the tree as its pin system hands it over (a flake input
# keeps its outputs, a fetched tree is { outPath; ... }), so it stands
# wherever an input stood, plus `pin`, the record of how it is pinned:
#
#   pin.system     "flake" (from either flake reader) or "npins"; the
#                  writer that moves the source follows from it
#   pin.files      { refs; revisions; }: the file holding the ref and
#                  the file holding the revision, relative to `pin.dir`
#                  when present and to the root of the source tree otherwise
#   pin.dir        the directory holding the pin files, as a path, for
#                  a reader given a directory; the root is not known to
#                  the reader, so relativizing happens where both are
#   pin.url        the ref as the pin files write it; for a flake input
#                  its lock does not name, such as every input of a
#                  flake with no flake.lock in its source, the ref its
#                  flake.nix declares, an input taken from a formal
#                  argument of `outputs` being an indirect ref to its
#                  name. Null for an input that follows the flake
#                  itself, for a `follows` that the lock does not name
#                  and that steps into the inputs of an input, and for
#                  an input that flake.nix neither declares nor names
#                  as a formal argument of `outputs`, such as a
#                  hand-wired input
#   pin.rev, pin.narHash, pin.lastModified
#                  the identity of the tree, where the pin system
#                  records it
#   pin.follows    flake readers: for an input declared as a `follows`,
#                  the path of input names it follows from the root; its
#                  tree and identity are those of the input it lands on,
#                  and it has no lock entry to move. Read from
#                  flake.nix for an input the lock does not name. Null
#                  for every other input.
#
# The names of a flake input's `pin` are fixed and its values lazy, as
# with the fields of a root (../roots.nix), since `pins.flake` reads the
# lock from `self`.
#   pin.overridden `pins.flake` and `pins.npins`: the resolved tree
#                  differs from the pin files (an `--override-input`
#                  was passed, a lock Nix did not rewrite records
#                  another ref than flake.nix declares, or
#                  NPINS_OVERRIDE_<name> is set), so `pin.url`
#                  describes the pin files, not the tree.
#                  `pins.flake` compares the narHash of the tree with
#                  the lock, and for a relative `path:` input with the
#                  narHash of the tree of the flake that declares it, so
#                  an input the lock does not name is never overridden,
#                  nor is a relative input whose enclosing tree has no
#                  narHash in the lock or in `self`
#
# This file is the readers themselves, an attribute set, and imports
# nothing but the two files beside it: the flake of caisson uses it to
# read its pins before any library exists. Builtins only.
let

  flakeLock = builtins.import ./flake-lock.nix;
  npins = builtins.import ./npins.nix;

  present =
    names: attrs:
    builtins.listToAttrs (
      builtins.concatMap (
        n:
        if attrs ? ${n} then
          [
            {
              name = n;
              value = attrs.${n};
            }
          ]
        else
          [ ]
      ) names
    );

  identity = present [
    "rev"
    "narHash"
    "lastModified"
  ];

  flakeFiles = {
    refs = "flake.nix";
    revisions = "flake.lock";
  };

  # The part of a flake input's `pin` that its lock records: the ref and,
  # for a `follows`, the path it follows (null otherwise). The names are
  # fixed and the values lazy, since `pins.flake` reads the lock from
  # `self`, which the flake's outputs cannot force while they are being
  # computed. `descriptor` is null for an input the lock does not name,
  # and `declared` is the same part as `flake.nix` declares it
  # (`fromDeclaration`), which stands for such an input; `pins.flake-compat`
  # names every input from the lock and passes null. An input that
  # follows the flake itself lands on the root node, which records no
  # ref, so its `url` is null. `render` writes a ref as a string:
  # `pins.flake` renders with the evaluator's renderer where it has
  # one (`flakeLock.refToString`), and `pins.flake-compat`, which reads
  # a lock without the flakes feature, renders the ref itself
  # (`flakeLock.renderRef`). The evaluator's renderer exists with the
  # flakes feature off, and calling it then fails with an error that
  # `builtins.tryEval` does not catch.
  fromLock = render: declared: descriptor: {
    url =
      if descriptor == null then
        declared.url
      else if descriptor.original == { } then
        null
      else
        render descriptor.original;
    follows = if descriptor == null then declared.follows else descriptor.follows or null;
  };

  # The ref and the `follows` path of the input `name`, as the input
  # declarations of the flake's `flake.nix` give them (`declarations`,
  # null when the flake has no `flake.nix`). They stand for an input the
  # lock does not name: every input of a flake evaluated with no
  # `flake.lock` in its source, which Nix locks in memory. The ref is
  # the declared ref attributes where the declaration has a `type`,
  # `url` among them, or else the declared `url`, written as Nix writes
  # it in a lock (a relative path as a `path:` ref). An input
  # declared with neither, such as one taken from a formal argument of
  # `outputs`, is an indirect ref to its name, as Nix resolves it. An
  # input that `flake.nix` neither declares nor names as a formal
  # argument of `outputs` has neither a ref nor a path. A
  # `follows` is the declared path split at `/`. Its ref is the ref of
  # the input it lands on when that is an input of the flake. It is
  # null when the path steps into the inputs of an input, which
  # `flake.nix` does not declare, or lands on the flake itself.
  fromDeclaration =
    declarations: name:
    let
      resolve =
        seen: name:
        let
          declared = declarations.${name};
          follows =
            if declared ? follows then
              builtins.filter (step: builtins.isString step && step != "") (builtins.split "/" declared.follows)
            else
              null;
          target = builtins.head follows;
          url =
            if follows != null then
              if builtins.length follows == 1 && !builtins.elem target seen then
                (resolve (seen ++ [ target ]) target).url
              else
                null
            else if declared ? type then
              # A declaration with a `type` is taken as ref attributes,
              # its `url` among them, as Nix takes it.
              flakeLock.refToString (
                builtins.removeAttrs declared [
                  "inputs"
                  "flake"
                  "follows"
                ]
              )
            else if declared ? url then
              # A relative path (`./sub`, `../sub`, `.`) is a `path:`
              # ref, which is how Nix parses and locks it, written as it
              # is declared. Another ref is parsed and rendered by the
              # evaluator: declarations are parsed by `pins.flake` alone,
              # which runs with the flakes feature.
              if builtins.substring 0 1 declared.url == "." then
                "path:" + declared.url
              else if builtins ? parseFlakeRef then
                flakeLock.refToString (builtins.parseFlakeRef declared.url)
              else
                declared.url
            else
              flakeLock.refToString {
                type = "indirect";
                id = name;
              };
        in
        if declarations == null || !(declarations ? ${name}) then
          {
            url = null;
            follows = null;
          }
        else
          {
            inherit url follows;
          };
    in
    resolve [ name ] name;

  # A reader of the directory `dir`, `read`, whose argument is checked
  # first: a path value, or an absolute path as a string, such as the
  # string `"${src}"` of a fetched tree. Any other value is refused with
  # the name of the reader, what the directory holds, and `example`.
  readsDirectory =
    reader: holds: example: read: dir:
    if builtins.isPath dir || (builtins.isString dir && builtins.substring 0 1 dir == "/") then
      read dir
    else
      builtins.throw ''
        lib.caisson.${reader} takes the directory that holds ${holds} as a path value,
        such as `${example}`, or as an absolute path in a string, but got ${
          if builtins.isString dir then
            "the relative path `${dir}` in a string"
          else
            "${if builtins.isInt dir then "an" else "a"} ${builtins.typeOf dir}"
        }.
      '';

  /**
    Reads the inputs that the Nix flake evaluator resolved for the flake
    being evaluated into the dependencies that `mkLib` takes. These are
    the `inputs` that the flake's `outputs` function receives, with any
    `--override-input` applied.

    `pins.flake` reads the lock from `self`, so `inputs` contains `self`.
    Each dependency is the flake input as Nix gives it, with its outputs,
    and `pin`, the record of how it is pinned that
    [`pins`](lib.md#pins) describes. A flake input's `pin` has the
    fixed names `system`, `files`, `overridden`, `url`, and `follows`,
    since asking which attributes `self` has forces the outputs being
    computed. `pin.url` and `pin.follows` are null where they do not
    apply. `rev`, `narHash`, and `lastModified` appear in the `pin` when
    the input has them.

    For an input that the lock does not name, `pin.url` is the ref that
    `flake.nix` declares. That is every input when the flake source contains
    no `flake.lock`, as when Nix locks the flake in memory with
    `--no-write-lock-file`. `pins.flake` compares each source tree's
    narHash with the lock to set `pin.overridden`. It resolves
    follows paths as
    [`pins.flake-compat`](lib-caisson.md#lib.caisson.pins.flake-compat)
    does.

    `pins.flake` refuses a value that is not an attribute set, and it
    refuses `inputs` without `self` when it reads the lock.

    # Inputs

    `inputs`

    : The `inputs` that the flake's `outputs` function receives.

    # Type

    ```
    flake :: AttrSet -> AttrSet
    ```

    # Examples

    ```nix
    # flake.nix outputs
    dependencies = caisson.lib.caisson.pins.flake inputs;
    ```
  */
  flake =
    inputs:
    if builtins.isAttrs inputs then
      flakeInputs inputs
    else
      builtins.throw ''
        lib.caisson.pins.flake takes the inputs a flake's `outputs` receives, as an
        attribute set, but got ${
          if builtins.isInt inputs then "an" else "a"
        } ${builtins.typeOf inputs}. Pass the `inputs` of
        `outputs = inputs@{ ... }: ...`.
      '';

  flakeInputs =
    inputs:
    let
      self =
        inputs.self or (builtins.throw ''
          lib.caisson.pins.flake takes the inputs a flake's `outputs` receives,
          `self` included; it reads the lock from `self`. For a flake.nix and
          flake.lock pair Nix does not evaluate, use pins.flake-compat.
        '');
      lock = flakeLock.readLock self.outPath;
      context = {
        reader = "pins.flake";
        file = "${builtins.toString self.outPath}/flake.lock";
      };
      descriptors =
        if lock == null then
          { }
        else
          flakeLock.descriptors context (flakeLock.checkVersion "pins.flake" lock);
      # The narHash of the tree that the lock node `key` lies in, as the
      # lock records it: the narHash of its `locked` attrs, or for a
      # relative `path:` node, which lies inside the flake that declares
      # it, the narHash of the tree of that flake, the root node being
      # `self`. Null where the lock or `self` records none. Nix gives a
      # relative input the source information of the flake that
      # declares it, so an input that no `--override-input` replaced has
      # this narHash.
      treeHashOf =
        key:
        let
          node = lock.nodes.${key};
          locked = node.locked or { };
          relative = (locked.type or null) == "path" && builtins.substring 0 1 (locked.path or "/") != "/";
          parentKey = builtins.foldl' (
            holder: name: flakeLock.resolveInput context lock holder name
          ) lock.root (node.parent or [ ]);
        in
        if key == lock.root then
          self.narHash or null
        else if relative then
          treeHashOf parentKey
        else
          locked.narHash or null;
      # The input declarations of the flake's `flake.nix`, imported by path
      # only where the lock does not name an input. Nix also takes an
      # input from each formal argument of `outputs` other than `self`
      # that `inputs` does not declare, as an input declared with no
      # ref, so each such argument is declared as `{ }`.
      declarations =
        let
          file = self.outPath + "/flake.nix";
          flake = builtins.import file;
          formals = builtins.removeAttrs (builtins.functionArgs (flake.outputs or (_: { }))) [ "self" ];
        in
        if builtins.pathExists file then
          builtins.mapAttrs (_: _: { }) formals // flake.inputs or { }
        else
          null;
      # An input handed over as a bare path or store-path string, as a
      # hand-wired flake or `callConsumerFlake`'s pool may pass it, is
      # a tree with that out path.
      sourceOf =
        name: raw:
        let
          input = if builtins.isAttrs raw then raw else { outPath = raw; };
          descriptor = descriptors.${name} or null;
          lockedHash = if descriptor == null then null else treeHashOf descriptor.node;
        in
        input
        // {
          pin = {
            system = "flake";
            files = flakeFiles;
            overridden = lockedHash != null && input ? narHash && input.narHash != lockedHash;
          }
          // identity input
          // fromLock flakeLock.refToString (fromDeclaration declarations name) descriptor;
        };
    in
    builtins.mapAttrs sourceOf (builtins.removeAttrs inputs [ "self" ]);

  flake-compat =
    dir:
    let
      context = {
        reader = "pins.flake-compat";
        file = "${builtins.toString dir}/flake.lock";
      };
      lock =
        let
          raw = flakeLock.readLock dir;
        in
        if raw == null then
          builtins.throw ''
            lib.caisson.pins.flake-compat reads `${builtins.toString dir}/flake.lock`, which does
            not exist. Lock the flake (`nix flake lock` in that directory).
          ''
        else
          flakeLock.checkVersion "pins.flake-compat" raw;
      # Every node of the lock as flake-compat makes it: a flake node is
      # the flake, its `outputs` applied to its inputs and itself,
      # decorated with `inputs`, `outputs`, `sourceInfo`, `outPath` and
      # `_type`, as Nix hands a flake input over; a `flake = false` node
      # is its source tree. Nodes resolve lazily, so an input's inputs
      # are fetched and evaluated only when forced.
      #
      # A relative `path:` node lies inside the flake that declares it,
      # the node its `parent` path of input names lands on from the root
      # node, and is located relative to that flake's tree, as
      # flake-compat locates it. It takes the `sourceInfo` of the flake
      # that declares it, with the `narHash`, `lastModified` and `rev`
      # of that flake where it has them, as Nix's `call-flake.nix`
      # gives it. A relative `path:` node of the flake
      # itself lies inside the directory, so it is located as a path
      # value and never coerced to a store path: the read stays valid
      # under read-only evaluation (`nix flake check --no-build`). Every
      # other node is fetched from its locked attrs, which read-only
      # evaluation allows. The root node is the flake in the directory,
      # located there. An input that follows the flake itself,
      # `follows = ""`, lands on it, and its `outputs` are evaluated only
      # where such an input is forced.
      nodes = builtins.mapAttrs (
        key: node:
        let
          locked = node.locked or { };
          relative = (locked.type or null) == "path" && builtins.substring 0 1 (locked.path or "/") != "/";
          parentKey = builtins.foldl' (
            holder: name: flakeLock.resolveInput context lock holder name
          ) lock.root (node.parent or [ ]);
          sourceInfo =
            if key == lock.root then
              { outPath = dir; }
            else if relative then
              nodes.${parentKey}.sourceInfo
            else
              builtins.fetchTree ((node.info or { }) // builtins.removeAttrs locked [ "dir" ]);
          subdir = locked.dir or "";
          outPath =
            if relative then
              nodes.${parentKey}.outPath + (if locked.path == "" then "" else "/${locked.path}")
            else
              sourceInfo.outPath + (if subdir == "" then "" else "/" + subdir);
          inputs = builtins.mapAttrs (
            name: _spec: nodes.${flakeLock.resolveInput context lock key name}.result
          ) (node.inputs or { });
          outputs = (builtins.import (outPath + "/flake.nix")).outputs (inputs // { self = result; });
          result =
            if node.flake or true then
              outputs
              // sourceInfo
              // {
                inherit
                  outPath
                  inputs
                  outputs
                  sourceInfo
                  ;
                _type = "flake";
              }
            else
              sourceInfo // { inherit outPath sourceInfo; };
        in
        {
          inherit result sourceInfo outPath;
        }
      ) lock.nodes;
      # A source is the input itself with `pin` beside its outputs; the
      # identity comes from the lock and the fetched tree.
      sourceOf =
        _name: descriptor:
        nodes.${descriptor.node}.result
        // {
          pin = {
            system = "flake";
            files = flakeFiles;
            inherit dir;
          }
          // identity (descriptor.locked // nodes.${descriptor.node}.sourceInfo)
          // fromLock flakeLock.renderRef null descriptor;
        };
    in
    builtins.mapAttrs sourceOf (flakeLock.descriptors context lock);

  npinsReader =
    dir:
    let
      file = dir + "/sources.json";
      data =
        if builtins.pathExists file then
          builtins.fromJSON (builtins.readFile file)
        else
          builtins.throw "lib.caisson.pins.npins reads `${builtins.toString file}`, which does not exist.";
      # A pin that NPINS_OVERRIDE_<name> replaces is the local tree,
      # unfetched, and its `pin` keeps the ref and the hash that
      # sources.json records but not the identity of a tree it no
      # longer describes.
      sourceOf =
        name: descriptor:
        let
          replacement = npins.override name;
          overridden = replacement != null;
        in
        (if overridden then replacement else npins.fetch descriptor)
        // {
          pin = {
            system = "npins";
            files = {
              refs = "sources.json";
              revisions = "sources.json";
            };
            inherit dir overridden;
            inherit (descriptor) url hash;
          }
          // (
            if overridden then
              { }
            else
              present [
                "rev"
                "narHash"
              ] descriptor
          );
        };
    in
    builtins.mapAttrs sourceOf (npins.describe "pins.npins" data);

in
{
  inherit flake;
  /**
    Reads the `flake.lock` beside a `flake.nix` in a directory into the
    dependencies that `mkLib` takes, resolving it as flake-compat does. A
    flake-parts partition can take its subflake inputs from this reader
    when the subflake has a separate lock file.

    Each dependency has `pin`, the record of how it is pinned that
    [`pins`](lib.md#pins) describes. As in Nix, a relative path input
    has the source information of the flake that declares it. It has
    that flake's `narHash`, `lastModified`, and `rev` where that flake
    has them. For a relative path input that the flake in the
    directory declares, the reader has no source information beyond the
    directory, so the input's `sourceInfo` is `{ outPath = dir; }`. Its
    `outPath` is the input's path under that directory, such as
    `dir + "/sub"`. The reader evaluates the flake's `outputs` only for
    an input that follows the flake in the directory. That input is the
    flake, with its `outputs`, as in flake-compat.

    `pins.flake` and `pins.flake-compat` resolve follows paths in a lock
    the same way. A follows path that steps into an input that does not
    exist throws an error, and so do follows paths that form a cycle.
    Each error names the input and the lock file. The Nix flake evaluator
    does not evaluate that `flake.nix` and `flake.lock`, so no
    `--override-input` applies to them. The reader works under read-only
    evaluation, such as `nix flake check --no-build`.

    The reader takes the directory as a path value or as an absolute path
    in a string. For a fetched tree `src`, `"${src}"` is such a string.
    It refuses any other value, including a relative path in a string,
    and the error names the reader.

    # Inputs

    `dir`

    : The directory that contains `flake.nix` and `flake.lock`.

    # Type

    ```
    flake-compat :: Path | String -> AttrSet
    ```

    # Examples

    Test-only pins beside the flake's pins:

    ```nix
    dependencies =
      lib.caisson.pins.flake-compat
        lib.caisson.evalDataDirs.flake-pins.dev-dependencies;
    ```
  */
  flake-compat = readsDirectory "pins.flake-compat" "flake.nix and flake.lock" "./." flake-compat;
  /**
    Reads the `sources.json` that npins writes in a directory into the
    dependencies that `mkLib` takes.

    `pins.npins` reads `sources.json` format 8. It fetches each pin as
    the `default.nix` that npins 0.5.1 and later generate does, so each
    pin has the store path that `default.nix` gives it. A `Url` or
    `MutableUrl` pin with `unpack = false` and a PyPi pin are fetched as
    files, under the store name `source`. The reader refuses Container
    pins, which need nixpkgs. Each dependency has `pin`, the record
    of how it is pinned that [`pins`](lib.md#pins) describes.

    Like that `default.nix`, the reader replaces a pin with a local path
    when the environment variable `NPINS_OVERRIDE_<name>` is set. In
    `<name>`, each byte of the pin name that is not an ASCII letter or
    digit is written as `_`, so a non-ASCII character gives one `_` per
    byte. The pin `my-lib.v2` is replaced by `NPINS_OVERRIDE_my_lib_v2`.
    An absolute value is the path itself. Any other value is relative to
    the directory in `PWD`. The pin is not fetched. The dependency is
    `{ outPath; pin; }`, with `outPath` the local path as a path value.
    Reading `outPath` traces
    `Overriding path of "<name>" with "<path>" due to set "NPINS_OVERRIDE_<name>"`,
    as npins does. For a replaced pin, `pin` has `overridden = true`,
    keeps `url` and `hash` from `sources.json`, and has no `rev` or
    `narHash`. A pure evaluation reads no environment variable, so the
    override takes an impure evaluation, such as `nix-build` or
    `nix eval --impure`.

    The reader takes the directory as a path value or as an absolute path
    in a string. It refuses any other value, including a relative path in
    a string, and the error names the reader.

    # Inputs

    `dir`

    : The directory that contains `sources.json`.

    # Type

    ```
    npins :: Path | String -> AttrSet
    ```

    # Examples

    A top configuration without a flake, pinned with npins:

    ```nix
    dependencies = caisson.lib.caisson.pins.npins ./npins;
    ```
  */
  npins = readsDirectory "pins.npins" "npins' sources.json" "./npins" npinsReader;
}
