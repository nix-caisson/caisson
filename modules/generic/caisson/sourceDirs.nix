# SPDX-License-Identifier: MIT
#
# The source directory registry's export selector: what of the entries
# registered through mkLib's `sourceDirs`, the directories that end up
# in the store, leaves the project. The selected entries are published
# by kind and then name, as they are registered, which is what a
# consumer's `projects` merge reads.
{ config, lib, ... }:
let
  # The project each registered entry came from, by kind and then name:
  # null for a local registration.
  projects = config.caisson.manifest.sourceDirProjects or { };
in
{
  options.caisson.sourceDirs = {

    export.enabled = lib.mkEnableOption "source directory registry export";

    exported = lib.mkOption {
      type = lib.types.functionTo (lib.types.lazyAttrsOf (lib.types.lazyAttrsOf lib.types.raw));
      description = ''
        Function that selects which registered source directories to
        export. Receives the registry (mkLib's `sourceDirs`, by kind and
        then name, with consumed projects' entries under
        `<kind>.<project>/<name>`) and returns the subset to publish in
        the same shape. Defaults to the entries this composition
        registers itself; an entry a consumed project contributed leaves
        only when a selector names it.
      '';
    };

  };

  config = {
    caisson.sourceDirs = {
      export.enabled = lib.mkDefault true;
      # The entries are told apart by name, so an entry that throws
      # when it is read fails only what reads it.
      exported = lib.mkDefault (
        builtins.mapAttrs (kind: lib.filterAttrs (name: _: (projects.${kind}.${name} or null) == null))
      );
    };

    caisson.exports.sourceDirs =
      if config.caisson.sourceDirs.export.enabled then
        config.caisson.sourceDirs.exported (config.caisson.manifest.sourceDirs or { })
      else
        { };
  };
}
