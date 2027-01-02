# SPDX-License-Identifier: MIT
#
# The system-manager integration: it owns the `systemManager`
# class and evaluates it as `makeSystemConfig` from the
# system-manager flake does. A system-manager configuration is the system
# of a computer running another Linux distribution, evaluated per
# system, once for each system its parent evaluates its children for, and
# published as
# `systemConfigs.<name>`, the system `system-manager switch --flake`
# evaluates.
#
# A system-manager configuration runs on the package set selected for
# it (`defaultPkgs`, else the selection of the nearest configuration
# above, else the set named `default`), as every other
# integration does, and on the nixpkgs the composition declares, as a
# NixOS configuration does. system-manager's flake publishes
# `makeSystemConfig` from `nix/lib.nix` called with the nixpkgs it pins;
# caisson reproduces `makeSystemConfig` against the same source tree
# (`systemConfigOf`) with the composition's nixpkgs and the composed
# library, as the NixOS integration calls `nixos/lib/eval-config.nix`,
# so the library, the NixOS modules system-manager imports and the
# evaluation all come from there.
#
# `makeSystemConfig` makes `pkgs` itself, as a `_module.args` entry that
# imports its nixpkgs, and declares `nixpkgs.pkgs` read-only with that
# argument as its default. caisson hands the selected set in as the
# `pkgs` special argument instead. The module system takes a special
# argument before `_module.args`, so the selected set is the `pkgs` of
# every module and `nixpkgs.pkgs`. `userborn`, which `makeSystemConfig` takes from the
# userborn flake system-manager pins, is built from that same source on
# the selected set. The options `nixpkgs.overlays`, `nixpkgs.config`,
# `nixpkgs.hostPlatform`, and `nixpkgs.buildPlatform` would then change
# nothing, so a configuration whose modules define them is refused
# (`nixpkgsOptionsRefusalModule`). Package configs and package overlays
# are declared on `mkLib`.
{
  mkLibOverlay,
  ...
}:
{

  imports = [
    # The library of nixpkgs, which this overlay calls through the
    # composed library, imported by key so it is composed wherever
    # this is.
    ((mkLibOverlay ../nixpkgs-lib) // { key = "nixpkgs-lib"; })
    # What an integration is written from, imported by key so it is
    # composed wherever this integration is.
    ((mkLibOverlay ../integrations) // { key = "integrations"; })
  ];

  overlay =
    final: prev:
    let
      context = "caisson.system-manager";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "system-manager";
        context = "caisson.system-manager";
        # The system-manager flake holds its library, its modules, the
        # module whose ignored options the bridges below use, the
        # userborn module whose `previousConfigPath` bridge (4) uses,
        # and the packages of its command, and pins the userborn flake
        # its modules run.
        holds = [
          "nix/lib.nix"
          "nix/modules/default.nix"
          "nix/modules/upstream/nixpkgs/default.nix"
          "nix/modules/upstream/nixpkgs/userborn.nix"
          "nix/packages/wrapper.nix"
          "package.nix"
        ];
        publishes = [
          [
            "inputs"
            "userborn"
          ]
        ];
      };

      # The source of the NixOS module collection the evaluation imports
      # modules from: the composition's `nixos` key, as for a NixOS
      # configuration.
      resolveNixpkgsSrc = final.caisson.integrations.resolveEcosystemSrc nixosEcosystem;
      nixosAccountOf = final.caisson.integrations.ecosystemAccountOf nixosEcosystem;
      nixosEcosystem = {
        name = "nixos";
        context = "caisson.system-manager";
        # `ecosystemSrc` selects the system-manager source, so the
        # nixos source comes from the composition alone.
        argument = null;
        # NixOS' utilities, the modules system-manager imports from
        # NixOS, and the modules whose text the bridges below read.
        holds = [
          "nixos/lib/utils.nix"
          "nixos/modules/module-list.nix"
          "nixos/modules/config/nix.nix"
          "nixos/modules/services/system/userborn.nix"
        ];
      };

      # system-manager imports selected NixOS modules from the nixpkgs
      # the evaluation runs on. In nixos-unstable,
      # nixos/modules/config/nix.nix declares and defines options in two
      # ways, (1) and (2) below, and
      # nixos/modules/services/system/userborn.nix uses options in a
      # third, (3) below, and defines one in a fourth, (4) below, that
      # system-manager's module set does not absorb. They are bridged
      # here, where every system-manager evaluation composes. When the
      # reason for a bridge disappears:
      #
      # - (1) is left out, without an error, once the ignored-options
      #   file of system-manager mentions `displayManager`. If
      #   system-manager declares the option in another file, the
      #   evaluation fails with a duplicate declaration of the option.
      #   If NixOS' nix.nix stops defining it, the sink stays and
      #   declares an option nothing defines, without an error.
      # - (2) is left out, without an error, once NixOS' nix.nix no
      #   longer declares `nix.enable`. If the system-manager source no
      #   longer holds the module (2) disables, the evaluation fails
      #   with a message that names the file and says the bridge can
      #   be removed (`checkedSrcFor`), since a `disabledModules` entry
      #   for a file nothing imports is ignored.
      # - (3) is left out, without an error, once system-manager's
      #   ignored-options file mentions `loginDefs` or imports NixOS'
      #   programs/shadow.nix, which declares the options, or once
      #   NixOS' userborn.nix no longer uses `security.loginDefs`. If
      #   system-manager declares the options in another file, the
      #   evaluation fails with a duplicate declaration of the option.
      # - (4) is left out, without an error, once NixOS' userborn.nix
      #   and system-manager's userborn.nix give `previousConfigPath`
      #   the same double-quoted string, compared as text, or once
      #   either file gives it no double-quoted string. A conflict that
      #   remains then fails the evaluation with both definitions of
      #   `USERBORN_PREVIOUS_CONFIG`.

      # The module (2) disables, in the system-manager source.
      nixStubFile = "nix/modules/upstream/nixpkgs/nix.nix";

      # Whether NixOS' nix.nix in `nixpkgsSrc` declares the daemon
      # options `nix.enable` and `nix.package`, which clash with the
      # declarations of system-manager's `nixStubFile`.
      nixosNixOwnsDaemonOptionsIn =
        nixpkgsSrc:
        builtins.length (
          builtins.split "options = \\{[[:space:]]+nix = \\{[[:space:]]+enable = (lib\\.)?mkOption" (
            builtins.readFile "${nixpkgsSrc}/nixos/modules/config/nix.nix"
          )
        ) > 1;

      # The system-manager source `src`, refused where bridge (2)
      # applies and the source no longer holds the module it disables.
      checkedSrcFor =
        {
          src,
          nixpkgsSrc,
          what,
        }:
        if nixosNixOwnsDaemonOptionsIn nixpkgsSrc && !builtins.pathExists "${src}/${nixStubFile}" then
          throw "caisson.system-manager: the `system-manager` ecosystem source of ${what} does not hold `${nixStubFile}`, the module that caisson's bridge for the `nix.enable` and `nix.package` declarations of NixOS' nixos/modules/config/nix.nix disables (`compatModulesFor` in lib-overlays/system-manager). The clash it bridges is gone, so the bridge can be removed."
        else
          src;

      compatModulesFor =
        { src, nixpkgsSrc }:
        let
          # (1) That module defines `services.displayManager.hiddenUsers`
          # (hiding nixbld users from display managers), an option nothing
          # in a system-manager eval declares, which is fatal structurally,
          # before any mkIf can discharge it. Declare the sink, following
          # system-manager's ignored-options pattern: no display
          # manager exists in a system-manager config. The sink is left
          # out when the ignored-options file of system-manager (the
          # likely fix site) mentions the option.
          smIgnoredOptionsText = builtins.readFile "${src}/nix/modules/upstream/nixpkgs/default.nix";
          smDeclaresDisplayManager = final.hasInfix "displayManager" smIgnoredOptionsText;
          displayManagerSinkModule = final.caisson.integrations.caissonModule {
            key = "caisson.systemManager.nixpkgsCompatSink";
            file = "caisson-system-manager:nixpkgs-compat-sink";
            module =
              { lib, ... }:
              {
                options.services.displayManager.hiddenUsers = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  description = "Compatibility sink; system-manager configs have no display manager.";
                };
              };
          };

          # (2) That module also declares `nix.enable`/`nix.package`
          # itself, colliding with system-manager's stub declarations of
          # the same options (`nixStubFile`). When the NixOS
          # module owns the options, disable the stub and re-provide the
          # config facts it held: nix.conf must replace a foreign
          # distro's existing file, flakes stay on by default, and
          # `nix.enable` keeps the stub's off-by-default. The NixOS
          # declaration defaults it on, which would create nixbld users
          # for system-manager configurations that did not enable nix management.
          nixStubReplacementModule = final.caisson.integrations.caissonModule {
            key = "caisson.systemManager.nixpkgsCompatNixStub";
            file = "caisson-system-manager:nixpkgs-compat-nix-stub";
            module = {
              disabledModules = [ "${src}/${nixStubFile}" ];
              imports = [
                (
                  { config, lib, ... }:
                  {
                    config = lib.mkMerge [
                      { nix.enable = lib.mkDefault false; }
                      (lib.mkIf config.nix.enable {
                        environment.etc."nix/nix.conf".replaceExisting = true;
                        nix.settings.experimental-features = lib.mkDefault [
                          "nix-command"
                          "flakes"
                        ];
                      })
                    ];
                  }
                )
              ];
            };
          };

          # (3) NixOS' userborn.nix, which system-manager imports, takes
          # the ID ranges of normal users and groups from
          # `security.loginDefs.settings` and passes them to userborn.
          # NixOS declares those options in programs/shadow.nix, which
          # system-manager does not import, and using an undeclared
          # option fails the userborn service's evaluation. Declare the
          # four settings it uses, with NixOS' defaults. No module of a
          # system-manager evaluation writes /etc/login.defs, which
          # stays the distribution's file. The bridge is left out when
          # system-manager's ignored-options file mentions `loginDefs`
          # or imports programs/shadow.nix.
          nixosUserbornReadsLoginDefs = final.hasInfix "security.loginDefs" (
            builtins.readFile "${nixpkgsSrc}/nixos/modules/services/system/userborn.nix"
          );
          smDeclaresLoginDefs =
            final.hasInfix "loginDefs" smIgnoredOptionsText
            || final.hasInfix "/programs/shadow.nix" smIgnoredOptionsText;
          loginDefsSinkModule = final.caisson.integrations.caissonModule {
            key = "caisson.systemManager.nixpkgsCompatLoginDefs";
            file = "caisson-system-manager:nixpkgs-compat-login-defs";
            module =
              { lib, ... }:
              let
                idOption =
                  description: default:
                  lib.mkOption {
                    type = lib.types.ints.u32;
                    inherit default description;
                  };
              in
              {
                options.security.loginDefs.settings = lib.mkOption {
                  type = lib.types.submodule {
                    options = {
                      UID_MIN = idOption "The lowest user ID of a normal user, which NixOS' userborn module passes to userborn." 1000;
                      UID_MAX = idOption "The highest user ID of a normal user, which NixOS' userborn module passes to userborn." 29999;
                      GID_MIN = idOption "The lowest group ID of a normal group, which NixOS' userborn module passes to userborn." 1000;
                      GID_MAX = idOption "The highest group ID of a normal group, which NixOS' userborn module passes to userborn." 29999;
                    };
                  };
                  default = { };
                  description = "Compatibility sink for the ID ranges of normal users and groups that NixOS' userborn module uses. No module of a system-manager configuration writes /etc/login.defs.";
                };
              };
          };

          # (4) NixOS' userborn.nix and system-manager's userborn.nix
          # both set `USERBORN_PREVIOUS_CONFIG` in the userborn
          # service's environment, each to its `previousConfigPath`.
          # Where the two paths differ, the definitions conflict and the
          # evaluation fails. system-manager's path wins, so a computer
          # keeps the file from its earlier runs. After a run, each
          # module links the userborn.json it writes to the path it
          # names, and both links are made. The service runs on the
          # userborn.json that NixOS' module writes. The file
          # `USERBORN_PREVIOUS_CONFIG` names links to the userborn.json
          # that system-manager's module writes, which leaves out the ID
          # ranges, the expiry dates, and the subordinate ID ranges that
          # NixOS' module passes. userborn reads user names, group
          # names, and group members from that file, and both files hold
          # the same ones. The bridge is left out when the two files give
          # `previousConfigPath` the same double-quoted string, compared
          # as text, or when either file gives it no double-quoted
          # string.
          previousConfigPathIn =
            file:
            let
              found = builtins.filter builtins.isList (
                builtins.split "previousConfigPath = \"([^\"]*)\";" (builtins.readFile file)
              );
            in
            if found == [ ] then null else builtins.head (builtins.head found);
          nixosPreviousConfigPath = previousConfigPathIn "${nixpkgsSrc}/nixos/modules/services/system/userborn.nix";
          smPreviousConfigPath = previousConfigPathIn "${src}/nix/modules/upstream/nixpkgs/userborn.nix";
          previousConfigPathsDiffer =
            nixosPreviousConfigPath != null
            && smPreviousConfigPath != null
            && nixosPreviousConfigPath != smPreviousConfigPath;
          previousConfigModule = final.caisson.integrations.caissonModule {
            key = "caisson.systemManager.nixpkgsCompatUserbornPreviousConfig";
            file = "caisson-system-manager:nixpkgs-compat-userborn-previous-config";
            module =
              { config, lib, ... }:
              {
                config = lib.mkIf config.services.userborn.enable {
                  systemd.services.userborn.environment.USERBORN_PREVIOUS_CONFIG = lib.mkForce smPreviousConfigPath;
                };
              };
          };
        in
        final.optional (!smDeclaresDisplayManager) displayManagerSinkModule
        ++ final.optional (nixosNixOwnsDaemonOptionsIn nixpkgsSrc) nixStubReplacementModule
        ++ final.optional (nixosUserbornReadsLoginDefs && !smDeclaresLoginDefs) loginDefsSinkModule
        ++ final.optional previousConfigPathsDiffer previousConfigModule;

      # What `makeSystemConfig` of system-manager's `nix/lib.nix` does,
      # reproduced against the same source tree, with the evaluation it
      # makes beside the system it returns. It takes the arguments of
      # `makeSystemConfig` and returns `value`, the system
      # `makeSystemConfig` returns, and the `config`, `options` and
      # `graph` caisson uses (`deferOptionCheck`).
      #
      # `makeSystemConfig` returns the system alone, and checks the
      # assertions of the configuration before it returns it, so
      # nothing of the evaluation can be forced when an assertion fails.
      # caisson forces the evaluation of each configuration it evaluates
      # to find the outputs of a flake, so through `makeSystemConfig`
      # one failed assertion in one configuration fails every output.
      # Here the system fails when it is forced, and the evaluation can
      # be forced either way.
      #
      # The system is built in a module from the `config` of that
      # module. `makeSystemConfig` builds it from the `config` of its
      # evaluation and sets it in a module, which would tie the
      # evaluation `deferOptionCheck` makes to the one it is made from.
      systemConfigOf =
        {
          src,
          nixpkgsSrc,
          lib,
          manifest,
          systemManagerLib,
          what,
        }:
        {
          modules,
          overlays ? [ ],
          extraSpecialArgs ? { },
          specialArgs ? { },
          allowUnsupportedNixpkgs ? false,
        }:
        let
          nixos = "${nixpkgsSrc}/nixos";
          libText = builtins.readFile "${src}/nix/lib.nix";

          # The nixpkgs releases this system-manager is developed
          # against, as `nix/lib.nix` lists them.
          supportedReleases =
            let
              found = builtins.filter builtins.isList (builtins.split "supportedReleases = \\[([^]]*)]" libText);
            in
            if found == [ ] then
              throw "caisson.system-manager: cannot read `supportedReleases` from ${src}/nix/lib.nix, which `lib.caisson.system-manager` reproduces `makeSystemConfig` from."
            else
              builtins.concatMap (part: if builtins.isList part then part else [ ]) (
                builtins.split "\"([^\"]*)\"" (builtins.head (builtins.head found))
              );

          checkNixpkgsRelease =
            value:
            if allowUnsupportedNixpkgs || lib.elem lib.trivial.release supportedReleases then
              value
            else
              throw ''
                caisson.system-manager: ${what} runs on nixpkgs ${lib.trivial.release}, and this system-manager supports nixpkgs ${lib.concatStringsSep " or " supportedReleases}. Declare it with `mkConfigurationWithEcosystemArgs` and pass `ecosystemArgs.allowUnsupportedNixpkgs = true;` to evaluate it anyway.
              '';

          # Module that sets additional module arguments
          extraArgsModule =
            {
              lib,
              config,
              pkgs,
              ...
            }:
            {
              _file = "${
                systemManagerLib.printAttrPos (builtins.unsafeGetAttrPos "a" { a = null; })
              }: inline module";
              _module.args = {
                pkgs =
                  let
                    cfg = config.nixpkgs;
                    systemArgs =
                      if cfg.buildPlatform != cfg.hostPlatform then
                        {
                          localSystem = cfg.buildPlatform;
                          crossSystem = cfg.hostPlatform;
                        }
                      else
                        {
                          system = cfg.hostPlatform;
                        };
                  in
                  import nixpkgsSrc (
                    {
                      overlays = overlays ++ cfg.overlays;
                      inherit (config.nixpkgs) config;
                    }
                    // systemArgs
                  );
                utils =
                  let
                    nixosUtils = import "${nixos}/lib/utils.nix" {
                      inherit lib config pkgs;
                    };
                  in
                  nixosUtils
                  // {
                    # Override toShellPath to use system-manager's path instead of NixOS's
                    toShellPath =
                      shell:
                      if lib.types.shellPackage.check shell then
                        "/run/system-manager/sw${shell.shellPath}"
                      else if lib.types.package.check shell then
                        throw "${shell} is not a shell package"
                      else
                        shell;
                  };
                # Pass the wrapped system-manager binary down
                system-manager = pkgs.callPackage "${src}/nix/packages/wrapper.nix" {
                  system-manager-unwrapped = pkgs.callPackage "${src}/package.nix" { };
                };
                userborn = src.inputs.userborn.packages.${config.nixpkgs.hostPlatform}.default;
              };
            };

          # The system, from the `config` of the evaluation.
          toplevelModule =
            {
              config,
              options,
              lib,
              ...
            }:
            let
              inherit (config.nixpkgs) pkgs;

              # Build system-manager package for use in toplevel
              system-manager = pkgs.callPackage "${src}/nix/packages/wrapper.nix" {
                system-manager-unwrapped = pkgs.callPackage "${src}/package.nix" { };
              };

              servicesPath = pkgs.writeTextFile {
                name = "services";
                destination = "/services.json";
                text = lib.generators.toJSON { } config.build.services;
              };

              etcPath = pkgs.writeTextFile {
                name = "etcFiles";
                destination = "/etcFiles.json";
                text = lib.generators.toJSON { } { inherit (config.build.etc) entries staticEnv; };
              };

              linkFarmNestedEntryFromDrv = dirs: drv: {
                name = lib.concatStringsSep "/" (dirs ++ [ "${drv.name}" ]);
                path = drv;
              };
              linkFarmEntryFromDrv = linkFarmNestedEntryFromDrv [ ];
              linkFarmBinEntryFromDrv = linkFarmNestedEntryFromDrv [ "bin" ];

              scripts = lib.mapAttrsToList (_: script: linkFarmBinEntryFromDrv script) config.build.scripts;

              # Include the engine binary directly in the profile's bin directory.
              # The system-manager CLI wrapper invokes this engine with optional sudo.
              engineEntry = {
                name = "bin/system-manager-engine";
                path = "${system-manager}/bin/system-manager-engine";
              };

              checks = lib.imap0 (i: check: {
                name = "checks/${toString i}-${check.name}";
                path = check;
              }) config.system.checks;

              entries = [
                (linkFarmEntryFromDrv servicesPath)
                (linkFarmEntryFromDrv etcPath)
                engineEntry
              ]
              ++ scripts
              ++ checks;
            in
            {
              _file = "${
                systemManagerLib.printAttrPos (builtins.unsafeGetAttrPos "a" { a = null; })
              }: inline module";
              build.toplevel = (pkgs.linkFarm "system-manager" entries).overrideAttrs (prevAttrs: {
                passthru = (prevAttrs.passthru or { }) // {
                  inherit config options;
                };
              });
            };

          # The evaluation states the class of the integration, which
          # `makeSystemConfig` does not, so the modules receive
          # `systemManager` as `_class` and a module of another class is
          # refused.
          evaluation = lib.evalModules {
            class = "systemManager";
            specialArgs = {
              nixosModulesPath = "${nixos}/modules";
            }
            // specialArgs
            // extraSpecialArgs;
            modules = [
              extraArgsModule
              "${src}/nix/modules"
              toplevelModule
              {
                _file = "${
                  systemManagerLib.printAttrPos (builtins.unsafeGetAttrPos "a" { a = null; })
                }: inline module";
                config = {
                  assertions = [
                    {
                      assertion = !((extraSpecialArgs != { }) && (specialArgs != { }));
                      message = "extraSpecialArgs cannot be used together with specialArgs, please use specialArgs only instead";
                    }
                  ];
                  warnings =
                    lib.optional (extraSpecialArgs != { })
                      "extraSpecialArgs is deprecated and will be removed in the next release, please use specialArgs instead";
                };
              }
            ]
            ++ modules;
          };

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred.value) config;

          returnIfNoAssertions =
            drv:
            let
              failedAssertions = map (x: x.message) (lib.filter (x: !x.assertion) config.assertions);
            in
            if failedAssertions != [ ] then
              throw "\nFailed assertions:\n${lib.concatStringsSep "\n" (map (x: "- ${x}") failedAssertions)}"
            else
              lib.showWarnings config.warnings drv;
        in
        {
          value = checkNixpkgsRelease (returnIfNoAssertions config.build.toplevel);
          inherit (deferred)
            config
            options
            graph
            confirm
            ;
        };

      # The evaluator's call, on the lib and manifest the configuration is evaluated with:
      # `makeSystemConfig`, as `systemConfigOf` reproduces it, over the framework modules, the selection,
      # the configuration's module and the bridge, for the
      # configuration's system. `ecosystemArgs`, which only the pattern
      # of the `WithEcosystemArgs` variant admits, is merged over the call last;
      # `modules` and `allowUnsupportedNixpkgs` can be set or
      # replaced there, and `specialArgs` joins the special arguments caisson
      # supplies. `overlays` is refused: the selected set is the
      # package set, so an overlay passed there would change nothing.
      # `extraSpecialArgs` is refused in favor of `specialArgs`.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = checkedSrcFor {
            src = resolveEcosystemSrc {
              explicit = args.ecosystemSrc or null;
              inherit manifest;
            };
            inherit nixpkgsSrc what;
          };

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the system-manager configuration `${name}` for ${system}"
            else
              "this system-manager configuration for ${system}";

          # The package sets available to the configuration, each for the
          # system it is evaluated for, and the set it runs on: the
          # package set selection that applies to its manifest, applied to those.
          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          nixpkgsSrc = resolveNixpkgsSrc {
            explicit = null;
            inherit manifest;
          };

          # system-manager's `nix/lib.nix`, called as system-manager's
          # flake calls it, with the composition's nixpkgs and the
          # composed library in place of the nixpkgs and library
          # system-manager pins. `systemConfigOf` takes `printAttrPos`
          # from it.
          systemManagerLib = import "${src}/nix/lib.nix" {
            nixpkgs = nixpkgsSrc;
            inherit lib;
            inherit (src.inputs) userborn;
          };

          # The userborn system-manager pins, built on the selected set.
          userborn = (import "${src.inputs.userborn}/nix/packages" { inherit pkgs; }).userborn;

          ecosystemArgs = if (args.ecosystemArgs or null) != null then args.ecosystemArgs else { };

          registry = lib.caisson.modules.systemManager or { };
          frameworkModules = selection.frameworkModules "systemManager" registry;
          moduleImports = selection.moduleImportsOf "systemManager" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/system-manager/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "system-manager";
            configModule = args.configModule or null;
          };

          # The platform of the selected set.
          systemModule = selection.caissonModule {
            key = "caisson.systemManager.pkgSet";
            file = "caisson-system-manager:system";
            module =
              { lib, ... }:
              {
                _file = "caisson-system-manager:system";
                nixpkgs.hostPlatform = lib.mkDefault pkgs.stdenv.hostPlatform.system;
              };
          };

          # The refusal of the `nixpkgs` options that configure a
          # package set, other than the platform `systemModule` defines.
          nixpkgsRefusalModule = selection.nixpkgsOptionsRefusalModule {
            inherit context what manifest;
            class = "systemManager";
            defined = [ "hostPlatform" ];
            sources = [
              src
              nixpkgsSrc
            ];
          };

          moduleList =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ])
            ++ [
              systemModule
              nixpkgsRefusalModule
            ]
            ++ compatModulesFor { inherit src nixpkgsSrc; };

          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies. The
          # module system takes a special argument before an entry of
          # `_module.args`, so `pkgs` and `userborn` here are the values
          # every module receives, and the default of the read-only
          # `nixpkgs.pkgs`.
          special = selection.ecosystemSpecialArgsOf { inherit context; } {
            inherit
              lib
              pkgs
              userborn
              ;
          } args;

          # `overlays` in `ecosystemArgs` would have no effect, since the
          # configuration runs on the package set caisson selects. The
          # configuration is evaluated without them, and a
          # `refusalModule` fails its outputs with the refusal.
          overlaysRefusal =
            if (ecosystemArgs.overlays or [ ]) != [ ] then
              [
                (selection.refusalModule "${context}: ${what} passes `overlays` in `ecosystemArgs`, which have no effect: it runs on the package set caisson selects. Declare package overlays on `mkLib`.")
              ]
            else
              [ ];

          # system-manager deprecates `extraSpecialArgs` and refuses it
          # together with `specialArgs`, which caisson always passes. The
          # configuration is evaluated without `extraSpecialArgs`, and a
          # `refusalModule` fails its outputs with the refusal.
          extraSpecialArgsRefusal =
            if ecosystemArgs ? extraSpecialArgs then
              [
                (selection.refusalModule "${context}: ${what} passes `extraSpecialArgs` in `ecosystemArgs`, which system-manager deprecates. Pass special arguments in `ecosystemArgs.specialArgs`.")
              ]
            else
              [ ];

          evaluated =
            systemConfigOf
              {
                inherit
                  src
                  nixpkgsSrc
                  lib
                  manifest
                  systemManagerLib
                  what
                  ;
              }
              (
                {
                  modules = moduleList ++ special.modules ++ overlaysRefusal ++ extraSpecialArgsRefusal;
                  specialArgs = special.value;
                }
                // builtins.removeAttrs (selection.ecosystemArgsBeside { } args) [
                  "overlays"
                  "extraSpecialArgs"
                ]
              );
          inherit (evaluated) value;
        in
        {
          inherit (evaluated)
            value
            config
            options
            graph
            confirm
            ;
          # Where system-manager came from, as `src` was resolved, and
          # where the NixOS module collection came from, as `nixpkgsSrc`
          # was resolved.
          ecosystems = {
            system-manager = ecosystemAccountOf {
              explicit = args.ecosystemSrc or null;
              inherit manifest;
            };
            nixos = nixosAccountOf {
              explicit = null;
              inherit manifest;
            };
          };
          # What `systemConfigOf` received: system-manager's module
          # list, then the modules of the composition, or the modules
          # that `ecosystemArgs` gives in their place.
          modules = [
            (final.caisson.integrations.ecosystemUnit {
              key = "system-manager";
              project = "system-manager";
              file = "nix/modules";
            })
          ]
          ++ selection.evaluatedModulesOf { } args moduleList;
          # What `system-manager switch` activates: the system itself.
          outputs.toplevel = value;
        };

      # A system-manager configuration is published as
      # `systemConfigs.<name>`, which `system-manager switch --flake`
      # evaluates, with `default` as the name it uses when none is given.
      exportsTo = {
        value = manifest: manifest.value;
        upstream.attrset = "systemConfigs";
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "systemManager";
            inherit args;
          };
          type = "system-manager";
          # A system-manager configuration is evaluated per system: it
          # has an evaluation result for each system its parent evaluates
          # its children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # A system-manager configuration is activated on a computer;
          # the configurations with an activation nested in the
          # system-manager configuration check its marker.
          activation = final.caisson.integrations.systemConfigurationActivation;
          # Each evaluation result of a system-manager configuration
          # checks that the system `system-manager switch` activates
          # builds.
          checks =
            { outputs, ... }:
            {
              toplevel = {
                derivation = outputs.toplevel;
                category = "build";
                description = "the system that `system-manager switch` activates for the system-manager configuration builds";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "system-manager";
        class = "systemManager";
        # A system-manager configuration that is the top configuration, as a tool uses
        # it: the system, or the systems by system where several are in
        # force.
        top = final.caisson.integrations.topValue;
        /**
          Builds a system-manager configuration, a configuration of the
          `systemManager` class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.system-manager.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration.

          The configuration runs on the package set that `defaultPkgs`
          selects, as its `pkgs`, and caisson defaults
          `nixpkgs.hostPlatform` to the system of that set. A
          configuration whose modules define `nixpkgs.pkgs`,
          `nixpkgs.config`, `nixpkgs.overlays`, `nixpkgs.hostPlatform`,
          or `nixpkgs.buildPlatform` is refused, under `mkForce` too, with a
          message that names each option and the file that defines it
          ([`nixpkgsOptionsRefusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.nixpkgsOptionsRefusalModule)).
          The package config configures the package set.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/system-manager`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The system-manager flake, as a function of the dependencies
            passed to `mkLib`, such as
            `dependencies: dependencies.system-manager`. When null, it
            is resolved from the composition.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.systemManager`, as
            a function of the library that the configuration is
            evaluated with. It replaces the default selection, which is
            every entry named `default` followed by what the
            configurations above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.systemManager.<name> ]`. A
            module missing from the default selection is not an error.
            It removes nothing from `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The configuration's tags, in place of its default tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes nothing
            from `tags`.

          # Type

          ```
          mkConfiguration ::
            {
              configModule? :: Null | Module;
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
            }
            -> Configuration
          ```
        */
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.system-manager.<name>`). A
            # configuration with nothing registered under its name is
            # refused. A top configuration whose `mkLib` call passes no `name`
            # is not refused when nothing is registered for the
            # integration, and has no config module. Pass
            # `configModule = { };` for none.
            # Further modules of the class are selected with
            # `moduleImports`, from the registry.
            configModule ? null,
            # The system-manager flake: a function of the dependencies
            # passed to mkLib that returns it, `dependencies:
            # dependencies.system-manager`. When absent, resolved from
            # the composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the systemManager class of the
            # registry. It replaces the default of the class, which is
            # every entry named `default` followed by what the
            # configurations above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the systemManager class, matched by registry key: a
            # function of the configuration's lib,
            # `lib: [ lib.caisson.modules.systemManager.<name> ]`.
            # Naming a module the default does not hold is not an
            # error. It does not remove a module beside `moduleImports`.
            excludedDefaultModuleImports ? null,
            # The tags of the configuration, a list of strings, in place
            # of its default tags.
            tags ? null,
            # Tags added to the tags, whichever apply.
            extraTags ? null,
            # Tags removed from the default tags. It does not remove a tag beside
            # `tags`.
            excludedDefaultTags ? null,
          }@args:
          configuration args;
        /**
          [`mkConfiguration`](lib.md#lib.caisson.system-manager.mkConfiguration)
          with `ecosystemArgs`, which is merged last over the arguments
          that caisson's reproduction of `makeSystemConfig` takes. It
          can set `modules` and `allowUnsupportedNixpkgs`, and it is
          refused when it sets `overlays`. Its `specialArgs` join the
          special arguments that caisson supplies, `lib`, `pkgs`, and
          `userborn`, and may not reuse those names. It is refused when
          it sets `extraSpecialArgs`; pass special arguments in
          `specialArgs`.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : As for `mkConfiguration`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : As for `mkConfiguration`.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `tags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `extraTags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `ecosystemArgs` (Null | AttrSet; default `null`)

          : The arguments of the `makeSystemConfig` reproduction,
            merged over the call that caisson composes.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              ecosystemArgs? :: Null | AttrSet;
            }
            -> Configuration
          ```
        */
        mkConfigurationWithEcosystemArgs =
          {
            configModule ? null,
            ecosystemSrc ? null,
            defaultPkgs ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            excludedDefaultModuleImports ? null,
            tags ? null,
            extraTags ? null,
            excludedDefaultTags ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        system-manager =
          let
            prevNs = (prev.caisson or { }).system-manager or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
