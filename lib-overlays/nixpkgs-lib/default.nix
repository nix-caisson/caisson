# SPDX-License-Identifier: MIT
#
# The nixpkgs-lib integration: it brings the library of nixpkgs
# (`lib.mkOption`, `lib.evalModules`, `lib.types` and the rest) into a
# composed library. caisson-core composes a library out of entries and
# knows no ecosystem; this file is where a caisson composition learns
# which sources carry nixpkgs' library and where it sits in them.
#
# What it does: it finds the source that supplies the library and
# merges that source's `lib` into the composed library, as the source
# fixes it.
#
# The source is the source the composition supplies for the part
# `nixpkgs-lib`: the nixpkgs.lib mirror, a source tree holding nixpkgs' `lib`
# directory such as a nixpkgs checkout, or that directory. The library
# is a part of the nixpkgs stack separate from the package set and from
# the NixOS module collection, each supplied from a separate key, so a
# flake that takes the library from its nixpkgs checkout names that
# checkout under `nixpkgs-lib` as well. What a composition supplies for
# a part is the `<name>` its `defaultEcosystemSrc` function returns,
# else the source it pins under that exact name.
#
# The source is read from `prev.caisson-core.ecosystemSrc`, which
# caisson-core publishes in the first layers of a library from the
# arguments of the mkLib call. So this entry loads the nixpkgs library
# of the composition it is composed into: composed in a flake that
# takes caisson as a project, it reads the source that flake declares,
# and the pin of caisson plays no part. It has to be `prev`: the names
# this entry adds come from the source, so the source cannot be read
# out of the fixpoint those names are part of.
#
# With no source, or a source that holds no library, the entry fails
# where it is composed, naming the two declarations that supply the
# source: `defaultEcosystemSrc` and the `nixpkgs-lib` dependency.
#
# nixpkgs' lib/default.nix builds its fixpoint with a bootstrap
# makeExtensible that exposes `extend` only, no `__unfix__`, so the
# library cannot be re-tied over the composed fixpoint here. An
# overlay composed later overrides a name for readers of the composed
# library, and not for upstream's internal references.
#
# An overlay that calls nixpkgs' functions through the composed
# library imports this entry by the key `nixpkgs-lib`, so composing
# that overlay composes this. A flake outside caisson imports it from
# the caisson source tree, as it imports `integrations`, where `caisson`
# is the flake input of that flake:
#
#   (mkLibOverlay (caisson.outPath + "/lib-overlays/nixpkgs-lib"))
#   // { key = "nixpkgs-lib"; }
{ ... }:
{
  imports = [ ];
  overlay =
    _final: prev:
    let
      # Null for every name in a library that caisson-core's entries
      # are not part of.
      supplied = (prev.caisson-core or { }).ecosystemSrc or (_name: null);
      src = supplied "nixpkgs-lib";
      root =
        if src == null then
          builtins.throw ''
            caisson: the `nixpkgs-lib` entry has no source. Pin a source named
            exactly `nixpkgs-lib` in the `dependencies` passed to mkLib: the
            nixpkgs.lib mirror (`inputs.nixpkgs-lib.url =
            "github:nix-community/nixpkgs.lib";`), or the nixpkgs checkout of
            the flake (`inputs.nixpkgs-lib.follows = "nixpkgs";`).
            Or return a source as `nixpkgs-lib` from the `defaultEcosystemSrc` function
            of the mkLib call (`defaultEcosystemSrc = dependencies: { nixpkgs-lib =
            dependencies.nixpkgs; };`).
          ''
        else if refusal != null then
          builtins.throw refusal
        else
          "${src}";
      refusal = builtins.import ../integrations/check-ecosystem-src.nix {
        context = "caisson";
        key = "nixpkgs-lib";
        what = "the library";
        source = "the source the composition supplies";
        # The composition supplies the source from the arguments of the
        # mkLib call, so the `ecosystemSrc` of a configuration does
        # not select it. The `nixpkgs-lib` that `defaultEcosystemSrc`
        # returns is taken before the dependency of that name.
        remedies = ''
          Return such a source as `nixpkgs-lib` from the `defaultEcosystemSrc` function of the
          mkLib call. Where that function returns no `nixpkgs-lib`, pinning the source under the
          name `nixpkgs-lib` in the `dependencies` passed to mkLib selects it too.'';
        # A source tree holding the `lib` directory, or that
        # directory.
        holds = [
          [
            "lib/default.nix"
            "default.nix"
          ]
          [
            "lib/fixed-points.nix"
            "fixed-points.nix"
          ]
        ];
      } src;
      # A source tree holding the `lib` directory, or that directory.
      libDir = if builtins.pathExists "${root}/lib/default.nix" then "${root}/lib" else root;
    in
    prev // builtins.import libDir;
}
