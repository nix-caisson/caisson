# SPDX-License-Identifier: MIT
#
# A stand-in for the nixidy flake: its `lib.mkEnv` evaluates the
# modules it is given as `mkEnv` does, with the module system of the
# library it is given, without a class, and with `pkgs` and `lib`
# beside the special arguments. It returns the evaluated configuration,
# and null for each package.
{
  lib.mkEnv =
    {
      pkgs,
      lib,
      modules,
      extraSpecialArgs ? { },
      libOverlay ? _self: _super: { },
    }:
    let
      evaluation = lib.evalModules {
        modules = modules ++ [ { freeformType = lib.types.attrsOf lib.types.raw; } ];
        # `lib` is the composed library, which holds every namespace
        # that `libOverlay` adds.
        specialArgs = extraSpecialArgs // {
          inherit pkgs lib;
        };
      };
    in
    {
      inherit (evaluation) config;
      environmentPackage = null;
      activationPackage = null;
      bootstrapPackage = null;
    };
}
