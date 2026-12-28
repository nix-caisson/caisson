# SPDX-License-Identifier: MIT
#
# The root readers: a function per kind of tree that gives the `root`
# a `mkLib` call takes, the identity of the tree being built and where
# it is. Each takes the location of the tree last, as a path value, so
# a reader applied to everything before the path is a function of the
# path.
#
#   roots.flake self ./.    the root of a flake: `path` is the path
#                           given, and `outPath` and the revision
#                           fields are those of `self`
#   roots.git ./.           the root of a flakeless caisson top in a
#                           git working tree: its revision when clean,
#                           marked dirty otherwise
#   roots.mkRoot info ./.   a root built by hand from `info`, an
#                           attribute set that holds `outPath`,
#                           `dirty`, and the revision fields it has
#
# A root is { path; outPath; dirty; rev; shortRev; dirtyRev;
# dirtyShortRev; lastModified; lastModifiedDate; narHash; }. `path` is
# the location of the tree, a path value or null. `outPath` and the
# revision fields are the source-info fields a flake's `self` carries,
# each null where the reader has none. The names are fixed and the
# values lazy, and `path` is the path the reader was given, so reading
# it reads nothing else. Inside a flake's `outputs`, `self` is the
# outputs with the source information beside them, and Nix attribute
# sets are strict in their names, so reading any attribute of `self`
# needs the names of the outputs. A caisson top's output names come
# from its registries, which `mkLib` reads under `root.path`
# (`conventions`), so the location comes from the path at the call
# site and not from `self`.
#
# This file imports nothing: the flake of caisson reads the root of
# caisson with it before any library exists. Builtins only.
let

  # The source-info fields a flake's `self` carries beside `outPath`,
  # which a root keeps, so whatever read them from `self` reads them
  # from the root.
  rootFields = [
    "rev"
    "shortRev"
    "dirtyRev"
    "dirtyShortRev"
    "lastModified"
    "lastModifiedDate"
    "narHash"
  ];

  # A root from `info` at `path`: `outPath` and every field of
  # `rootFields` read lazily from `info`, null where `info` has none,
  # `dirty` false where `info` has none, and `path`, refused when it is
  # neither a path value nor null.
  mkRoot =
    info: path:
    {
      path =
        if path == null || builtins.isPath path then
          path
        else
          builtins.throw ''
            caisson:roots takes the location of the tree as a path value, such as
            `./.`, or null, but got a ${builtins.typeOf path}.
          '';
      outPath = info.outPath or null;
      dirty = info.dirty or false;
    }
    // builtins.listToAttrs (
      builtins.map (name: {
        inherit name;
        value = info.${name} or null;
      }) rootFields
    );

  # The root of a flake: `path` as given, and `outPath`, `dirty` and the
  # revision fields from `self`, each read when it is read. The info is
  # built with fixed names, so building the root does not ask which
  # attributes `self` has.
  flake =
    self: path:
    mkRoot (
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

  # The root of a flakeless caisson top whose tree is in a git working
  # tree, at the top of it or in a directory below. It needs an impure
  # evaluation, as `nix-build` of a default.nix is, since the working
  # tree is not locked. The whole working tree is fetched, as git
  # tracks it, and the revision and the other fields are those of the
  # working tree, as the `self` of a flake in a subdirectory carries
  # them; `outPath` is the directory in the fetched tree, and `path`
  # the directory in the working tree. A directory that is in no git
  # working tree has no revision to name, and its root is the
  # directory, as both `path` and `outPath`.
  git =
    dir:
    let
      tree = workingTreeOf dir;
      fetched = builtins.fetchGit tree.top;
      outPath = fetched.outPath + tree.below;
      zeros = "0000000000000000000000000000000000000000";
      clean = fetched ? rev && fetched.rev != zeros;
    in
    if tree == null then
      mkRoot {
        outPath = dir;
      } dir
    else if !builtins.pathExists outPath then
      builtins.throw ''
        caisson:roots.git reads `${builtins.toString dir}`, which is in the git
        working tree `${builtins.toString tree.top}` and holds no file git tracks
        there. Add its files to git (`git add`).
      ''
    else
      mkRoot (
        (
          if clean then
            fetched
          else
            builtins.removeAttrs fetched [
              "rev"
              "shortRev"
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
