# SPDX-License-Identifier: MIT
#
# The checks of caisson: a flake-parts configuration nested in
# the flake-parts top configuration (configs/flake-parts/caisson), whose
# dependencies are those of the top configuration with the pins of
# eval-data-dirs/flake-pins/dev-dependencies beside them, whose lock
# `pins.flake-compat` reads from the eval data directory
# `lib.caisson.evalDataDirs.flake-pins.dev-dependencies`. The top
# configuration gathers the checks declared here into its `checks` output. A
# flake that uses caisson evaluates nothing of this configuration, so it
# locks none of those pins.
#
# `inputs` are those dependencies. Where those pins name a
# dependency that flake.lock pins as well (caisson-core, flake-parts,
# nixpkgs-lib), `inputs` hold the pin of flake.lock. `self` is the
# flake of this configuration.
#
# The checks refer to caisson's source tree as `root`, the composition's
# root path. Using `root` forces nothing of the flake's outputs.
# Forcing `self` needs the flake's output names, which come from the
# registries, so a use of `self` that a registry depends on recurses.
# Five fixtures are registered as eval data directories of the kind `tests`,
# links in eval-data-dirs/tests to directories under tests/. The checks
# refer to the other files under tests/ through `root`.
{ ... }:
{
  inputs,
  lib,
  self,
  ...
}:
let

  root = lib.caisson.root.path;

  # The tree as a string that carries its store path as context, for a
  # derivation that reads it. Nix names a flake's source tree `source`
  # in the store, so this is the same store path and the tree is not
  # copied a second time.
  rootSource = "${builtins.path {
    path = root;
    name = "source";
  }}";

  fixtures = lib.caisson.evalDataDirs.tests;

  # The flake of caisson, evaluated from source by
  # `lib.caisson.callConsumerFlake` over the inputs of this
  # configuration: its inputs are those flake.lock pins. The checks
  # get caisson from it as a flake that lists caisson as an input
  # gets it. Its out path is `rootSource`, so a derivation that reads
  # it, such as a check that runs nix-unit, has the tree as an input.
  caisson = lib.caisson.callConsumerFlake {
    path = rootSource;
    pool = inputs;
    sourceInfo = builtins.removeAttrs self.sourceInfo [ "dirty" ];
  };

  # The inputs of the tests in tests/: the dependency pool with
  # `caisson` set to the flake of caisson.
  testInputs = inputs // {
    inherit caisson;
  };

  # nixpkgs for each system of the checks, imported as the tests in
  # tests/ import it. Each test takes the set for its system as `pkgs`,
  # so a package that several tests use is evaluated for all of them
  # together.
  testPkgsOf = {
    x86_64-linux = import inputs.nixpkgs { system = "x86_64-linux"; };
    aarch64-darwin = import inputs.nixpkgs { system = "aarch64-darwin"; };
  };

  # The sequence of changes of the system-manager tests, which the test
  # of each distribution runs, in a VM or in a container.
  systemManagerSequence = import (fixtures.system-manager + "/sequence.nix") {
    inputs = testInputs;
    pkgs = testPkgsOf.x86_64-linux;
  };

in
{
  imports = [ inputs.treefmt-nix.flakeModule ];
  # The darwin check is the only check for aarch64-darwin.
  systems = [
    "x86_64-linux"
    "aarch64-darwin"
  ];
  perSystem =
    { system, ... }:
    let
      # Consumer-style flakes, evaluated from source with inputs
      # resolved by name from this pool (see callConsumerFlake). A test
      # flake that follows `deps/<name>` gets `<name>` of the inputs of
      # `deps`. `deps` is the flake of this configuration, whose inputs
      # are those of this configuration and whose out path is the
      # source tree of caisson. nix-unit takes that out path as the
      # tree of the `deps` input of the unit test flake.
      consumerPool = {
        inherit (inputs)
          flake-parts
          nixpkgs
          nixpkgs-lib
          nix-unit
          ;
        deps = self;
        parent = caisson;
      };
      callConsumer =
        args:
        lib.caisson.callConsumerFlake (
          {
            pool = consumerPool;
          }
          // args
        );

      # Integration Tests
      integrationOutputs = callConsumer {
        path = fixtures.integration + "/basic-composition";
      };

      minimalConsumerOutputs = callConsumer {
        path = fixtures.integration + "/minimal-consumer";
      };

      moduleClassExportOutputs = callConsumer {
        path = fixtures.integration + "/module-class-export";
      };

      libConsumerChainMiddleOutputs = callConsumer {
        path = fixtures.integration + "/lib-consumer-chain/middle-flake";
        overrides.middleMarker = {
          source = "middle";
        };
      };

      libConsumerChainFinalOutputs = callConsumer {
        path = fixtures.integration + "/lib-consumer-chain/final-consumer";
        overrides = {
          middle-flake = libConsumerChainMiddleOutputs;
          finalMarker = {
            source = "final";
          };
        };
      };

      nixpkgsConsumerOutputs = callConsumer {
        path = fixtures.integration + "/nixpkgs-consumer";
      };

      nixpkgsOverlayExportOutputs = callConsumer {
        path = fixtures.integration + "/nixpkgs-overlay-export";
      };

      nixpkgsNoPkgSetsOutputs = callConsumer {
        path = fixtures.integration + "/nixpkgs-no-pkg-sets";
      };

      nixpkgsPkgSetsOutputs = callConsumer {
        path = fixtures.integration + "/nixpkgs-pkg-sets";
      };

      nixpkgsLibOnlyOutputs = callConsumer {
        path = fixtures.integration + "/nixpkgs-lib-only";
      };

      # A project that registers package overlays, and a consumer
      # that takes them through `projects`.
      pkgOverlaysProducerOutputs = callConsumer {
        path = fixtures.integration + "/pkg-overlays-registry/producer";
      };

      pkgOverlaysConsumerOutputs = callConsumer {
        path = fixtures.integration + "/pkg-overlays-registry/consumer";
        overrides.producer = pkgOverlaysProducerOutputs;
      };

      # A project whose checks configuration adds dependencies that
      # throw when they are forced, and a consumer that lists it in
      # `projects`.
      checksEvaluationProducerOutputs = callConsumer {
        path = fixtures.integration + "/checks-evaluation/producer";
      };

      checksEvaluationConsumerOutputs = callConsumer {
        path = fixtures.integration + "/checks-evaluation/consumer";
        overrides.producer = checksEvaluationProducerOutputs;
      };

      # Unit Tests
      unitTestOutputs = callConsumer {
        path = root + "/tests/unit";
      };

      # Example: Literate Flake
      exampleOutputs = callConsumer {
        path = root + "/examples/literate-flake";
        overrides.caisson = caisson;
      };

      pkgs = inputs.nixpkgs.legacyPackages.${system};

      testPkgs = testPkgsOf.${system};

      # The composition of tests/hjem-system, which the checks
      # `hjem-system` and `drift-message` use.
      hjemProbe = import fixtures.hjem-system {
        inputs = testInputs;
        pkgs = testPkgs;
      };

      evalWeight = lib.caisson.eval-weight;
      evalWeightArgs = {
        caisson = rootSource;
        caisson-core = inputs.caisson-core.outPath;
        flake-parts = inputs.flake-parts.outPath;
        nixpkgs = inputs.nixpkgs.outPath;
        nixpkgs-lib = inputs.nixpkgs-lib.outPath;
        inherit system;
      };
      evalWeightBaseline = fixtures.eval-weight + "/baseline.json";

      # The library the argument-error check evaluates against:
      # caisson's overlays and modules composed from store paths,
      # the way default.nix composes them, since the sandbox can
      # fetch nothing.
      argumentErrorsLib = ''
        let
          core = import ${inputs.caisson-core.outPath};
        in
        core.mkLib {
          dependencies.nixpkgs-lib = ${inputs.nixpkgs-lib.outPath};
          modules = lib: lib.caisson-core.mkModules ${rootSource}/modules;
          libOverlays = lib: lib.caisson-core.mkLibOverlays ${rootSource}/lib-overlays;
        }
      '';

      # The library of the read-only evaluation check, as a function of
      # the root of the tree that the check writes: the library above
      # with the eval data directories and the source directories that
      # `defaultDirs` reads under that root. Its nixpkgs-lib is a tree
      # whose `outPath` is a string, as a pin reader hands a dependency
      # over: the nixpkgs-lib integration imports the library through
      # that string, and a path in its place would be copied to the
      # store, which a read-only evaluation does not do.
      readOnlyEvaluationLib = ''
        root:
        let
          core = import ${inputs.caisson-core.outPath};
        in
        core.mkLib {
          dependencies.nixpkgs-lib.outPath = "${inputs.nixpkgs-lib.outPath}";
          modules = lib: lib.caisson-core.mkModules ${rootSource}/modules;
          libOverlays = lib: lib.caisson-core.mkLibOverlays ${rootSource}/lib-overlays;
          inherit (core.defaultDirs root) evalDataDirs sourceDirs;
        }
      '';

      # The checks of the test flake `name` for this system. A test
      # flake that is a top configuration has the check `registries`, and the
      # top configuration of caisson publishes the check `registries` of
      # caisson under that name, so the check `registries` of the test
      # flake is published as `<name>-registries`.
      testChecksOf =
        name: outputs:
        let
          checks = outputs.checks.${system};
        in
        builtins.removeAttrs checks [ "registries" ]
        // (if checks ? registries then { "${name}-registries" = checks.registries; } else { });

      # The checks for x86_64-linux.
      linuxChecks =
        testChecksOf "basic-composition" integrationOutputs
        // testChecksOf "minimal-consumer" minimalConsumerOutputs
        // testChecksOf "module-class-export" moduleClassExportOutputs
        // testChecksOf "lib-consumer-chain" libConsumerChainFinalOutputs
        // testChecksOf "nixpkgs-consumer" nixpkgsConsumerOutputs
        // testChecksOf "nixpkgs-overlay-export" nixpkgsOverlayExportOutputs
        // testChecksOf "nixpkgs-no-pkg-sets" nixpkgsNoPkgSetsOutputs
        // testChecksOf "nixpkgs-pkg-sets" nixpkgsPkgSetsOutputs
        // testChecksOf "nixpkgs-lib-only" nixpkgsLibOnlyOutputs
        // testChecksOf "pkg-overlays-registry-producer" pkgOverlaysProducerOutputs
        // testChecksOf "pkg-overlays-registry-consumer" pkgOverlaysConsumerOutputs
        // testChecksOf "unit" unitTestOutputs
        // {
          literate-flake-default = exampleOutputs.packages.${system}.default;
          literate-flake-greeting = exampleOutputs.packages.${system}.greeting;
          debug-disabled =
            assert !(caisson ? debug);
            pkgs.runCommand "debug-disabled" { } "touch $out";
          # The standalone activation of a package whose entries include
          # one whose name starts with `.`: that entry is linked like the
          # others, and the entry that `omit` lists is not.
          standalone-activation-entries =
            let
              package = pkgs.runCommand "standalone-activation-package" { } ''
                mkdir $out
                touch $out/activate $out/gen-version $out/.hidden $out/other
              '';
              standalone = caisson.lib.caisson.integrations.standaloneActivationOf {
                inherit pkgs package;
                check = "true";
                omit = [ "gen-version" ];
              };
            in
            pkgs.runCommand "standalone-activation-entries" { } ''
              test -L ${standalone}/.hidden
              test -L ${standalone}/other
              test ! -e ${standalone}/gen-version
              test -x ${standalone}/activate
              touch $out
            '';
          # The pinned-world suite, forced at evaluation time: the
          # caisson itself composed with the upstream pins of
          # eval-data-dirs/flake-pins/dev-dependencies, so the check
          # evaluates caisson against the committed world. The drift
          # workflow builds this check alone over advanced pins.
          #
          # The suite is forced through an attribute of the
          # derivation, so instantiating the derivation forces it.
          # Forcing the checks of one system evaluates every check of
          # every system to its attribute set, including this one, and
          # the suite uses the pin of every integration. A suite
          # forced with the attribute set would fetch and evaluate all
          # of those pins for a check such as
          # `checks.aarch64-darwin.darwin-system`.
          pinned-world =
            let
              suite = import fixtures.pinned-world {
                inputs = testInputs;
                pkgs = testPkgs;
              };
            in
            pkgs.runCommand "pinned-world" {
              summary = builtins.seq suite.summary "";
            } "touch $out";
          # The manifest file of a hjem configuration nested in a NixOS
          # configuration and the units that activate it, built.
          # Building the manifest file checks it against the schema
          # of hjem with `cue vet`, so the file the NixOS
          # configuration activates is a file hjem's CLI accepts. Building the units runs shellcheck
          # on their scripts.
          hjem-system =
            let
              probe = hjemProbe;
              units = probe.top.nixosConfigurations.probe-nixos.config.systemd.units;
            in
            pkgs.linkFarm "hjem-system" (
              [
                {
                  name = "manifest-probe.json";
                  path = probe.inner.outputs.manifestFile;
                }
              ]
              ++
                builtins.map
                  (name: {
                    inherit name;
                    path = units.${name}.unit;
                  })
                  [
                    "hjem.target"
                    "hjem-prepare.service"
                    "hjem-activate@.service"
                    "hjem-reload@.service"
                    "hjem-update-state@.service"
                    "hjem-cleanup.service"
                  ]
            );
          # The activation package of a home-manager configuration
          # evaluated with home-manager's minimal module list, built
          # (`minimalHomeTop` of tests/pinned-world).
          home-manager-minimal =
            (import fixtures.pinned-world {
              inputs = testInputs;
              pkgs = testPkgs;
            }).fixtures.minimalHomeTop.homeConfigurations.alice.activationPackage;
          # A Haskell package of a project, written as nixpkgs writes
          # Haskell packages, built in the subscope that caisson adds
          # to `haskellPackages` through `extend`
          # (`packagesHaskellSubscope` of tests/pinned-world).
          packages-haskell-subscope =
            (import fixtures.pinned-world {
              inputs = testInputs;
              pkgs = testPkgs;
            }).fixtures.packagesHaskellProbe;
          # The warning of a drift check, printed by a real
          # activation and compared with the text it is written
          # to print.
          drift-message = import (root + "/tests/drift-message") {
            probe = hjemProbe;
          };
          # The discovery program of a NixOps4 root, built and run
          # against recorded state dumps, with a stand-in for
          # NixOps4 that prints them (tests/nixops4-discovery).
          nixops4-discovery = import (root + "/tests/nixops4-discovery") {
            inputs = testInputs;
            pkgs = testPkgs;
          };
          # A NixOS configuration booted in a VM that activates the
          # home-manager configurations, the hjem configurations
          # and the profiles that it declares, and a standalone
          # hjem configuration, each through sequences of changes
          # (tests/activation-vm).
          activation-vm = import (root + "/tests/activation-vm") {
            inputs = testInputs;
            pkgs = testPkgs;
          };
          # A NixOS test declared through the nixos-test
          # integration in a NixOS configuration, run in a VM: its
          # node uses the settings of the NixOS configuration that
          # declares the test (tests/nixos-test-vm).
          nixos-test-vm = import (root + "/tests/nixos-test-vm") {
            inputs = testInputs;
            pkgs = testPkgs;
          };
          # The nix-unit integration: the checks of a passing and a
          # failing nix-unit configuration, declared in a flake-parts
          # top configuration evaluated for x86_64-linux and aarch64-linux.
          # The passing check builds and the failing check fails to
          # build (tests/nix-unit).
          nix-unit-integration = import (root + "/tests/nix-unit") {
            inputs = inputs // {
              inherit caisson;
            };
          };
          # A NixOS configuration booted in a VM that installs the packages of
          # the home-manager configurations that set
          # `caisson.useUserPackages`, through switches and a boot
          # (tests/user-packages-vm).
          user-packages-vm = import (root + "/tests/user-packages-vm") {
            inputs = testInputs;
            pkgs = testPkgs;
          };
          # The argument error of every entry point comes from Nix
          # itself, raised at the call site with no frame of caisson
          # above it: the real evaluator runs each wrong call and the
          # script reads the trace, since nix-unit matches messages
          # alone. The evaluator runs the way nix-unit's does in
          # the sandbox, on a local store beside the real store.
          argument-errors =
            pkgs.runCommand "argument-errors"
              {
                nativeBuildInputs = [ pkgs.nix ];
              }
              ''
                export HOME="$(realpath .)"
                unset NIX_STORE
                export NIX_STORE_DIR=${builtins.storeDir}
                export NIX_REMOTE="$HOME/storedata"
                bash ${rootSource}/tests/argument-errors/check.sh ${lib.escapeShellArg argumentErrorsLib} \
                  --impure --extra-experimental-features nix-command
                touch $out
              '';
          # The errors of deferred configurations and the NixOps4
          # integrations, printed as text by the real evaluator, as
          # a tool that finalizes a deferred configuration reads
          # them, and the error context of a package set
          # selection. It runs as the argument-error check does,
          # on the same library.
          deferred-errors =
            pkgs.runCommand "deferred-errors"
              {
                nativeBuildInputs = [ pkgs.nix ];
              }
              ''
                export HOME="$(realpath .)"
                unset NIX_STORE
                export NIX_STORE_DIR=${builtins.storeDir}
                export NIX_REMOTE="$HOME/storedata"
                bash ${rootSource}/tests/deferred-errors/check.sh ${
                  lib.escapeShellArg ''
                    import ${rootSource}/tests/deferred-errors/cases.nix {
                      lib = ${argumentErrorsLib};
                      nixops4 = "${inputs.nixops4.outPath}";
                    }
                  ''
                } \
                  --impure --extra-experimental-features nix-command
                touch $out
              '';
          # The refusal of the `nixpkgs` options that configure a
          # package set, in a configuration of each integration that
          # hands its evaluator the package set caisson selects,
          # evaluated on the pinned upstreams and printed as text by
          # the real evaluator. It runs as the deferred-error check
          # does, with the cases of tests/nixpkgs-options.
          nixpkgs-options =
            pkgs.runCommand "nixpkgs-options"
              {
                nativeBuildInputs = [ pkgs.nix ];
              }
              ''
                export HOME="$(realpath .)"
                unset NIX_STORE
                export NIX_STORE_DIR=${builtins.storeDir}
                export NIX_REMOTE="$HOME/storedata"
                bash ${rootSource}/tests/deferred-errors/check.sh ${
                  lib.escapeShellArg ''
                    import ${rootSource}/tests/nixpkgs-options/cases.nix {
                      lib = ${argumentErrorsLib};
                      sources = {
                        nixpkgs = "${inputs.nixpkgs.outPath}";
                        nix-darwin = "${inputs.nix-darwin.outPath}";
                        system-manager = "${inputs.system-manager.outPath}";
                        userborn = "${inputs.system-manager.inputs.userborn.outPath}";
                        home-manager = "${inputs.home-manager.outPath}";
                        nixvim = "${inputs.nixvim.outPath}";
                      };
                    }
                  ''
                } \
                  --impure --extra-experimental-features nix-command
                touch $out
              '';
          # What an impure evaluation gets from caisson, and the trees
          # the pin readers fetch from local git repositories that the
          # script makes, evaluated by the real evaluator, and a lock read by
          # `pins.flake-compat` and by call-flake.nix of the Nix source.
          # It runs as the argument-error check does, on the same
          # library.
          impure-evaluation =
            pkgs.runCommand "impure-evaluation"
              {
                nativeBuildInputs = [
                  pkgs.nix
                  pkgs.git
                ];
              }
              ''
                export HOME="$(realpath .)"
                unset NIX_STORE
                export NIX_STORE_DIR=${builtins.storeDir}
                export NIX_REMOTE="$HOME/storedata"
                export CALL_FLAKE_NIX=${pkgs.nix.src}/src/libflake/call-flake.nix
                export FLAKE_PARTS=${inputs.flake-parts.outPath}
                bash ${rootSource}/tests/impure-evaluation/check.sh ${lib.escapeShellArg argumentErrorsLib} \
                  --impure --extra-experimental-features nix-command
                touch $out
              '';
          # The entries of the eval data directories and the source
          # directories, read by a configuration in a read-only
          # evaluation, the mode of `nix flake check --no-build`, with
          # no entry in the store. It runs as the argument-error check
          # does.
          read-only-evaluation =
            pkgs.runCommand "read-only-evaluation"
              {
                nativeBuildInputs = [ pkgs.nix ];
              }
              ''
                export HOME="$(realpath .)"
                unset NIX_STORE
                export NIX_STORE_DIR=${builtins.storeDir}
                export NIX_REMOTE="$HOME/storedata"
                bash ${rootSource}/tests/read-only-evaluation/check.sh ${lib.escapeShellArg readOnlyEvaluationLib} \
                  --impure --extra-experimental-features nix-command
                touch $out
              '';
          # No Nix file refers to the source tree through `self`, as
          # `self.outPath` or `self + "/..."`, except the readers and the
          # fixtures that tests/self-out-path.sh allows.
          self-out-path =
            pkgs.runCommand "self-out-path"
              {
                nativeBuildInputs = [ pkgs.nix ];
              }
              ''
                export HOME="$(realpath .)"
                export NIX_REMOTE="local?root=$HOME/nix-root"
                bash ${rootSource}/tests/self-out-path.sh ${rootSource}
                touch $out
              '';
          # The comment beside each source argument that an entry
          # point takes, such as `ecosystemSrc`, calls it a function
          # of the dependencies passed to mkLib
          # (tests/source-argument-comments.sh).
          source-argument-comments = pkgs.runCommand "source-argument-comments" { } ''
            bash ${rootSource}/tests/source-argument-comments.sh ${rootSource}
            touch $out
          '';
          # Each argument of the entry point of an integration has a
          # comment above it (tests/argument-comments.sh).
          argument-comments = pkgs.runCommand "argument-comments" { } ''
            bash ${rootSource}/tests/argument-comments.sh ${rootSource}
            touch $out
          '';
          # The `configModule` comment of each integration says that a
          # configuration with nothing registered under its name is
          # refused, and that a top configuration whose `mkLib` call passes no
          # `name` is not refused when nothing is registered for the
          # integration (tests/config-module-comments.sh).
          config-module-comments = pkgs.runCommand "config-module-comments" { } ''
            bash ${rootSource}/tests/config-module-comments.sh ${rootSource}
            touch $out
          '';
          minimal-consumer-all-outputs = builtins.seq minimalConsumerOutputs.flakeModule (
            builtins.seq minimalConsumerOutputs.lib (
              pkgs.runCommand "minimal-consumer-all-outputs" { } "touch $out"
            )
          );
          eval-weight = evalWeight.mkCheck {
            inherit pkgs;
            name = "caisson";
            scenarios = {
              raw-flake-parts = {
                entry = root + "/tests/eval-weight/raw-flake-parts.nix";
                args = evalWeightArgs;
              };
              minimal-consumer = {
                entry = root + "/tests/eval-weight/minimal-consumer.nix";
                args = evalWeightArgs;
              };
              caisson-pkg-set = {
                entry = root + "/tests/eval-weight/caisson-pkg-set.nix";
                args = evalWeightArgs;
              };
            };
            gates = [
              # The framework's cost, isolated from nixpkgs churn:
              # this is the number that must not creep. It includes
              # an instantiation of flake-parts' library over the
              # composed lib, since the raw scenario's flake-parts is
              # built over the plain nixpkgs lib and is not shared,
              # and the evaluation of the structural configuration
              # that the top configuration of caisson's flake declares, which a
              # consumer pays for when it uses caisson's outputs.
              {
                name = "caisson-overhead";
                minuend = "minimal-consumer";
                subtrahend = "raw-flake-parts";
              }
              # Loose ceiling on the whole trivial consumer, mostly to
              # notice when a dependency bump shifts the ground under us.
              {
                name = "minimal-consumer-total";
                scenario = "minimal-consumer";
                maxGrowth = 0.25;
              }
              # A package set of a package config, which is one full
              # nixpkgs instantiation.
              {
                name = "caisson-pkg-set-total";
                scenario = "caisson-pkg-set";
                maxGrowth = 0.25;
              }
            ];
            baseline =
              if builtins.pathExists evalWeightBaseline then
                builtins.fromJSON (builtins.readFile evalWeightBaseline)
              else
                null;
          };
        }
        # The same system-manager configuration and sequences as the
        # container tests below, in a VM of each distribution below,
        # booted from the cloud image of the distribution with its
        # kernel and its systemd, as `system-manager-vm-<distribution>`.
        # The systemd of these distributions needs a VM to start logind
        # and the other services the distribution ships with.
        // builtins.listToAttrs (
          builtins.map
            (distro: {
              name = "system-manager-vm-${distro}";
              value = import (root + "/tests/system-manager/vm.nix") {
                inputs = testInputs;
                inherit distro;
                sequence = systemManagerSequence;
              };
            })
            [
              "ubuntu-22_04"
              "debian-12"
            ]
        );

      # The checks for aarch64-darwin: a nix-darwin configuration
      # declared through the nix-darwin integration, built, which is the
      # system `darwin-rebuild` would build for it. The pinned-world
      # suite evaluates the same nix-darwin configuration on a Linux or
      # macOS machine; building it needs a darwin builder, so the
      # darwin job of the workflow builds it on a macOS runner.
      darwinChecks.darwin-system =
        let
          probe = import (root + "/tests/darwin-system") {
            inputs = testInputs;
            pkgs = testPkgs;
          };
        in
        # The bare nix-darwin configuration, and the nix-darwin configuration with a home-manager
        # configuration and a hjem configuration nested in it, whose
        # system holds the activation of the home-manager
        # configuration and the launchd agents of hjem. Beside them,
        # the manifests of a hjem configuration that is a top configuration, in the
        # versions v1 and v2, and the hjem CLI, with which the darwin
        # job applies it on the runner
        # (tests/darwin-system/hjem-standalone.sh).
        probe.pkgs.linkFarm "darwin-system" [
          {
            name = "probe";
            path = probe.toplevel;
          }
          {
            name = "family";
            path = probe.family.system;
          }
          {
            name = "hjem-standalone/manifest-v1.json";
            path = probe.pkgs.writeText "manifest-runner-v1.json" (
              builtins.toJSON (probe.standaloneHjemOf "v1").outputs.manifest
            );
          }
          {
            name = "hjem-standalone/manifest-v2.json";
            path = probe.pkgs.writeText "manifest-runner-v2.json" (
              builtins.toJSON (probe.standaloneHjemOf "v2").outputs.manifest
            );
          }
          {
            name = "hjem-standalone/hjem";
            path = probe.standaloneHjem.outputs.cli;
          }
          # The nix-darwin configuration for the runner in each
          # version, which the darwin job activates on the runner
          # (tests/darwin-system/runner-darwin.sh).
          {
            name = "runner-darwin/v1";
            path = (probe.runnerDarwinOf "v1").darwinConfigurations.runner-darwin.system;
          }
          {
            name = "runner-darwin/v2";
            path = (probe.runnerDarwinOf "v2").darwinConfigurations.runner-darwin.system;
          }
          # The activation package of the home-manager configuration
          # of `runner` in each version, which the script runs by
          # hand.
          {
            name = "runner-darwin/home-v1";
            path = (probe.runnerDarwinOf "v1").homeConfigurations."runner@runner-darwin".activationPackage;
          }
          {
            name = "runner-darwin/home-v2";
            path = (probe.runnerDarwinOf "v2").homeConfigurations."runner@runner-darwin".activationPackage;
          }
        ];

    in
    {
      # Duplicated in configs/flake-parts/caisson/partitions/formatter.nix:
      # the formatter partition is a separate evaluation of the modules
      # of the top configuration, so sharing the settings would need more
      # wiring than the duplication. The check of the formatter is a
      # check for x86_64-linux.
      treefmt = {
        programs.nixfmt.enable = true;
        flakeCheck = system == "x86_64-linux";
      };
      checks =
        if system == "x86_64-linux" then
          linuxChecks
        else if system == "aarch64-darwin" then
          darwinChecks
        else
          { };
      # The checks of the consumer of tests/integration/checks-evaluation,
      # published as `checks-evaluation-<name>`. Evaluating them forces
      # the exports of the producer, whose checks configuration is
      # declared with dependencies that throw when they are forced, as a
      # `nix flake check` of the consumer does.
      caisson.checks = lib.mkIf (system == "x86_64-linux") {
        checks-evaluation.top = checksEvaluationConsumerOutputs;
      };
    };

  # A system-manager configuration activated in a container of each
  # distribution of tests/system-manager/container-distros.nix,
  # through sequences of changes, as
  # `system-manager-<distribution>`. The container runs in the
  # build sandbox only where Nix runs with
  # `auto-allocate-uids = true`, so the tests are not checks
  # `nix flake check` builds; the workflow builds them by name. The
  # top configuration publishes them as its `containerTests` output.
  flake.containerTests.x86_64-linux =
    let
      distros = builtins.attrNames (
        import (root + "/tests/system-manager/container-distros.nix") {
          inputs = testInputs;
          pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
        }
      );
    in
    builtins.listToAttrs (
      builtins.map (distro: {
        name = "system-manager-${distro}";
        value = import (root + "/tests/system-manager/container.nix") {
          inputs = testInputs;
          inherit distro;
          sequence = systemManagerSequence;
        };
      }) distros
    );

  # A guest of a caisson-microvm configuration on cloud-hypervisor,
  # which the host runs through caisson's `microvm-host` NixOS
  # module and the units of microvm.nix's host module
  # (tests/microvm-host-vm). The guest runs inside the test VM, so
  # it needs nested KVM. On a CI runner, which is itself a VM, the
  # guest is three levels deep and does not finish booting within
  # the start timeout, so the test is not a check; it is built by
  # name on a machine with KVM. The top configuration publishes it as its
  # `nestedVmTests` output.
  flake.nestedVmTests.x86_64-linux.microvm-host-vm = import (root + "/tests/microvm-host-vm") {
    inputs = testInputs;
    pkgs = testPkgsOf.x86_64-linux;
  };
}
