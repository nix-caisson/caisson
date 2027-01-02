# SPDX-License-Identifier: MIT
#
# The assembly of package entries into a package set: the overlay that
# places each entry under `pkgs.<project>`, and the flat `packages`
# output taken from a finished set. An entry is what
# `lib.caisson.mkPackages` returns: an attribute path as a list, the
# function `callPackage` calls, which `lib.caisson.mkPackage` made of a
# package file, and a project.
#
# The attribute paths of a project form a tree. Its leaves are
# packages, and each inner node is a scope path `L`.
#
#   - `pkgs.<project>` is a `makeScope` scope over the set, merged over
#     what earlier overlays put there. It holds the root packages.
#   - `pkgs.<project>.L`, where nixpkgs holds a scope at `L` (an
#     attribute set with `callPackage`), is that scope extended with
#     one attribute, the subscope `<project>-<last segment of L>`,
#     which holds the packages at `L`. The scope is extended through
#     its `overrideScope`, or through its `extend` where it has no
#     `overrideScope`; a scope with neither is refused.
#   - `pkgs.<project>.L`, where nixpkgs holds no attribute at `L` or an
#     attribute set that is not a scope, is that set (or an empty one)
#     with the subscope `<project>-<last segment of L>` added where
#     packages lie at `L`. Where none lie there, the set is a
#     segment of the path alone and adds no lookup layer.
#   - A node beneath `L` replaces its attribute in the node of `L`
#     with `//`, after the fixed point of the nixpkgs scope, so no
#     package of the scope gets it as an argument.
#
# `callPackage` in a subscope is the `callPackage` of the scope it is
# in, `newScope` where the scope has it and `callPackage` otherwise,
# with the project's layers added. Names are looked up in order: the
# packages of the subscope, then the nixpkgs scope at `L`, then the
# same lookup for the parent of `L`, down to the project's root
# packages and then the set. A subscope with no nixpkgs scope has no
# nixpkgs layer.
{ lib }:
let

  emptyNode = {
    leaves = { };
    children = { };
  };

  # The tree of a project's entries: each node holds the entries of
  # the packages at its path as `leaves`, by name, and the nodes
  # beneath it as `children`, by segment.
  treeOf =
    entries:
    let
      insert =
        node: path: entry:
        let
          segment = builtins.head path;
        in
        if builtins.tail path == [ ] then
          node
          // {
            leaves = node.leaves // {
              ${segment} = entry;
            };
          }
        else
          node
          // {
            children = node.children // {
              ${segment} = insert (node.children.${segment} or emptyNode) (builtins.tail path) entry;
            };
          };
    in
    builtins.foldl' (node: entry: insert node entry.attrPath entry) emptyNode entries;

  # The packages at a node, each called through the `callPackage` of
  # the scope `self` that holds them.
  callLeaves = self: leaves: builtins.mapAttrs (_: entry: self.callPackage entry.package { }) leaves;

  # The function a scope makes `callPackage` functions with, given the
  # names to add over the members of the scope: its `newScope`, or one
  # made from its `callPackage`, which gives each added name a package
  # asks for as an argument of the call.
  machineryOf =
    scope:
    if scope ? newScope then
      scope.newScope
    else
      extra: fn: args:
      let
        function = if builtins.isFunction fn then fn else import fn;
      in
      scope.callPackage function (builtins.intersectAttrs (lib.functionArgs function) extra // args);

  # The node of `path` beneath a node whose lookup is `layers` (the
  # names of the project's layers, innermost winning, without the set)
  # over `machinery` (the function of the nearest scope), where
  # `parent` is what nixpkgs holds at the path of the parent node.
  nodeAt =
    {
      project,
      path,
      parent,
      layers,
      machinery,
    }:
    node:
    let
      segment = lib.last path;
      subscopeName = "${project}-${segment}";
      shown = lib.showAttrPath path;
      held = if builtins.isAttrs parent then parent.${segment} or null else null;
      isScope = builtins.isAttrs held && held ? callPackage;

      childrenOf =
        nixpkgsValue: childLayers: childMachinery:
        builtins.mapAttrs (
          childSegment: child:
          nodeAt {
            inherit project;
            path = path ++ [ childSegment ];
            parent = nixpkgsValue;
            layers = childLayers;
            machinery = childMachinery;
          } child
        ) node.children;

      # A scope of nixpkgs, extended with the subscope.
      extended =
        let
          subscope =
            scope:
            lib.makeScope (
              extra: machineryOf scope (builtins.removeAttrs layers (builtins.attrNames scope) // extra)
            ) (self: callLeaves self node.leaves);
          extension = final: _prev: { ${subscopeName} = subscope final; };
        in
        if held ? overrideScope then
          held.overrideScope extension
        else if held ? extend then
          held.extend extension
        else
          throw ''
            lib.caisson.nixpkgs.packagesOverlay: the project `${project}` places packages under
            `${shown}`, a scope of the package set (it has `callPackage`) that has neither
            `overrideScope` nor `extend`, so caisson cannot add the subscope `${subscopeName}` to it.
          '';

      # What nixpkgs holds at the path, where it is no scope: an
      # attribute set, or nothing.
      plain =
        if held == null then
          { }
        else if builtins.isAttrs held then
          held
        else
          throw ''
            lib.caisson.nixpkgs.packagesOverlay: the project `${project}` places packages under
            `${shown}`, which the package set holds as ${
              if builtins.isInt held then "an" else "a"
            } ${builtins.typeOf held}, not an attribute
            set, so caisson cannot add to it.
          '';
      fresh = lib.makeScope (extra: machinery (layers // extra)) (self: callLeaves self node.leaves);
      hasLeaves = node.leaves != { };
    in
    if isScope then
      extended
      // childrenOf extended (layers // extended // extended.${subscopeName}) (machineryOf extended)
    else
      plain
      // (if hasLeaves then { ${subscopeName} = fresh; } else { })
      // childrenOf plain (if hasLeaves then layers // fresh else layers) machinery;

  # The overlay of the entries of one project.
  projectOverlay =
    project: entries: final: prev:
    let
      tree = treeOf entries;
      root = lib.makeScope final.newScope (self: callLeaves self tree.leaves);
    in
    {
      ${project} =
        (prev.${project} or { })
        // root
        // builtins.mapAttrs (
          segment: child:
          nodeAt {
            inherit project;
            path = [ segment ];
            parent = final;
            layers = root;
            machinery = final.newScope;
          } child
        ) tree.children;
    };

  # The key of a package in the `packages` output: its attribute path
  # as its directory name writes it, segments separated by dots, with
  # a segment in double quotes where it is empty or holds a dot or a
  # double quote.
  keyOf =
    attrPath:
    builtins.concatStringsSep "." (
      builtins.map (
        segment:
        if segment == "" || builtins.match ''.*[."].*'' segment != null then
          builtins.toJSON segment
        else
          segment
      ) attrPath
    );

  # The project of an entry, refused where it is null, naming the
  # function `function` of `lib.caisson.nixpkgs` that needs it.
  projectOf =
    function: entry:
    if builtins.isString (entry.project or null) then
      entry.project
    else
      throw ''
        lib.caisson.nixpkgs.${function}: the package `${keyOf entry.attrPath}` names
        no project, and a package is placed under `pkgs.<project>`. Declare `name` in the mkLib
        call, or give the entry a `project`.
      '';

  /**
    The overlay that places package entries in a package set, under
    `pkgs.<project>` for the project of each entry. Root packages are
    members of the `makeScope` scope `pkgs.<project>`. A package at
    the attribute path `L.<name>` is a member of the subscope
    `<project>-<last segment of L>` in `pkgs.<project>.L`, which is the
    nixpkgs scope at `L` extended with that subscope, or a fresh
    subscope where nixpkgs holds no scope at `L`.

    `callPackage` in a subscope looks a name up in the packages of the
    subscope, then in the nixpkgs scope at `L`, then the same way for
    the parent of `L`, then in the project's root packages, and last
    in the set. No nixpkgs package gets a package of the project as
    an argument, so the derivations of nixpkgs packages stay the same.

    # Inputs

    `entries`

    : The package entries, as `lib.caisson.mkPackages` returns them.

    # Type

    ```
    packagesOverlay :: [ AttrSet ] -> (AttrSet -> AttrSet -> AttrSet)
    ```

    # Examples

    ```nix
    # packages/topside/package.nix
    # packages/kdePackages.qtTopside/package.nix
    # `lib` is the library of the project `topside`
    pkgs.extend (
      lib.caisson.nixpkgs.packagesOverlay (lib.caisson.mkPackages ./packages)
    )
    => {
      topside = {
        topside = «derivation»;
        kdePackages = {
          topside-kdePackages = {
            qtTopside = «derivation»;
            # …
          };
          # … the members of kdePackages
        };
        # …
      };
      # …
    }
    ```
  */
  packagesOverlay =
    entries:
    let
      byProject = builtins.groupBy (projectOf "packagesOverlay") entries;
    in
    lib.composeManyExtensions (
      builtins.map (project: projectOverlay project byProject.${project}) (builtins.attrNames byProject)
    );

  # Where an entry is placed in the set, as an attribute path.
  placementOf =
    entry:
    let
      path = entry.attrPath;
      scopePath = lib.init path;
    in
    [ entry.project ]
    ++ (
      if scopePath == [ ] then
        path
      else
        scopePath
        ++ [
          "${entry.project}-${lib.last scopePath}"
          (lib.last path)
        ]
    );

  /**
    The flat `packages` output of package entries: each package taken
    from a package set that `packagesOverlay` of the entries was
    applied to, keyed by its attribute path as its directory name
    writes it, as in `"kdePackages.qtTopside"` and `"1password"`. The derivations are the ones that
    consumers of the package set get.

    # Inputs

    `entries`

    : The package entries, as `lib.caisson.mkPackages` returns them.

    `pkgs`

    : A package set that holds the packages of `entries`.

    # Type

    ```
    packagesOutput :: [ AttrSet ] -> AttrSet -> { ${attrPath} :: Derivation }
    ```

    # Examples

    ```nix
    lib.caisson.nixpkgs.packagesOutput entries pkgs
    => {
      topside = pkgs.topside.topside;
      "kdePackages.qtTopside" =
        pkgs.topside.kdePackages.topside-kdePackages.qtTopside;
    }
    ```
  */
  packagesOutput =
    entries: pkgs:
    builtins.listToAttrs (
      builtins.map (entry: {
        name = keyOf entry.attrPath;
        value = lib.getAttrFromPath (placementOf (
          entry // { project = projectOf "packagesOutput" entry; }
        )) pkgs;
      }) entries
    );

in
{
  inherit packagesOverlay packagesOutput;
}
