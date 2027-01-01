# SPDX-License-Identifier: MIT
#
# The source directory registry's export selector: what of the entries
# registered through mkLib's `sourceDirs`, the directories that end up
# in the store, leaves the project. The selected entries are published
# by kind and then name, as they are registered, which is what a
# consumer's `projects` merge takes.
{ config, lib, ... }:
let
  # The project each registered entry came from, by kind and then name:
  # null for a local registration.
  projects = config.caisson.manifest.sourceDirProjects or { };
in
{
  options.caisson.sourceDirs = {

    export.enabled = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = false;
      description = ''
        This option turns the export of the project's
        [source directories](lib.md#evaldatadirs-sourcedirs) on or off.

        When enabled, the entries selected by
        [`caisson.sourceDirs.exported`](#caissonsourcedirsexported) are
        exported. They are in the manifest. `mkLib` takes them from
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
        This selector chooses which registered source directories the
        project exports.

        The function receives the registry, the `sourceDirs` argument to
        `mkLib` by kind and then name, with entries from consumed
        projects under `<kind>.<project>/<name>`, and returns the entries
        to publish in the same shape. An entry that came from an entry of
        `projects` is exported only when the function names it.
      '';
    };

  };

  config = {
    caisson.exports.sourceDirs =
      if config.caisson.sourceDirs.export.enabled then
        config.caisson.sourceDirs.exported (config.caisson.manifest.sourceDirs or { })
      else
        { };
  };
}
