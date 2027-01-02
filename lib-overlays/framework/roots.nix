# SPDX-License-Identifier: MIT
#
# The root readers: a function per kind of tree that gives the `root`
# a `mkLib` call takes, the identity of the tree being built and where
# it is. Each takes the location of the tree last, as a path value, so
# a reader applied to everything before the path is a function of the
# path. The readers `flake`, `git`, and `mkRoot` carry doc comments
# below.
#
# A root is { path; outPath; dirty; rev; shortRev; revCount; dirtyRev;
# dirtyShortRev; lastModified; lastModifiedDate; narHash; submodules; }.
# `path` is the location of the tree, a path value or null. `outPath`
# and the revision fields are the source-info fields a flake's `self`
# carries. `outPath` is never null, and each revision field is null
# where the reader has none. The names are fixed and the values lazy.
# `path` is the path the reader was given. Forcing it through
# `roots.flake` or `roots.mkRoot` forces nothing else. `roots.git` looks
# for a git working tree that contains the path, and fetches it where
# there is one, before it gives any field. Inside a flake's `outputs`,
# `self` is the outputs with the source information beside them, and
# Nix attribute sets are strict in their names, so forcing any
# attribute of `self` needs the names of the outputs. A top configuration's output names come
# from its registries, which `mkLib` fills from the directories under
# `root.path` (`conventions`), so the location comes from the path given
# in the call and not from `self`.
#
# This file imports nothing: the flake of caisson builds the root of
# caisson with it before any library exists. Builtins only.
let

  # The source-info fields a flake's `self` carries beside `outPath`,
  # which a root keeps, so whatever took them from `self` takes them
  # from the root.
  rootFields = [
    "rev"
    "shortRev"
    "revCount"
    "dirtyRev"
    "dirtyShortRev"
    "lastModified"
    "lastModifiedDate"
    "narHash"
    "submodules"
  ];

  # A root from `info` at `path`: `outPath` and every field of
  # `rootFields` taken lazily from `info`, null where `info` has none,
  # `dirty` false where `info` has none, and `path`, refused when it is
  # neither a path value nor null. The refusal of `path` names `reader`,
  # the root reader that was given it. `info` without `outPath` is
  # refused, and an `outPath` that is null is refused when it is forced,
  # so the root of a flake does not force `self.outPath` while the
  # flake's outputs are computed.
  rootOf =
    reader: info: path:
    if !(builtins.isAttrs info && info ? outPath) then
      builtins.throw ''
        lib.caisson.roots.mkRoot takes the info of the tree as an attribute set that
        holds `outPath`, the location of the tree, but got ${
          if builtins.isAttrs info then
            "a set without `outPath`"
          else
            "${if builtins.isInt info then "an" else "a"} ${builtins.typeOf info}"
        }.
      ''
    else
      {
        path =
          if path == null || builtins.isPath path then
            path
          else
            builtins.throw ''
              lib.caisson.${reader} takes the location of the tree as a path value, such
              as `./.`, or null, but got ${if builtins.isInt path then "an" else "a"} ${builtins.typeOf path}.
            '';
        outPath =
          if info.outPath == null then
            builtins.throw ''
              lib.caisson.roots.mkRoot takes the info of the tree with `outPath`, the
              location of the tree, as a path or a string, but its `outPath` is null.
            ''
          else
            info.outPath;
        dirty = info.dirty or false;
      }
      // builtins.listToAttrs (
        builtins.map (name: {
          inherit name;
          value = info.${name} or null;
        }) rootFields
      );

  # The info is built with fixed names, so building the root does not
  # force the attribute names of `self`. A flake that passes its `self` in
  # place of its `inputs` gets the refusal from the fields taken through
  # `self`: testing whether `self` holds `self` needs the names of the
  # flake's outputs, and `mkLib` uses `path` while it computes them.
  /**
    The root of a flake, the `root` argument that `mkLib` takes, from
    `outputs` in the `flake.nix` in the directory `path`.

    `path` is the path given. `outPath`, `dirty`, and the revision fields
    are taken from `inputs.self` when they are forced, so forcing `path`
    forces nothing of `inputs`. When `inputs` is not a set that contains
    `self`, `roots.flake` refuses it when `outPath`, `dirty`, or a
    revision field is forced. The error names `inputs.self`. The root has
    the fields that [`roots`](lib.md#roots) describes.

    The location comes from `path`, not from `self`. In a flake, `self`
    is the outputs with the source information beside them. A Nix
    attribute set is strict in its names, so forcing any attribute of
    `self` needs the output names. A top configuration's output names come
    from its registries, so registries filled through `self.outPath` would
    make the outputs depend on themselves, and the evaluation would fail
    with infinite recursion.

    # Inputs

    `inputs`

    : The set that `outputs` receives, as in
      `outputs = inputs@{ ... }: ...`.
      [`pins.flake`](lib-caisson.md#lib.caisson.pins.flake) takes the
      same set.

    `path`

    : The flake's directory, as a path value such as `./.`, or
      null.

    # Type

    ```
    flake :: AttrSet -> Null | Path -> AttrSet
    ```

    # Examples

    ```nix
    # flake.nix outputs
    root = caisson.lib.caisson.roots.flake inputs ./.;
    ```
  */
  flake =
    inputs: path:
    let
      self =
        if !(builtins.isAttrs inputs && inputs ? self) then
          builtins.throw ''
            lib.caisson.roots.flake takes the inputs that a flake's `outputs` function
            receives, and takes the revision from `inputs.self`, but got
            ${
              if builtins.isAttrs inputs then
                "a set without `self`"
              else
                "${if builtins.isInt inputs then "an" else "a"} ${builtins.typeOf inputs}"
            }.
            Pass the `inputs` of `outputs = inputs@{ ... }: ...`.
          ''
        else
          inputs.self;
    in
    rootOf "roots.flake" (
      {
        outPath = self.outPath;
        dirty = self ? dirtyRev;
      }
      // builtins.listToAttrs (
        builtins.map (name: {
          inherit name;
          value = self.${name} or null;
        }) rootFields
      )
    ) path;

  /**
    A root built by hand, the `root` argument that `mkLib` takes, with
    `path` and the fields that `info` gives. A root reader that caisson
    does not ship can use `roots.mkRoot`.

    The root has the fields that [`roots`](lib.md#roots) describes. Each
    field that `info` lacks is null, except `dirty`, which is false.
    The root leaves out every other attribute of `info`.
    `roots.mkRoot` refuses `info` that contains no `outPath`. It also
    refuses an `outPath` that is null when it is forced, and a `path` that
    is neither a path value nor null.

    # Inputs

    `info`

    : The tree's source information. It contains `outPath`, and it may
      contain `dirty` and the revision fields.

    `path`

    : The tree's location, as a path value, or null.

    # Type

    ```
    mkRoot :: { outPath :: Path | String; ... } -> Null | Path -> AttrSet
    ```

    # Examples

    ```nix
    root = lib.caisson.roots.mkRoot {
      outPath = src;
      rev = "0123456789abcdef0123456789abcdef01234567";
    } ./.;
    ```
  */
  mkRoot = rootOf "roots.mkRoot";

  # The git working tree that holds `dir`: the nearest of `dir` and the
  # directories above it with a `.git` (a directory, or the file of a
  # linked worktree or a submodule), as { top; below; }, `below` being
  # the path of `dir` under `top` ("" for `dir` itself, "/sub" below
  # it). Null where none of them has one.
  workingTreeOf =
    dir:
    let
      up =
        path: below:
        if builtins.pathExists (path + "/.git") then
          {
            top = path;
            inherit below;
          }
        else if builtins.dirOf path == path then
          null
        else
          up (builtins.dirOf path) ("/" + builtins.baseNameOf path + below);
    in
    up dir "";

  /**
    The root of a top configuration without a flake whose tree is in a git
    working tree, the `root` argument that `mkLib` takes. The directory
    may be the top of the working tree or a directory below it.

    `roots.git` needs an impure evaluation, as `nix-build` of a
    `default.nix` is, since the working tree is not locked. It fetches
    the whole working tree as git tracks it, so a file that git does not
    track is not in the copy. The revision and the other fields come
    from the working tree, as they do in the `self` of a flake in a
    subdirectory. `outPath` is the directory in the fetched copy, and
    `path` is the directory in the working tree. The root has the fields
    that [`roots`](lib.md#roots) describes.

    A clean working tree gives its revision. A dirty working tree gives
    `dirty = true` and `dirtyRev`, and its `rev`, `shortRev`, and
    `revCount` are null, since a dirty git flake's `self` has none of
    them. For a directory outside any git working tree,
    `roots.git` gives the directory as both `path` and `outPath`, with no
    revision. `roots.git` refuses a value that is not a path value. It
    also refuses a directory that contains no file git tracks, and that
    error says to run `git add`.

    # Inputs

    `dir`

    : The top configuration's directory, as a path value such as `./.`.

    # Type

    ```
    git :: Path -> AttrSet
    ```

    # Examples

    ```nix
    # a top configuration without a flake, in a git working tree
    root = caisson.lib.caisson.roots.git ./.;
    ```
  */
  git =
    dir:
    let
      tree = workingTreeOf dir;
      fetched = builtins.fetchGit tree.top;
      outPath = fetched.outPath + tree.below;
      zeros = "0000000000000000000000000000000000000000";
      clean = fetched ? rev && fetched.rev != zeros;
    in
    if !builtins.isPath dir then
      builtins.throw ''
        lib.caisson.roots.git takes the location of the tree as a path value, such
        as `./.`, but got ${if builtins.isInt dir then "an" else "a"} ${builtins.typeOf dir}.
      ''
    else if tree == null then
      rootOf "roots.git" {
        outPath = dir;
      } dir
    else if !builtins.pathExists outPath then
      builtins.throw ''
        lib.caisson.roots.git reads `${builtins.toString dir}`, which is in the git
        working tree `${builtins.toString tree.top}` and holds no file git tracks
        there. Add its files to git (`git add`).
      ''
    else
      rootOf "roots.git" (
        (
          if clean then
            fetched
          else
            builtins.removeAttrs fetched [
              "rev"
              "shortRev"
              "revCount"
            ]
        )
        // {
          inherit outPath;
          dirty = !clean;
        }
      ) dir;

in
{
  inherit flake git mkRoot;
}
