# SPDX-License-Identifier: MIT
#
# The dependency record of a configuration (`dependencyRecordOf`).
{
  final,
  closure-lib,
  h,
}:
let
  inherit (final.caisson-core.attrsets) genAttrs;
in
{
  # The dependencies of a configuration that adds `dependencies` to
  # those of its parent configuration, as its manifest records
  # them. A flake-parts configuration that holds the checks of a
  # flake declares the pins only its checks need this way, so the
  # pin file of the top configuration stays free of them:
  #
  #   caisson.children.flake-parts.checks =
  #     lib.caisson.flake-parts.mkConfiguration {
  #       dependencies =
  #         lib.caisson.pins.flake-compat
  #           lib.caisson.evalDataDirs.flake-pins.dev-dependencies;
  #     };
  #
  # `dependencies` of the record are the dependencies of the parent
  # with the added dependencies beside them, so the configuration
  # and the configurations nested in it are evaluated with
  # both. A name that the parent already pins keeps the dependency
  # of the parent: an added dependency cannot replace a dependency
  # of the top configuration. The added dependency of that name is
  # recorded in `shadowedDependencies` and is used nowhere. Its
  # entry in the pin files that hold it still serves the `follows`
  # lines written in those files, which can name only the inputs of
  # those files.
  #
  # Each added dependency keeps the `pin` its reader gave it, with
  # its pin files relative to the root of the top configuration, as mkLib
  # records the pin files of the dependencies of the top configuration.
  # `topside` reads the pin files of each dependency from there, so
  # a dependency added here is moved by the writer of its pin system
  # in the directory that holds those files. The top configuration passes
  # its dependencies to mkLib, so `dependencies` here is refused for
  # the top configuration.
  dependencyRecordOf =
    {
      what,
      manifest,
      dependencies,
    }:
    let
      parent = manifest.parent;
      above = parent.dependencies or { };
      root = manifest.root or null;
      added =
        if (parent.type or "lib") == "lib" then
          throw ''
            caisson: ${what} is given `dependencies`. A configuration is given
            `dependencies` when it is nested in another configuration, and this
            configuration is the top configuration. Pass the dependencies of the top configuration
            to mkLib.
          ''
        else if builtins.isAttrs dependencies then
          dependencies
        else
          throw ''
            caisson: ${what} takes `dependencies` as an attribute set of pinned
            dependencies by name, and was given ${
              if builtins.isInt dependencies then "an" else "a"
            } ${builtins.typeOf dependencies}.
            A pin reader returns them in that shape:

              dependencies =
                lib.caisson.pins.flake-compat
                  lib.caisson.evalDataDirs.flake-pins.dev-dependencies;
          '';
      relativeTo =
        prefix: dir:
        let
          path = builtins.toString dir;
          length = builtins.stringLength prefix;
        in
        if path == prefix then
          ""
        else if builtins.substring 0 (length + 1) path == prefix + "/" then
          builtins.substring (length + 1) (builtins.stringLength path) path
        else
          null;
      # The `outPath` of the root of a flake top configuration is taken from
      # `self`, which forces the outputs of its flake, and those
      # publish the configurations declared inside it. The pin is
      # relativized inside the value of the dependency, so forcing
      # the tree of a dependency or its other attributes does not
      # force the root. A pin directory inside the root's `path` or
      # its `outPath` is relative to the root, as mkLib records it;
      # `path` is tested first, and `outPath` only for a directory
      # outside `path`.
      relativeToRoot =
        dir:
        let
          atPath = if (root.path or null) == null then null else relativeTo (builtins.toString root.path) dir;
        in
        if atPath == null then relativeTo (builtins.toString root.outPath) dir else atPath;
      relativizedPin =
        pin:
        let
          relative = if !(pin ? dir) || root == null then null else relativeToRoot pin.dir;
        in
        if relative == null then
          pin
        else
          builtins.removeAttrs pin [ "dir" ]
          // {
            files = builtins.mapAttrs (
              _: file: if relative == "" then file else relative + "/" + file
            ) pin.files;
          };
      relativized =
        dependency:
        if dependency ? pin && dependency.pin != null then
          dependency // { pin = relativizedPin dependency.pin; }
        else
          dependency;
      # `upgrades` is an argument of mkLib alone, so an added
      # dependency with a `pin` carries the default updater mkLib
      # records for a dependency `upgrades` does not name: the pin
      # system's updater. A dependency without a `pin` has no pin
      # system to move it and is kept as it is, as mkLib keeps it.
      recorded =
        dependency:
        if builtins.isAttrs dependency && (dependency.pin or null) != null then
          relativized dependency
          // {
            upgrade = {
              updater = "native";
              args = { };
              position = null;
            };
          }
        else
          dependency;
      shadowed = builtins.filter (name: above ? ${name}) (builtins.attrNames added);
    in
    {
      dependencies = above // builtins.mapAttrs (_: recorded) (builtins.removeAttrs added shadowed);
      shadowedDependencies = builtins.mapAttrs (_: recorded) (
        builtins.intersectAttrs (genAttrs shadowed (_: null)) added
      );
    };
}
