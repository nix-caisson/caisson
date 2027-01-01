# SPDX-License-Identifier: MIT
#
# The flake outputs of what the selectors chose. Of the exported
# modules, `flake.modules` holds those that
# `caisson.flakeOutputs.modules` selects. The exported lib overlays,
# package overlays, eval data directories, and source directories are
# in the manifest, which is in the `lib` output, as entries in the
# shape caisson registers. These flake-parts conventions are on top:
# the `flake` class always exports a `default` entry (an empty module
# unless the selection provides it), so `flakeModules.default` exists
# for consumers that import it by convention, and `flake.flakeModules`
# is the same as `flake.modules.flake`.
#
# The configurations nested in the flake-parts configuration, at any
# depth, that are exported to it are published as well, in
# `flake.configurations.<integration>.<name>`, named from their paths:
# a name that is alone stays bare, and names that collide gain the
# segments that tell them apart. The compatibility outputs that
# upstream tools evaluate (`flake.nixosConfigurations`) are derived from
# `configurations`, each through the upstream mapping its integration
# declares.
#
# The `checks` output holds the checks the flake gathers, as
# `caisson.exportedChecks` selects them: the checks of the flake under
# `perSystem`, and the checks of the configurations nested in the
# flake-parts configuration other than a package config, a deferred
# configuration, or a configuration nested in a deferred configuration
# (`checkNodesOf`). Beside them are the checks those configurations publish
# under `checks` through their `exportsTo`. They replace the entries
# flake-parts copies from `perSystem`, at a priority below
# `lib.mkForce`.
#
# A flake can hand its `checks` output to a partition, with the option
# `partitionedAttrs.checks` of flake-parts. flake-parts then evaluates
# the modules of the flake again for the partition, these modules
# among them, and publishes the `checks` of the partition with
# `lib.mkForce`. In a flake that does, the gathered checks stay out of
# the `checks` output, and the checks published through `exportsTo` are
# defined at the default priority, beside the entries flake-parts
# copies from `perSystem`.
{
  config,
  lib,
  options,
  ...
}:
let
  exports = config.caisson.exports;

  # The exported modules that the flake also publishes in its `modules`
  # output.
  publishedModules = config.caisson.flakeOutputs.modules exports.modules;

  # The configurations nested in the flake-parts configuration,
  # published in `configurations` and in the compatibility outputs
  # derived from it.
  published = lib.caisson.integrations.publish exports.configurations;

  partitioned = options ? partitionedAttrs && config.partitionedAttrs ? checks;
in
{
  options.caisson.flakeOutputs.modules = lib.mkOption {
    type = lib.types.functionTo (lib.types.attrsOf (lib.types.lazyAttrsOf lib.types.deferredModule));
    default = modules: modules;
    defaultText = lib.literalExpression "modules: modules";
    example = lib.literalExpression ''
      modules: modules // { nixos = removeAttrs modules.nixos [ "needs-caisson" ]; }
    '';
    description = ''
      This selector chooses which exported modules a flake also
      publishes in its `modules` output, for flakes that import them
      without caisson.

      It receives the exported modules, as an attribute set of classes
      that each hold modules by name, and returns the modules to publish
      in the same shape. The option exists in a flake-parts
      configuration.

      The exported modules are the modules that the
      [`caisson.modules`](#caissonmodules) selectors chose. They are in
      the manifest, and `mkLib` takes them from there for each entry of
      `projects`. `mkLib` takes every exported module from the manifest,
      whatever this function returns, and imports a module when a
      selection includes it.

      The `modules` output is for an import by hand, as
      `inputs.<input>.modules.<class>.<name>`. Leave a module out of the
      output when it only works inside an evaluation that caisson makes.
      Such a module uses the options under `caisson`, the library under
      `lib.caisson`, or a function that a library overlay adds to `lib`.
      A module gets the library of the project that registers it as the
      argument `closure-lib`. A module has `closure-lib` wherever it is imported.

      caisson sets the option to `_: { }`. Each module that caisson
      exports works only inside an evaluation that caisson makes.
      caisson's `modules` output holds the empty `default` entry for the
      `flake` class and nothing else.
    '';
  };

  config = {
    flake = builtins.removeAttrs published [ "checks" ] // {
      # The manifest of the flake, for the tools that evaluate a top configuration
      # (`topside --flake`). It holds the export record of what the
      # flake publishes, keyed as the outputs are. It holds the check
      # record of the checks the flake gathers, keyed as the manifest's
      # `outputs.checks` is. It also holds the check category record of
      # the categories declared for those checks, by name.
      caisson.manifest = lib.caisson-core.evalManifest // {
        exportRecord = lib.caisson.integrations.recordOf exports.configurations;
        checkRecord = lib.caisson.integrations.checkRecordOf lib.caisson-core.evalManifest;
        checkCategoryRecord = lib.caisson.integrations.checkCategoryRecordOf lib.caisson-core.evalManifest;
      };
      checks =
        if partitioned then
          published.checks or { }
        else
          lib.mkOverride 60 (
            lib.caisson.integrations.checksOutputOf {
              gathered = exports.checks;
              published = published.checks or { };
            }
          );
      # The `lib` output is the composed library of this configuration.
      #
      # The manifest of this configuration is in the composed library,
      # at `lib.caisson-core.evalManifest`. `mkLib` takes the exports
      # from that manifest for each entry of `projects`. The manifest
      # is published in `lib` because the other outputs each have a
      # fixed shape.
      inherit lib;
      modules = publishedModules // {
        flake = {
          default = { };
        }
        // (publishedModules.flake or { });
      };
      flakeModules = config.flake.modules.flake;
    };
  };
}
