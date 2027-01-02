# SPDX-License-Identifier: MIT
#
# The cases of tests/deferred-errors/check.sh: deferred configurations
# and package set selections that fail, each with a line of the
# message it must fail with. `lib`
# is caisson's composed library, and `nixops4` the NixOps4 source,
# whose component modules the NixOps4 integrations evaluate. The
# resources use a provider written here, `probe`, whose resource
# type `exec` has the output `stdout`, so nothing of NixOps4's flake
# outputs is evaluated.
#
# Each case is `{ value; message; }`: forcing `value` must fail, and the
# error must contain `message` as written.
{ lib, nixops4 }:
let
  system = "x86_64-linux";

  # The NixOps4 source as the integrations check it: its component
  # modules, and a module collection that holds `nixops4Provider`.
  ecosystemSrc = {
    outPath = nixops4;
    modules.nixops4Provider = { };
  };

  provider =
    { lib, ... }:
    {
      executable = "/bin/probe";
      resourceTypes.exec = {
        description = "A resource with the output `stdout`.";
        requireState = false;
        inputs.options.value = lib.mkOption {
          type = lib.types.str;
          default = "";
        };
        outputs.options.stdout = lib.mkOption { type = lib.types.str; };
      };
    };

  # A native composite with the module `module`.
  composite =
    lib: module:
    lib.caisson.caisson-nixops4-composite.mkConfiguration {
      ecosystemSrc = _dependencies: ecosystemSrc;
      configModule = module;
    };

  # A native resource of the type `exec` with the module `module`.
  resource =
    lib: module:
    lib.caisson.caisson-nixops4-resource.mkConfiguration {
      ecosystemSrc = _dependencies: ecosystemSrc;
      configModule =
        { providers, ... }:
        {
          imports = [ module ];
          providers.probe = provider;
          type = providers.probe.exec;
        };
    };

  # A top configuration whose root composite `nixops4` has the module `module`.
  topWith =
    module:
    lib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.caisson-nixops4-composite.nixops4 = composite lib module;
        };
    };

  # A top configuration whose root is an upstream-compatible nixops4 configuration
  # made from `modules`.
  upstreamTopWith =
    modules:
    lib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.nixops4.nixops4 = lib.caisson.nixops4.mkConfiguration {
            ecosystemSrc = _dependencies: ecosystemSrc;
            configModule.imports = modules;
          };
        };
    };

  # A top configuration whose root `nixops4`, of the integration
  # `integration`, a nixops4 or a native composite root, has the
  # NixOps4 source `src`.
  wrongSourceTop =
    integration: src:
    lib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.${integration}.nixops4 = lib.caisson.${integration}.mkConfiguration {
            ecosystemSrc = _dependencies: src;
            configModule = { };
          };
        };
    };

  # The value of the configuration `inner` of the integration
  # `integration` whose source is `src`, in a top configuration with no
  # system.
  wrongSourceValue =
    integration: src:
    (lib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.${integration}.inner = lib.caisson.${integration}.mkConfiguration (
            {
              ecosystemSrc = _dependencies: src;
            }
            // (if integration == "colmena" then { hive = { }; } else { configModule = { }; })
          );
        };
    }).caisson.manifest.children.${integration}.inner.value;

  # The root of a top configuration, finalized with the deploying system alone, as
  # `getProviders` finalizes it: every output fails when it is read.
  rootOf =
    top:
    let
      children = top.caisson.manifest.children;
    in
    (children.caisson-nixops4-composite or children.nixops4).nixops4.finalize {
      args.resourceProviderSystem = system;
      argsSource = _: "the check";
    };

  # The root `nixops4` of the integration `integration`, a nixops4 or
  # a native composite root that names `lib` in
  # `ecosystemArgs.specialArgs`, finalized. A nixops4 root holds the
  # member `m`, a composite.
  nixops4SpecialLibRoot =
    integration:
    let
      top = lib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.${integration}.nixops4 =
              lib.caisson.${integration}.mkConfigurationWithEcosystemArgs
                {
                  ecosystemSrc = _dependencies: ecosystemSrc;
                  ecosystemArgs.specialArgs.lib = "a string";
                  configModule = if integration == "nixops4" then { members.m = { }; } else { };
                };
          };
      };
    in
    top.caisson.manifest.children.${integration}.nixops4.finalize {
      args = {
        resourceProviderSystem = system;
        outputValues.m = { };
      };
      argsSource = _: "the check";
    };

  # The start of the refusal of `lib` in `ecosystemArgs.specialArgs`
  # that names the integration `integration`. It is built here, so
  # the code that an error shows around a case's `value` leaves it out.
  nixops4LibRefusal = integration: "caisson.${integration}: `ecosystemArgs.specialArgs` names `lib`";

  # A composite module whose resource `reader` reads the output
  # `stdout` of its member `source`.
  readerModule =
    { lib, members, ... }:
    {
      caisson.children.caisson-nixops4-resource = {
        source = resource lib { };
        reader = resource lib { inputs.value = members.source.outputs.stdout; };
      };
    };

  # caisson's library composed as `lib` is, with the system `system`
  # in force, so that a resource has NixOS configurations nested in it.
  # The nixops4-nixos source holds the `apply` NixOS module that the
  # `nixops4-apply` module imports.
  systemLib = lib.caisson-core.mkLib {
    inherit (lib.caisson-core.libManifest) dependencies;
    systems = [ system ];
    defaultEcosystemSrc = _dependencies: {
      nixops4-nixos = {
        outPath = nixops4;
        modules.nixos.apply = { };
      };
    };
    modules = lib: lib.caisson-core.mkModules ../../modules;
    libOverlays = lib: lib.caisson-core.mkLibOverlays ../../lib-overlays;
  };

  # The stub source in `dir` without the files `files`, each a path
  # relative to `dir`.
  without =
    dir: files:
    builtins.path {
      path = dir;
      name = "stub-source";
      filter = path: _type: !(builtins.elem (lib.removePrefix "${toString dir}/" path) files);
    };
  hjemFiles = [
    "modules/nixos/systemd.nix"
    "manifest/v3.cue"
    "cli/package.nix"
  ];
  systemManagerFiles = [
    "nix/modules/default.nix"
    "nix/modules/upstream/nixpkgs/default.nix"
    "nix/modules/upstream/nixpkgs/userborn.nix"
    "nix/packages/wrapper.nix"
    "package.nix"
  ];
  nixosFiles = [ "nixos/modules/config/nix.nix" ];
  # A system-manager source as the integration checks it: its files,
  # and the userborn flake that a system-manager flake pins.
  systemManagerFlake = src: {
    outPath = src;
    inputs.userborn = { };
  };

  # The value of the configuration `box` of the integration
  # `integration`, in a structural top configuration whose sources of hjem,
  # system-manager, and NixOS are the stub sources, with those of
  # `sources` in their place or beside them.
  stubSourceValue =
    integration: sources:
    (stubManifest integration sources (
      lib:
      lib.caisson.${integration}.mkConfiguration {
        configModule = { };
      }
    )).value;

  # The manifest of the configuration `box` that `configuration`
  # returns from the library of such a top configuration.
  stubManifest =
    integration: sources: configuration:
    let
      stubLib = lib.caisson-core.mkLib {
        inherit (lib.caisson-core.libManifest) dependencies;
        systems = [ system ];
        defaultEcosystemSrc =
          _dependencies:
          {
            hjem = ./sources/hjem;
            system-manager = systemManagerFlake ./sources/system-manager;
            nixos = ./sources/nixos;
          }
          // sources;
        modules = lib: lib.caisson-core.mkModules ../../modules;
        libOverlays = lib: lib.caisson-core.mkLibOverlays ../../lib-overlays;
      };
      top = stubLib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.${integration}.box = configuration lib;
          };
      };
    in
    top.caisson.manifest.children.system.${system}.children.${integration}.box;

  # The value of the microvm configuration `box`, whose NixOS source is
  # the stand-in source of tests/unit and whose `microvmSrc` is the
  # argument `microvmSrc`.
  microvmValue =
    microvmSrc:
    (stubManifest "nixos" { } (
      lib:
      lib.caisson.microvm.mkConfiguration {
        ecosystemSrc = _dependencies: ../unit/nixos-stub;
        inherit microvmSrc;
        configModule = { };
      }
    )).value;

  # A resource holding the NixOS configurations `first` and `second`,
  # whose NixOS source is the stand-in source of tests/unit. The value
  # is the NixOS configuration the resource deploys, which the NixOS
  # adapter refuses.
  twoNixosValue =
    let
      top = systemLib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-composite.nixops4 = composite lib (
              { lib, ... }:
              {
                caisson.children.caisson-nixops4-resource.machine = resource lib (
                  { lib, ... }:
                  {
                    caisson.children.nixos = lib.genAttrs [ "first" "second" ] (
                      _:
                      lib.caisson.nixos.mkConfiguration {
                        ecosystemSrc = _dependencies: ../unit/nixos-stub;
                        configModule = { };
                      }
                    );
                  }
                );
              }
            );
          };
      };
      root = top.caisson.manifest.children.caisson-nixops4-composite.nixops4.finalize {
        args = {
          resourceProviderSystem = system;
          outputValues.machine = { };
        };
        argsSource = _: "the check";
      };
    in
    root.children.caisson-nixops4-resource.machine.value.config.nixos.configuration;

  # Package sets that fail when they are read, as a package config
  # with no nixpkgs source fails.
  failingPkgSets = {
    default = throw "the package set `default` fails";
    stable = throw "the package set `stable` fails";
  };
  pkgSetMessages = {
    context = "the check";
    what = "the probe configuration";
  };
  pkgSetContext = "while selecting the package set that the probe configuration runs on, from the package sets default, stable";
in
{
  # An output NixOps4 has not passed names its member path from the
  # root.
  missingOutput = {
    value = (rootOf (topWith readerModule)).outputs.export;
    message = "caisson-deferred: needs outputValues.source.stdout";
  };

  # Output values given as a string where the root declares an attrset
  # of members fail with an error that names the path they were given
  # at.
  outputValuesNotASet = {
    value =
      ((topWith readerModule).caisson.manifest.children.caisson-nixops4-composite.nixops4.finalize {
        args = {
          resourceProviderSystem = system;
          outputValues = "none";
        };
        argsSource = _: "the check";
      }).outputs.export;
    message = "caisson-deferred: the args given at outputValues are a string";
  };

  # The member path of an output inside nested composites holds each
  # composite.
  missingNestedOutput = {
    value =
      (rootOf (
        topWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-composite.a = composite lib (
              { lib, ... }:
              {
                caisson.children.caisson-nixops4-composite.b = composite lib readerModule;
              }
            );
          }
        )
      )).outputs.export;
    message = "caisson-deferred: needs outputValues.a.b.source.stdout";
  };

  # The same holds for an upstream composite nested in another
  # composite.
  missingUpstreamNestedOutput = {
    value =
      (rootOf (upstreamTopWith [
        (
          { providers, members, ... }:
          {
            providers.probe = provider;
            members.g.members.h.members.source.type = providers.probe.exec;
            members.g.members.reader = {
              type = providers.probe.exec;
              inputs.value = members.g.members.h.members.source.outputs.stdout;
            };
          }
        )
      ])).outputs.export;
    message = "caisson-deferred: needs outputValues.g.h.source.stdout";
  };

  # Which members a composite has may not depend on their outputs.
  membersFromOutputs = {
    value =
      (rootOf (
        topWith (
          { lib, members, ... }:
          {
            caisson.children.caisson-nixops4-resource = {
              source = resource lib { };
            }
            // lib.optionalAttrs (members.source.outputs.stdout == "more") {
              extra = resource lib { };
            };
          }
        )
      )).argsNeeded;
    message = "the composite at the root uses its members, or their";
  };

  # The error names the composite that reads them. Here that composite
  # is nested in the root composite.
  nestedMembersFromOutputs = {
    value =
      (rootOf (
        topWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-composite.a = composite lib (
              { lib, members, ... }:
              {
                caisson.children.caisson-nixops4-resource = lib.optionalAttrs (members ? source) {
                  source = resource lib { };
                };
              }
            );
          }
        )
      )).argsNeeded;
    message = "the composite at a uses its members, or their";
  };

  # Whether an upstream member is a composite or a resource may not
  # depend on the outputs of another member.
  upstreamKindFromOutputs = {
    value =
      (rootOf (upstreamTopWith [
        (
          { providers, members, ... }:
          {
            providers.probe = provider;
            members.source.type = providers.probe.exec;
            members.dynamic =
              if members.source.outputs.stdout == "resource" then
                { type = providers.probe.exec; }
              else
                { members.inner.type = providers.probe.exec; };
          }
        )
      ])).argsNeeded;
    message = "the composite at the root uses its members, or their";
  };

  # A resource may not compute the names of its outputs from the values
  # of those outputs.
  skeletonFromOwnOutputs = {
    value =
      (rootOf (
        topWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-resource.selfish = resource lib (
              { config, ... }:
              {
                outputsSkeleton = lib.mkForce (
                  {
                    stdout = { };
                  }
                  // lib.optionalAttrs (config.outputs.stdout == "more") { extra = { }; }
                );
              }
            );
          }
        )
      )).argsNeeded;
    message = "the resource at selfish uses its outputs in its";
  };

  # A member is a composite or a resource.
  compositeAndResource = {
    value =
      (rootOf (
        topWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-resource.x = resource lib { };
            caisson.children.caisson-nixops4-composite.x = composite lib { };
          }
        )
      )).argsNeeded;
    message = "`x` both as a composite and as a";
  };

  # The root of the upstream-compatible integration is a composite: a
  # root that sets `type` is refused where its members are read, as
  # NixOps4 refuses a root that is a resource.
  upstreamRootThatIsAResource = {
    value =
      (rootOf (upstreamTopWith [
        (
          { providers, ... }:
          {
            providers.probe = provider;
            type = providers.probe.exec;
          }
        )
      ])).outputs.export;
    message = "the root sets `type`, which makes it a resource. NixOps4 requires";
  };

  # A flake publishes one root as `nixops4`.
  twoRoots = {
    value =
      (lib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-composite.nixops4 = composite lib { };
            caisson.children.nixops4.nixops4 = lib.caisson.nixops4.mkConfiguration {
              ecosystemSrc = _dependencies: ecosystemSrc;
            };
          };
      }).nixops4;
    message = "nixops4: this output holds a single value, but these configurations";
  };

  # A source of another ecosystem is refused with the configuration,
  # the key, and the file it lacks: here the NixOps4 source as the
  # flake-parts source of a flake-parts configuration. It holds a
  # `flake.nix`, and not the `lib.nix` of flake-parts, which the
  # refusal names first. The value of the configuration fails with the
  # refusal.
  ecosystemSrcOfTheWrongKind = {
    value =
      (lib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.flake-parts.inner = lib.caisson.flake-parts.mkConfiguration {
              ecosystemSrc = _dependencies: nixops4;
              configModule = { };
            };
          };
      }).caisson.manifest.children.flake-parts.inner.value;
    message = "caisson.flake-parts: the `flake-parts` ecosystem source of the flake-parts configuration `inner` does not hold `lib.nix`";
  };

  # The refusal of a source of another ecosystem opens with
  # `caisson.<name>`, the integration whose constructor made the
  # configuration. disko reads its ecosystem through caisson-disko,
  # colmena through caisson-colmena, and the nixops4 integrations
  # through caisson-nixops4-resource, so each is checked beside the
  # integration it reads through. The NixOps4 source is the source of
  # another ecosystem for disko and colmena, and the stub hjem source
  # for NixOps4. A `message` that starts with `error: ` matches the
  # refusal from its first word.
  # Each `message` stands two lines above `value`, so the code that
  # the error shows around `value` leaves the message out.
  diskoSourceOfTheWrongKind = {
    message = "caisson.disko: the `disko` ecosystem source of the disko configuration `inner`";
    # The NixOps4 source as the disko source.
    value = wrongSourceValue "disko" nixops4;
  };
  caissonDiskoSourceOfTheWrongKind = {
    message = "error: caisson.caisson-disko: the `disko` ecosystem source of the caisson-disko configuration `inner`";
    # The NixOps4 source as the disko source.
    value = wrongSourceValue "caisson-disko" nixops4;
  };
  colmenaSourceOfTheWrongKind = {
    message = "error: caisson.colmena: the `colmena` ecosystem source of the colmena configuration `inner`";
    # The NixOps4 source as the colmena source.
    value = wrongSourceValue "colmena" nixops4;
  };
  caissonColmenaSourceOfTheWrongKind = {
    message = "error: caisson.caisson-colmena: the `colmena` ecosystem source of the caisson-colmena configuration `inner`";
    # The NixOps4 source as the colmena source.
    value = wrongSourceValue "caisson-colmena" nixops4;
  };
  compositeSourceOfTheWrongKind = {
    message = "error: caisson.caisson-nixops4-composite: the `nixops4` ecosystem source";
    # The stub hjem source as the NixOps4 source.
    value = (rootOf (wrongSourceTop "caisson-nixops4-composite" ./sources/hjem)).value;
  };
  nixops4SourceOfTheWrongKind = {
    message = "error: caisson.nixops4: the `nixops4` ecosystem source";
    # The stub hjem source as the NixOps4 source.
    value = (rootOf (wrongSourceTop "nixops4" ./sources/hjem)).value;
  };
  resourceSourceOfTheWrongKind = {
    message = "error: caisson.caisson-nixops4-resource: the `nixops4` ecosystem source";
    # The stub hjem source as the NixOps4 source of a member resource.
    value =
      (rootOf (
        topWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-resource.machine =
              lib.caisson.caisson-nixops4-resource.mkConfiguration
                {
                  ecosystemSrc = _dependencies: ./sources/hjem;
                  configModule = { };
                };
          }
        )
      )).argsNeeded;
  };

  # The refusal of the source of a package config names the nixpkgs
  # integration, whose constructor made the package config.
  nixpkgsSourceOfTheWrongKind = {
    message = "caisson.nixpkgs: the `nixpkgs` ecosystem source of the package config `default`";
    # The NixOps4 source as the nixpkgs source.
    value =
      (lib.caisson-core.mkLib {
        inherit (lib.caisson-core.libManifest) dependencies;
        systems = [ system ];
        pkgSets = lib: {
          default = lib.caisson.nixpkgs.mkConfiguration { ecosystemSrc = _dependencies: nixops4; };
        };
        modules = lib: lib.caisson-core.mkModules ../../modules;
        libOverlays = lib: lib.caisson-core.mkLibOverlays ../../lib-overlays;
      }).caisson.nixpkgs.pkgSets.default.children.nixpkgs.${system}.value;
  };

  # The source of a key that holds files is refused as not a source
  # tree when it is not a path, a string that starts with `/`, or an
  # attribute set whose `outPath` is one of them. A flake reference
  # written as a string is such a source.
  ecosystemSrcThatIsNotASourceTree = {
    value =
      (lib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.flake-parts.inner = lib.caisson.flake-parts.mkConfiguration {
              ecosystemSrc = _dependencies: "github:hercules-ci/flake-parts";
              configModule = { };
            };
          };
      }).caisson.manifest.children.flake-parts.inner.value;
    message = "the `flake-parts` ecosystem source of the flake-parts configuration `inner` is not a source tree";
  };

  # A source that is a function is refused, and the refusal names its
  # type, since a function has no text to show.
  ecosystemSrcThatIsAFunction = {
    value =
      (lib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.flake-parts.inner = lib.caisson.flake-parts.mkConfiguration {
              ecosystemSrc = _dependencies: (x: x);
              configModule = { };
            };
          };
      }).caisson.manifest.children.flake-parts.inner.value;
    message = "(a lambda)";
  };

  # The `colmena` key reads only attributes of its source. A source
  # that is an integer publishes none of them, and the refusal names
  # the type of the source.
  colmenaSourceThatIsAnInteger = {
    value =
      (lib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.caisson-colmena.inner = lib.caisson.caisson-colmena.mkConfiguration {
              ecosystemSrc = _dependencies: 5;
            };
          };
      }).caisson.manifest.children.caisson-colmena.inner.value;
    message = "The source is the source that `ecosystemSrc` gives (an int).";
  };

  # The `ecosystemSrc` of a configuration is taken before
  # `defaultEcosystemSrc` and the dependency named by the key, so the
  # refusal offers those two where the configuration sets no
  # `ecosystemSrc`.
  ecosystemSrcOfTheWrongKindRemedies = {
    value =
      (lib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.flake-parts.inner = lib.caisson.flake-parts.mkConfiguration {
              ecosystemSrc = _dependencies: nixops4;
              configModule = { };
            };
          };
      }).caisson.manifest.children.flake-parts.inner.value;
    message = "configuration. Where the configuration sets no `ecosystemSrc`, returning the source as";
  };

  # The `nixpkgs-lib` entry reads the source the mkLib call supplies,
  # from `defaultEcosystemSrc` or the `nixpkgs-lib` dependency. A
  # source that holds no library is refused with those two
  # declarations, and not with the `ecosystemSrc` of a configuration,
  # which does not select it. The stub hjem source holds no library.
  nixpkgsLibSourceOfTheWrongKind = {
    value =
      (lib.caisson-core.mkLib {
        dependencies.nixpkgs-lib = ./sources/hjem;
        extraLibOverlayImports = _lib: [ lib.caisson-core.libManifest.libOverlays.nixpkgs-lib ];
      }).mkOption;
    message = "Return such a source as `nixpkgs-lib` from the `defaultEcosystemSrc` function of the";
  };

  # A `nixpkgs-lib` source that is a relative string is refused as not
  # a source tree.
  nixpkgsLibSourceThatIsNotASourceTree = {
    value =
      (lib.caisson-core.mkLib {
        dependencies.nixpkgs-lib = "lib";
        extraLibOverlayImports = _lib: [ lib.caisson-core.libManifest.libOverlays.nixpkgs-lib ];
      }).mkOption;
    message = "the `nixpkgs-lib` ecosystem source of the library is not a source tree";
  };

  # The `nixpkgs-lib` that `defaultEcosystemSrc` returns is taken
  # before the dependency of that name. So the refusal of a source
  # that `defaultEcosystemSrc` returns offers the dependency for where
  # the function returns no `nixpkgs-lib`.
  nixpkgsLibSourceOfTheWrongKindFromDefaultEcosystemSrc = {
    value =
      (lib.caisson-core.mkLib {
        dependencies.hjem = ./sources/hjem;
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.hjem; };
        extraLibOverlayImports = _lib: [ lib.caisson-core.libManifest.libOverlays.nixpkgs-lib ];
      }).mkOption;
    message = "mkLib call. Where that function returns no `nixpkgs-lib`, pinning the source under the";
  };

  # With no source, the `nixpkgs-lib` entry is refused with both
  # declarations that supply one, `defaultEcosystemSrc` among them.
  nixpkgsLibWithoutSource = {
    value =
      (lib.caisson-core.mkLib {
        dependencies = { };
        extraLibOverlayImports = _lib: [ lib.caisson-core.libManifest.libOverlays.nixpkgs-lib ];
      }).mkOption;
    message = "Or return a source as `nixpkgs-lib` from the `defaultEcosystemSrc` function";
  };

  # A resource deploys a single NixOS configuration. The NixOS adapter
  # refuses a resource holding two, and names the path of each.
  twoNixosFirst = {
    value = twoNixosValue;
    message = "  system ${system} / nixos first";
  };
  twoNixosSecond = {
    value = twoNixosValue;
    message = "  system ${system} / nixos second";
  };

  # A package set that fails names the configuration that runs on it
  # and the package sets it is selected from, on every path of the
  # selection: a `defaultPkgs` selection, the set named `default` where
  # no configuration selects, and the account of the selection that a
  # manifest records under `pkgSet`.
  pkgSetSelected = {
    value = lib.caisson.integrations.pkgSetOf pkgSetMessages {
      defaultPkgs = pkgSets: pkgSets.stable;
    } failingPkgSets;
    message = pkgSetContext;
  };

  pkgSetDefault = {
    value = lib.caisson.integrations.pkgSetOf pkgSetMessages { } failingPkgSets;
    message = pkgSetContext;
  };

  pkgSetAccount = {
    value =
      (lib.caisson.integrations.pkgSetAccountOf {
        own = false;
        perSystem = true;
        inherit (pkgSetMessages) what;
      } { defaultPkgs = pkgSets: pkgSets.stable; } failingPkgSets).name;
    message = pkgSetContext;
  };

  # An integration refuses a source that lacks a file it reads directly
  # from the source, with a message that names the configuration and
  # the key, before anything reads the file: hjem, system-manager, and
  # the NixOS source of a system-manager configuration, each given a
  # stub source (sources) with every file but those named.
  hjemSourceLacksFiles = {
    value = stubSourceValue "hjem" { hjem = without ./sources/hjem hjemFiles; };
    message = "caisson.hjem: the `hjem` ecosystem source of the hjem configuration `box` for ${system} does not hold `modules/nixos/systemd.nix`, `manifest/v3.cue`, and `cli/package.nix`.";
  };
  systemManagerSourceLacksFiles = {
    value = stubSourceValue "system-manager" {
      system-manager = systemManagerFlake (without ./sources/system-manager systemManagerFiles);
    };
    message = "caisson.system-manager: the `system-manager` ecosystem source of the system-manager configuration `box` for ${system} does not hold `nix/modules/default.nix`, `nix/modules/upstream/nixpkgs/default.nix`, `nix/modules/upstream/nixpkgs/userborn.nix`, `nix/packages/wrapper.nix`, and `package.nix`.";
  };
  systemManagerNixosSourceLacksFiles = {
    value = stubSourceValue "system-manager" {
      nixos = without ./sources/nixos nixosFiles;
    };
    message = "caisson.system-manager: the `nixos` ecosystem source of the system-manager configuration `box` for ${system} does not hold `nixos/modules/config/nix.nix`.";
  };

  # A key that no configuration argument selects is refused with the
  # declarations that select it: the `defaultEcosystemSrc` function of
  # the mkLib call and the dependency named by the key. A system-manager
  # configuration's `ecosystemSrc` selects its system-manager source,
  # and the `nixos` source comes from the composition.
  systemManagerNixosSourceRemedies = {
    value = stubSourceValue "system-manager" {
      nixos = without ./sources/nixos nixosFiles;
    };
    message = "Return such a source as `nixos` from the `defaultEcosystemSrc` function of the mkLib";
  };

  # A nix-darwin configuration's `ecosystemSrc` selects its nix-darwin
  # source, and the `nixpkgs` source comes from the composition.
  darwinNixpkgsSourceRemedies = {
    value = stubSourceValue "nix-darwin" {
      nix-darwin = ./sources/nix-darwin;
      nixpkgs = ./sources/hjem;
    };
    message = "Return such a source as `nixpkgs` from the `defaultEcosystemSrc` function of the mkLib";
  };

  # A microvm configuration's `microvmSrc` selects its microvm.nix
  # source, so the refusals of a `microvmSrc` that is not a function and
  # of a source of another ecosystem name `microvmSrc` and the microvm
  # integration. For a source of another ecosystem, the
  # remedy and the line that says how the source was selected name
  # `microvmSrc`. Each `message` stands two lines above `value`, so the
  # code that the error shows around `value` leaves the message out.
  microvmSrcNotAFunction = {
    message = "caisson.microvm: the `microvmSrc` of the nixos configuration `box`";
    # A `microvmSrc` that is a string.
    value = microvmValue "not-a-function";
  };
  microvmSrcOfTheWrongKind = {
    message = "Select such a source with `microvmSrc = dependencies: dependencies.<name>;` on the";
    # The stub hjem source as the microvm.nix source.
    value = microvmValue (_dependencies: ./sources/hjem);
  };
  microvmSrcOfTheWrongKindPrefix = {
    message = "caisson.microvm: the `microvm` ecosystem source of the nixos configuration `box`";
    # The stub hjem source as the microvm.nix source.
    value = microvmValue (_dependencies: ./sources/hjem);
  };
  microvmSrcOfTheWrongKindSelection = {
    message = "The source is the source that `microvmSrc` gives";
    # The stub hjem source as the microvm.nix source.
    value = microvmValue (_dependencies: ./sources/hjem);
  };

  # A caisson NixOS module that reads a source the composition declares
  # refuses a source of another ecosystem with the declarations that
  # select it, since no configuration argument selects it. Here the
  # `disko` module gets the stub hjem source as `disko`.
  nixosModuleSourceRemedies = {
    value =
      (stubManifest "nixos" { disko = ./sources/hjem; } (
        lib:
        lib.caisson.nixos.mkConfiguration {
          ecosystemSrc = _dependencies: ../unit/nixos-stub;
          extraModuleImports = lib: [ lib.caisson.modules.nixos.disko ];
          configModule = { };
        }
      )).value.config;
    message = "Return such a source as `disko` from the `defaultEcosystemSrc` function of the mkLib";
  };

  # The bridge for the daemon options that NixOS' nix.nix declares
  # disables a module of system-manager. A system-manager source that
  # no longer holds that module is refused, with the file and the
  # advice to remove the bridge. The stub system-manager source holds
  # no such module.
  systemManagerSourceLacksDisabledModule = {
    value = stubSourceValue "system-manager" {
      nixos = ./sources/nixos-daemon-options;
    };
    message = "caisson.system-manager: the `system-manager` ecosystem source of the system-manager configuration `box` for ${system} does not hold `nix/modules/upstream/nixpkgs/nix.nix`, the module that caisson's bridge for the `nix.enable` and `nix.package` declarations of NixOS' nixos/modules/config/nix.nix disables (`compatModulesFor` in lib-overlays/system-manager). The clash it bridges is gone, so the bridge can be removed.";
  };

  # A system-manager configuration refuses a special argument caisson
  # supplies and `overlays` in `ecosystemArgs`, with a message that
  # names the system-manager integration. The configuration's checks
  # fail with the refusal, and the stub sources
  # evaluate no further than that.
  systemManagerSpecialArgsRefusal = {
    value =
      (stubManifest "system-manager" { } (
        lib:
        lib.caisson.system-manager.mkConfigurationWithEcosystemArgs {
          configModule = { };
          ecosystemArgs.specialArgs.lib = lib;
        }
      )).checks;
    message = "caisson.system-manager: `ecosystemArgs.specialArgs` names `lib`, which caisson supplies";
  };
  systemManagerOverlaysRefusal = {
    value =
      (stubManifest "system-manager" { } (
        lib:
        lib.caisson.system-manager.mkConfigurationWithEcosystemArgs {
          configModule = { };
          ecosystemArgs.overlays = [ (_final: _prev: { }) ];
        }
      )).checks;
    message = "caisson.system-manager: the system-manager configuration `box` for ${system} passes `overlays` in `ecosystemArgs`";
  };

  # A system-manager configuration on a nixpkgs release that its
  # system-manager does not support is refused with a message that
  # names the configuration and the entry point that admits
  # `allowUnsupportedNixpkgs`. The stub system-manager supports the
  # release 0.0 alone.
  systemManagerUnsupportedReleaseRefusal = {
    value = stubSourceValue "system-manager" { };
    message = "caisson.system-manager: the system-manager configuration `box` for ${system} runs on nixpkgs ${lib.trivial.release}, and this system-manager supports nixpkgs 0.0. Declare it with `mkConfigurationWithEcosystemArgs` and pass `ecosystemArgs.allowUnsupportedNixpkgs = true;` to evaluate it anyway.";
  };

  # The refusal of a home-manager source other than the one the
  # composition declares opens with the entry point that declares the
  # configuration, and names the configuration: a home-manager-minimal
  # configuration whose `ecosystemSrc` selects
  # tests/pinned-world/second-home-manager, where the composition
  # declares the home-manager stub of tests/unit.
  homeManagerMinimalSecondSourceRefusal = {
    value =
      (stubManifest "home-manager" { home-manager = ../unit/home-manager-stub; } (
        lib:
        lib.caisson.home-manager-minimal.mkConfiguration {
          ecosystemSrc = _dependencies: ../pinned-world/second-home-manager;
          configModule = { };
        }
      )).value;
    message = "caisson.home-manager-minimal: the home-manager configuration `box` for ${system} names";
  };

  # A nixops4 root that names `lib` in `ecosystemArgs.specialArgs` is
  # refused with the name of the nixops4 entry point, for the root and
  # for its member `m`, which gets the same special arguments. A native
  # composite root is refused with the name of the native entry point.
  nixops4RootRefusalNamesNixops4 = {
    value = builtins.attrNames (nixops4SpecialLibRoot "nixops4").value.config;
    message = nixops4LibRefusal "nixops4";
  };
  nixops4MemberRefusalNamesNixops4 = {
    value =
      let
        root = nixops4SpecialLibRoot "nixops4";
      in
      builtins.attrNames root.children.caisson-nixops4-composite.m.value.config;
    message = nixops4LibRefusal "nixops4";
  };
  nativeCompositeRefusalNamesItself = {
    value = builtins.attrNames (nixops4SpecialLibRoot "caisson-nixops4-composite").value.config;
    message = nixops4LibRefusal "caisson-nixops4-composite";
  };

  # A nixops4 root checks its tags as every other configuration does.
  # The `message` stands two lines above `value`, so the code that the
  # error shows around `value` leaves the message out.
  nixops4RootRefusesBadTags = {
    message = "is a list of strings, but";
    # A root whose tags hold an integer.
    value =
      let
        root = rootOf (
          lib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixops4.nixops4 = lib.caisson.nixops4.mkConfiguration {
                  ecosystemSrc = _dependencies: ecosystemSrc;
                  configModule = { };
                  tags = [ 1 ];
                };
              };
          }
        );
      in
      builtins.attrNames root.value.config;
  };

  # A check that names a category declared only in a deferred
  # configuration is refused, and the refusal names the deferred
  # configurations nested in the top configuration, whose categories do not
  # count. The `message` stands three lines above `value`, so the code
  # that the error shows around `value` leaves the message out.
  undeclaredCategoryNamesDeferredConfigurations = {
    message = "does not count. The top configuration nests the deferred configuration at children.caisson-nixops4-composite.deploy";
    # The check `boots` of `inner` names `hardware`, which only the
    # composite `deploy` declares.
    value =
      let
        top = systemLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.structural.inner = lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule.perSystem.caisson.checks.boots = {
                  derivation = derivation {
                    name = "boots";
                    inherit system;
                    builder = "/bin/sh";
                  };
                  category = "hardware";
                };
              };
              caisson.children.caisson-nixops4-composite.deploy = composite lib {
                caisson.checkCategories.hardware = {
                  description = "The machine boots on its hardware.";
                  volatile = false;
                };
              };
            };
        };
      in
      top.checks.${system}.boots.drvPath;
  };

  # `extraSpecialArgs` in `ecosystemArgs` is refused with a message
  # that names `specialArgs`, for any name in it, `pkgs` included.
  systemManagerExtraSpecialArgsRefusal = {
    value =
      (stubManifest "system-manager" { } (
        lib:
        lib.caisson.system-manager.mkConfigurationWithEcosystemArgs {
          configModule = { };
          ecosystemArgs.extraSpecialArgs.foo = "bar";
        }
      )).checks;
    message = "caisson.system-manager: the system-manager configuration `box` for ${system} passes `extraSpecialArgs` in `ecosystemArgs`";
  };
  systemManagerExtraSpecialArgsPkgsRefusal = {
    value =
      (stubManifest "system-manager" { } (
        lib:
        lib.caisson.system-manager.mkConfigurationWithEcosystemArgs {
          configModule = { };
          ecosystemArgs.extraSpecialArgs.pkgs = 1;
        }
      )).checks;
    message = "passes `extraSpecialArgs` in `ecosystemArgs`, which system-manager deprecates. Pass special arguments in `ecosystemArgs.specialArgs`.";
  };

  # A NixOS configuration with no `nixos` ecosystem source is refused
  # with a message that names it, in a top configuration whose other NixOS
  # configuration, `good`, selects the stand-in source in
  # tests/unit.
  nixosSourceMissing = {
    value =
      let
        top = systemLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.good = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = _dependencies: ../unit/nixos-stub;
                configModule = { };
              };
              caisson.children.nixos.bad = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = _dependencies: null;
                configModule = { };
              };
            };
        };
      in
      top.configurations.nixos.bad.config.system.build.toplevel;
    message = "caisson.nixos: the nixos configuration `bad` for ${system} has no `nixos` ecosystem source.";
  };
}
