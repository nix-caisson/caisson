# SPDX-License-Identifier: MIT
#
# The eval data directory registry's export selector: what of the
# entries registered through mkLib's `evalDataDirs`, the directories
# that evaluation reads, leaves the project. The selected entries are
# published by kind and then name, as they are registered, which is
# what a consumer's `projects` merge takes.
{ config, lib, ... }:
let
  # The project each registered entry came from, by kind and then name:
  # null for a local registration.
  projects = config.caisson.manifest.evalDataDirProjects or { };
in
{
  options.caisson.evalDataDirs = {

    export.enabled = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = false;
      description = ''
        This option turns the export of the project's
        [eval data directories](lib.md#evaldatadirs-sourcedirs) on or
        off.

        When enabled, the entries selected by
        [`caisson.evalDataDirs.exported`](#caissonevaldatadirsexported)
        are exported. They are in the manifest. `mkLib` takes them from
        there for each entry of `projects`, and registers each as
        `<kind>.<project>/<name>`. There is no flake output for them.
      '';
    };

    exported = lib.mkOption {
      type = lib.types.functionTo (lib.types.lazyAttrsOf (lib.types.lazyAttrsOf lib.types.raw));
      # The entries are told apart by name, so an entry that throws
      # when it is forced fails only what forces it.
      default = builtins.mapAttrs (
        kind: lib.filterAttrs (name: _: (projects.${kind}.${name} or null) == null)
      );
      defaultText = lib.literalMD "the entries that the composition registers itself";
      example = lib.literalExpression "_: { }";
      description = ''
        This selector chooses which registered eval data directories the
        project exports.

        The function receives the registry, the `evalDataDirs` argument
        to `mkLib` by kind and then name, with entries from consumed
        projects under `<kind>.<project>/<name>`, and returns the entries
        to publish in the same shape. An entry that came from an entry of
        `projects` is exported only when the function names it. caisson
        sets this option to `_: { }`: its eval data directories hold the
        pins that only its checks use.
      '';
    };

  };

  config = {
    caisson.exports.evalDataDirs =
      if config.caisson.evalDataDirs.export.enabled then
        config.caisson.evalDataDirs.exported (config.caisson.manifest.evalDataDirs or { })
      else
        { };
  };
}
