# SPDX-License-Identifier: MIT
#
# The structural top configuration of caisson: what a reader that indexes attributes of
# this file's value gets (`nix-build -A`, `nix eval -f`, a project
# reader): the exports of the structural configuration in
# configs/structural/caisson, with `caisson.manifest` beside them, and
# `lib`, the composed library of caisson. A project that does not use
# flakes calls `(import <caisson>).lib.caisson.mkLib`, as a flake calls
# `caisson.lib.caisson.mkLib`. flake.nix is the flake-parts top configuration
# over the same configuration.
#
# The pins are those in flake.lock, read without the flake evaluator
# by the flake-compat reader of caisson (`pins.flake-compat`), so this
# top configuration and the flake-parts top configuration build from the same
# source trees and a pin advance moves both. caisson-core itself is
# fetched from its node in the lock first, since mkLib is one of its
# functions. The root is the working tree, named by its
# revision when clean (an impure read, as the read of a flakeless top configuration is).
let

  lock = builtins.fromJSON (builtins.readFile ./flake.lock);
  coreNode =
    lock.nodes.${
      (import ./lib-overlays/framework/pins/flake-lock.nix).resolveInput {
        reader = "pins.flake-compat";
        file = "${toString ./.}/flake.lock";
      } lock lock.root "caisson-core"
    };

  core = import (builtins.fetchTree coreNode.locked);

  pins = import ./lib-overlays/framework/pins;
  roots = import ./lib-overlays/framework/roots.nix;

  lib = core.mkLib {
    dependencies = pins.flake-compat ./.;
    root = roots.git ./.;
    name = "caisson";
    systems = import ./systems.nix;
    # The registries filled from modules, configs, lib-overlays and
    # eval-data-dirs under the root's path.
    conventions = import ./lib-overlays/framework/conventions.nix core.defaultDirs;
  };

in
# The configuration registered under the name the composition
# declares, configs/structural/caisson.
lib.caisson.structural.mkTopConfiguration { }
