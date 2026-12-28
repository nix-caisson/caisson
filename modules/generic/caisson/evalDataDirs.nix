# SPDX-License-Identifier: MIT
#
# The eval data directory registry's export selector: what of the
# entries registered through mkLib's `evalDataDirs`, the directories
# that evaluation reads, leaves the project. The selected entries are
# published by kind and then name, as they are registered, which is
# what a consumer's `projects` merge reads.
{ config, lib, ... }:
let
  # The project each registered entry came from, by kind and then name:
  # null for a local registration.
  projects = config.caisson.manifest.evalDataDirProjects or { };
in
{
  options.caisson.evalDataDirs = {

    export.enabled = lib.mkEnableOption "eval data directory registry export";

    exported = lib.mkOption {
      type = lib.types.functionTo (lib.types.lazyAttrsOf (lib.types.lazyAttrsOf lib.types.raw));
      description = ''
        Function that selects which registered eval data directories to
        export. Receives the registry (mkLib's `evalDataDirs`, by kind
        and then name, with consumed projects' entries under
        `<kind>.<project>/<name>`) and returns the subset to publish in
        the same shape. Defaults to the entries this composition
        registers itself; an entry a consumed project contributed leaves
        only when a selector names it.
      '';
    };

  };

  config = {
    caisson.evalDataDirs = {
      export.enabled = lib.mkDefault true;
      # The entries are told apart by name, so an entry that throws
      # when it is read fails only what reads it.
      exported = lib.mkDefault (
        builtins.mapAttrs (kind: lib.filterAttrs (name: _: (projects.${kind}.${name} or null) == null))
      );
    };

    caisson.exports.evalDataDirs =
      if config.caisson.evalDataDirs.export.enabled then
        config.caisson.evalDataDirs.exported (config.caisson.manifest.evalDataDirs or { })
      else
        { };
  };
}
