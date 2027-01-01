# SPDX-License-Identifier: MIT
#
# The default module of the caisson-facter class.
#
# The nearest NixOS configurations nested in a facter configuration run
# on its hardware. This module adds caisson's NixOS module
# `caisson-facter-hardware`, which hands the facter report to nixpkgs'
# `hardware.facter` module, to the modules that such a NixOS
# configuration imports by default. A NixOS configuration nested in
# one of those NixOS configurations, such as an image or a guest, does not
# run on that hardware and does not get it. A NixOS configuration that
# passes `moduleImports` selects its modules itself, and then it lists
# `caisson-facter-hardware` itself, as
# `caisson/caisson-facter-hardware` in a flake that lists caisson in
# `projects`.
#
# The nearest disk layouts nested in a facter configuration, with no
# NixOS configuration between them, are on its hardware too. This
# module adds caisson's caisson-disko module `caisson-facter-hardware`,
# which gives a layout the facter report as `facter.report`, to the
# modules that such a layout imports by default. A layout nested in a
# NixOS configuration, such as the disk of an image or a guest, is not
# on that hardware and does not get it. A layout that passes
# `moduleImports` lists `caisson/caisson-facter-hardware` itself.
#
# `closure-lib` is the library of caisson, where both
# `caisson-facter-hardware` modules are registered under that name, in
# the nixos and caisson-disko classes.
{ closure-lib, ... }:
{ ... }:
{
  # The options under `caisson` are declared by the core module of the
  # class.
  imports = [ closure-lib.caisson.modules.caisson-facter.core ];

  caisson.forNearestChildren.extraDefaultModuleImports = {
    nixos = _lib: [ closure-lib.caisson.modules.nixos.caisson-facter-hardware ];
    # A layout nested in a NixOS configuration describes another disk,
    # such as the disk of an image or a guest.
    caisson-disko =
      lib:
      if
        (lib.caisson.integrations.nearestOf [
          "caisson-facter"
          "nixos"
        ] lib.caisson-core.evalManifest).type == "caisson-facter"
      then
        [ closure-lib.caisson.modules.caisson-disko.caisson-facter-hardware ]
      else
        [ ];
  };
}
