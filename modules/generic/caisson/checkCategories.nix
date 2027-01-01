# SPDX-License-Identifier: MIT
#
# The categories of checks. Every check names a category, and a top configuration
# refuses a check it gathers when no configuration it gathers checks
# from declares the category of the check. caisson declares the categories its
# integrations use, and a configuration declares more, as an
# integration does with the `checkCategories` of
# `mkModuleConfiguration`.
{ lib, ... }:
let
  types = import ./types.nix { inherit lib; };
in
{
  options.caisson.checkCategories = lib.mkOption {
    type = lib.types.attrsOf types.checkCategory;
    default = { };
    example = lib.literalExpression ''
      {
        hardware = {
          description = "the machine boots on the hardware it is declared for";
          volatile = true;
        };
      }
    '';
    description = ''
      With this option, a configuration declares a check category, such
      as a category for checks that need the network. Each check names
      its category.

      The option holds the check categories this configuration declares,
      by name. A category declared by the top configuration, or by any
      configuration nested in the top configuration other than a package
      config, a deferred configuration, or a configuration nested in a
      deferred configuration, is declared for every check the top
      configuration gathers (see
      [Deferred configurations](lib.md#deferred-configurations)). So
      is a category that the test top configuration of an enabled
      `caisson.checks` entry with a `top` declares. Such a category has
      the `description` and `volatile` that the test top configuration gives
      it, as its `caisson.manifest.checkCategories` records them. The manifest that
      the top configuration publishes as `caisson.manifest` holds every
      category declared for its checks as `checkCategoryRecord`, by
      name. Each category there has its `description` and its
      `volatile`, in the shape of `checkCategories`. The
      `checkCategories` of that manifest hold the categories that the
      top configuration and the test top configurations of its checks declare, and
      not those of the configurations nested in it.

      A name that more than one configuration declares has the same
      `description` and `volatile` in each. A category declared with
      different properties by two configurations, or by a configuration
      and such a test top configuration, fails every check in that category.
      The derivation for each such check in `checks` fails, so
      `nix flake check` reports the conflict. Its entry in the check
      record fails too, and so does the category's entry in the check
      category record. The check names are evaluated, and the checks in the
      other categories evaluate. Two definitions of a category with
      different properties in one configuration nested in the top
      configuration fail every check in that configuration, as an option
      definition the module system refuses does. The checks in the
      other configurations evaluate, and the check names are evaluated. In
      the top configuration, two such definitions fail every check in that
      category.

      caisson declares `build`, `eval`, `unit`, `vm`, `qemu`, and
      `format`. A check of a volatile category has a fixed-output
      derivation, such as the derivation `lib.caisson.mkVolatileCheck`
      returns.
    '';
  };

  config.caisson.checkCategories = {
    build.description = "The artifact itself builds: a system closure, an activation package, a package.";
    eval.description = "An assertion on evaluation, as a derivation that builds nothing and fails when the assertion does.";
    unit.description = "The unit tests of Nix code pass, run with nix-unit.";
    vm.description = "A test that runs virtual machines with the NixOS test driver passes.";
    qemu.description = "A test that boots firmware, a kernel or a disk image in a QEMU process it starts in the build, without the NixOS test driver, passes.";
    format.description = "The source files are formatted as the formatter configuration says.";
  };
}
