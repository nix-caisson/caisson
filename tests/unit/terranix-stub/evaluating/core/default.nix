# SPDX-License-Identifier: MIT
#
# A stand-in for terranix's core, `core/default.nix`, that evaluates
# the modules it is given as the core does: with the module system of
# the library in `extraArgs`, without a class, and with `pkgs` in
# `_module.args`. It returns the evaluated configuration without
# `_meta`, and `_meta` beside it.
{
  pkgs,
  extraArgs,
  modules,
  strip_nulls ? true,
}:
let
  inherit (extraArgs) lib;
  evaluation = lib.evalModules {
    modules = modules ++ [
      { _module.args = { inherit pkgs; }; }
      {
        freeformType = lib.types.attrsOf lib.types.raw;
        options._meta = lib.mkOption {
          type = lib.types.attrsOf lib.types.raw;
          default = { };
        };
      }
    ];
    specialArgs = extraArgs;
  };
in
{
  config = builtins.removeAttrs evaluation.config [ "_meta" ];
  inherit (evaluation.config) _meta;
}
