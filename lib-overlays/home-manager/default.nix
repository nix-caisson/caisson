# SPDX-License-Identifier: MIT
#
# The home-manager integration: it owns the `homeManager` class,
# contributes the declared home-manager's library to the composition
# as `lib.hm`, and evaluates the class over the composed library with
# home-manager's module list. A home-manager configuration is
# evaluated per system, once for each system its parent evaluates its
# children for, on the package set selected there, and a top configuration publishes it
# under `homeConfigurations`.
#
# A NixOS configuration can declare a home-manager configuration. The modules for such a home-manager
# configuration are registered modules of caisson. The NixOS module
# `default` imports the `generic` modules `home-manager-activation` and
# `activation-marker`, and gives the home-manager configuration the
# home-manager module `nixos-parent`. The home-manager module `default`
# imports `activation-drift` and `activation-marker`.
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
      selection = final.caisson.integrations;

      # The ecosystem of the integration whose refusals open with
      # `context`: `caisson.home-manager` or `caisson.home-manager-minimal`.
      ecosystemOf = context: {
        name = "home-manager";
        inherit context;
        # home-manager's library and its module list.
        holds = [
          "modules/lib/default.nix"
          "modules/modules.nix"
        ];
      };
      # The home-manager source of a configuration, from the
      # dependencies and declarations its manifest records, for the
      # integration whose refusals open with `context`.
      resolveSrcIn =
        context: manifest: explicit:
        final.caisson.integrations.resolveEcosystemSrc (ecosystemOf context) {
          inherit explicit manifest;
        };
      resolveSrc = resolveSrcIn "caisson.home-manager";

      # How the messages name a home-manager configuration.
      whatOf =
        manifest:
        let
          name = manifest.name or null;
        in
        if name != null then
          "the home-manager configuration `${name}` for ${manifest.system}"
        else
          "this home-manager configuration for ${manifest.system}";

      resolveOutPath =
        value:
        if value == null then
          null
        else if builtins.isAttrs value && value ? outPath then
          value.outPath
        else
          toString value;

      # The home-manager this composition declares: the `home-manager`
      # that the `defaultEcosystemSrc` function of the mkLib call
      # returns, else the
      # pinned source of that name; null when it declares none. The layered
      # lookup of the integrations entry, taken without its miss
      # message: a composition may leave the home-manager source to the
      # `ecosystemSrc` of each home-manager configuration.
      declaredSrc =
        let
          manifest = final.caisson-core.libManifest or { };
        in
        if
          final.caisson-core.resolve {
            name = "home-manager";
            defaults = manifest.defaultEcosystemSrc or { };
            dependencies = manifest.dependencies or { };
          } == null
        then
          null
        else
          resolveOutPath (resolveSrc manifest null);

      # home-manager's library over a library: `modules/lib/default.nix`
      # of the source tree at `src` applied to `lib`. Its functions call each
      # other through `lib.hm`, so the library they are applied to
      # carries the result as `hm`, and every nixpkgs name they use
      # is a name that library has.
      mkHmLib = src: lib: import "${src}/modules/lib" { inherit lib; };

      # The declared home-manager's library over the composed library,
      # the `hm` entry this integration contributes; forced only when
      # used. Forcing it in a composition that declares no
      # home-manager names the places a home-manager source comes from.
      hmLibDeclared =
        if declaredSrc != null then
          mkHmLib declaredSrc final
        else
          throw ''
            caisson.home-manager: `lib.hm` is forced, and this composition declares no
            home-manager. Return a `home-manager` from the `defaultEcosystemSrc` function of the mkLib
            call, or pin a source named `home-manager` in the `dependencies`
            passed to mkLib; a configuration
            that names its home-manager through `ecosystemSrc` runs on the
            composed library carrying `hm` from that source.
          '';

      # The library a home-manager configuration runs on: the composed library with
      # the module system tied over it. The module system hands `lib`
      # to every module it evaluates, those of the main evaluation
      # through `specialArgs` and the rest, submodules and the
      # evaluations the home-manager source runs beside the main evaluation
      # (the manual's option documentation), from the library the module
      # system's files closed over. The module system of the composed
      # library is what nixpkgs built, closed over the nixpkgs
      # fixpoint, which has none of what the composition contributed.
      # Applying `extend` to that fixpoint re-ties the nixpkgs library
      # over a new fixpoint, and the library the modules run on takes its
      # `modules`, `types` and `evalModules` from that re-tied copy, so
      # every module the evaluation creates, however deep, receives
      # this library, with `lib.hm` and everything the composition
      # contributed. The result is extensible, and an `extend` over it
      # (which the `docs/default.nix` of home-manager applies) keeps all
      # of it.
      #
      # `base` is the library the configuration is evaluated with, the
      # composed library carrying the manifest of the configuration.
      #
      # `hmSrc` names the source `hm` comes from when the composition
      # declares none: `hm` and the home-manager maintainers merged
      # into the nixpkgs list are then built over this library, the
      # way the entries below build them over the composed library, so
      # the `lib.hm` calls inside `hm` resolve to this `hm`. With null
      # the composed library carries `hm` already, as the entry.
      mkEvaluationLib =
        base: hmSrc:
        base.extend (
          self: super:
          base
          // {
            inherit (super) modules types evalModules;
          }
          // final.optionalAttrs (hmSrc != null) {
            hm = (prev.hm or { }) // mkHmLib hmSrc self;
            maintainers = (prev.maintainers or { }) // self.hm.maintainers;
          }
        );

      # A home-manager evaluation runs on one library, so its modules
      # and its `lib.hm` come from the same home-manager source. With a declared
      # home-manager, the composed library carries `hm` from that source
      # as an entry, and a configuration whose `ecosystemSrc` names a
      # different source is refused, the message naming the declaration
      # that composes an `hm` for it. With none declared, the source the
      # configuration names supplies both. `context` and `what` open the
      # refusal.
      libFor =
        { context, what }:
        base: manifest: explicit:
        let
          named = resolveOutPath (resolveSrcIn context manifest explicit);
          refusal = secondSourceRefusalOf { inherit context what; } manifest explicit;
        in
        if declaredSrc == null then
          mkEvaluationLib base named
        else if refusal == null then
          mkEvaluationLib base null
        else
          throw refusal;

      # The message that refuses a configuration whose `ecosystemSrc`
      # names a home-manager source other than the declared one, or null
      # where it names the declared one, names none, or the composition
      # declares none. The account of the source of a configuration
      # carries it as its `refusal`, so the refusal fails the
      # configuration that names the source and nothing beside it, as a
      # source of the wrong kind does (`ecosystemSrcRefusalOf`). The
      # message opens with `context`, the integration, and `what`, the
      # configuration.
      secondSourceRefusalOf =
        { context, what }:
        manifest: explicit:
        let
          named = resolveOutPath (resolveSrcIn context manifest explicit);
        in
        if declaredSrc == null || explicit == null || named == declaredSrc then
          null
        else
          ''
            ${context}: ${what} names
              ${named}
            as its home-manager, and the composed library holds `lib.hm`
            from the home-manager this composition declares,
              ${declaredSrc}.
            A home-manager evaluation runs on one library, so the two must be
            the same source. Return the other source as `home-manager` from
            the `defaultEcosystemSrc` function of a mkLib call and evaluate
            under the library that composes, or drop the `ecosystemSrc`
            argument.
          '';

      # The composition of the class, shared by every evaluator over
      # it: the definition of the module list, the package set and the
      # special arguments, so the evaluators cannot express different
      # profiles from the same arguments. `minimal` selects
      # home-manager's module list, and belongs to the entry point
      # rather than to the caller: the full list is
      # `lib.caisson.home-manager`, the necessary modules alone are
      # `lib.caisson.home-manager-minimal`.
      #
      # It is a function of what the configuration is evaluated with:
      # `lib`, the library, and `manifest`, the manifest of the
      # configuration. A home-manager configuration has an evaluation
      # result for each system its parent evaluates its children for,
      # so the manifest is that of the evaluation for one system: the
      # name, the system and the package sets come from it.
      mkCommonArgs =
        {
          context,
          minimal,
          integration,
        }:
        { lib, manifest }:
        args:
        let
          integrations = lib.caisson.integrations;

          # The name of the configuration being evaluated.
          name = manifest.name or null;

          # The system the configuration is evaluated for.
          inherit (manifest) system;

          what = whatOf manifest;

          # The package sets available to the home-manager
          # configuration, each for the system it is evaluated for, by
          # package config name.
          pkgSets = integrations.pkgSetsForSystem { inherit context what; } manifest system;

          # The set the home-manager configuration runs on: the package
          # set selection that applies to its manifest, applied to those.
          pkgs = integrations.pkgSetOf { inherit context what; } manifest pkgSets;

          classRegistry = lib.caisson.modules.homeManager or { };
          # The framework module of the class, forced.
          frameworkModules = integrations.frameworkModules "homeManager" classRegistry;
          moduleImports = integrations.moduleImportsOf "homeManager" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered for the integration under the name
          # of the home-manager configuration
          # (`configs/home-manager/<name>`,
          # `configs/home-manager-minimal/<name>`).
          configModule = integrations.configModuleOf {
            inherit lib name integration;
            configModule = args.configModule or null;
          };

          # The user of a home-manager configuration is the name it is
          # declared under, unless a module of the home-manager
          # configuration names another. A top configuration is
          # declared under no name: the name it holds is the name of
          # the composition.
          declaredUnderAName = name != null && (manifest.parent.parent.type or "lib") != "lib";
          usernameModule = integrations.caissonModule {
            key = "caisson.homeManager.username";
            file = "caisson-home-manager:username";
            module = {
              _file = "caisson-home-manager:username";
              home.username = lib.mkDefault name;
            };
          };

          # The home-manager command of the home-manager configuration:
          # the home-manager source it was evaluated with. A
          # configuration evaluated with home-manager's minimal module
          # list declares the command only where it imports
          # `programs/home-manager.nix`.
          pathModule = integrations.caissonModule {
            key = "caisson.homeManager.path";
            file = "caisson-home-manager:path";
            module =
              { options, ... }:
              {
                config = final.optionalAttrs (options.programs ? home-manager) {
                  programs.home-manager.path = final.mkDefault hmSource;
                };
              };
          };

          # The system configuration the home-manager configuration is
          # nested in, when there is one: the nearest NixOS,
          # nix-darwin or system-manager configuration above the
          # home-manager configuration, so a structural configuration
          # between the two changes nothing. The manifest holds the
          # result of the childless evaluation of that configuration,
          # which leaves out the configurations nested in it. The
          # home-manager configuration is one of those, so the result of
          # the full evaluation would depend on the home-manager
          # configuration.
          systemConfiguration = selection.nearestOf systemConfigurationTypes manifest;

          # home-manager hands a home-manager configuration the
          # evaluated options of that system configuration as the
          # module argument `osConfig`, and null when the home-manager
          # configuration is nested in no system configuration. An
          # `osConfig` passed to the constructor takes the place of
          # those options.
          osConfig =
            if (args.osConfig or null) != null then
              args.osConfig
            else if systemConfiguration != null then
              systemConfiguration.value.config
            else
              null;

          hmSource = resolveOutPath (resolveSrcIn context manifest (args.ecosystemSrc or null));

          # The module tree the evaluation imports: home-manager's
          # module list, its module files, and the `modulesPath` special
          # argument its news entries interpolate.
          modulesPath = "${hmSource}/modules";

          # The modules of the composition, which the configuration
          # module imports: the framework module of the class, the
          # modules selected from the registry, the configuration's
          # module, the module that names the home-manager command,
          # the refusal of the `nixpkgs` options that home-manager
          # declares without its nixpkgs module and, for a home-manager
          # configuration declared under a name, the module that names
          # the user.
          configurationModules =
            frameworkModules
            ++ moduleImports classRegistry
            ++ (if configModule == null then [ ] else [ configModule ])
            ++ [
              pathModule
              (integrations.nixpkgsOptionsRefusalModule {
                inherit context what manifest;
                class = "homeManager";
                sources = [ hmSource ];
              })
            ]
            ++ (if declaredUnderAName then [ usernameModule ] else [ ])
            ++ special.modules;

          # The special arguments home-manager hands its modules, which
          # it names extraSpecialArgs, joined by those the
          # `WithEcosystemArgs` variant gives in
          # `ecosystemArgs.extraSpecialArgs`, and the module that
          # refuses the configuration where they name one caisson
          # supplies.
          special =
            integrations.ecosystemSpecialArgsOf
              {
                inherit context;
                attr = "extraSpecialArgs";
              }
              (
                {
                  # `evaluate` gives the modules the `lib` and the
                  # `modulesPath` of its call, so a special argument
                  # may not name either.
                  inherit lib modulesPath osConfig;
                }
                # home-manager also hands a home-manager configuration nested
                # in a system configuration the class of that configuration,
                # as `osClass`. A home-manager configuration nested in no
                # system configuration gets no such argument from
                # home-manager, so none is added
                # here. home-manager's nix-darwin module also hands a
                # home-manager configuration the evaluated options of the
                # nix-darwin configuration as `darwinConfig`.
                #
                # home-manager's legacy argument `nixosConfig` is left at
                # null, the value home-manager gives it in a home-manager
                # configuration nested in no system configuration.
                # home-manager's fontconfig module uses
                # `nixosConfig.home-manager`, an option that only
                # home-manager's NixOS module declares, and caisson does not
                # use that module.
                # `osClass` is the class of the system configuration's
                # integration: `nixos`, `darwin`, or `systemManager`.
                # home-manager's modules compare `osClass` with `darwin`, the
                # class of a nix-darwin configuration.
                // (
                  if systemConfiguration != null then
                    {
                      osClass = final.caisson.${systemConfiguration.type}.class;
                    }
                  else
                    { }
                )
                // (
                  if systemConfiguration != null && systemConfiguration.type == "nix-darwin" then
                    { darwinConfig = osConfig; }
                  else
                    { }
                )
              )
              args;
        in
        {
          inherit minimal pkgs;
          check = if (args.check or null) == null then true else args.check;
          inherit configurationModules;
          configuration = {
            imports = configurationModules;
          };
          # The library the configuration is evaluated with, with the
          # module system tied over it, is what its modules run on, and it carries
          # `lib.hm`, so the modules get one library with the
          # home-manager namespace under the name home-manager uses.
          lib = libFor { inherit context what; } lib manifest (args.ecosystemSrc or null);
          # The special arguments home-manager hands its modules
          # (`special`).
          extraSpecialArgs = special.value;
          inherit modulesPath;
        };

      /**
        The class composition for evaluating a home-manager
        configuration, and the evaluator call built from it. An
        integration that evaluates the `homeManager` class with
        another module list, such as `lib.caisson.home-manager-minimal`,
        uses it.

        The result contains the composition and `ecosystemArgs`, the
        evaluator call: `configuration`, `pkgs`, `lib`, `modulesPath`,
        `minimal`, `check`, and `extraSpecialArgs`. The `ecosystemArgs`
        passed to `mkConfigurationWithEcosystemArgs` can set or replace
        each of them except `extraSpecialArgs`. Its `extraSpecialArgs`
        join the special arguments that caisson supplies.

        # Inputs

        The first argument is an attribute set with these attributes:

        `context` (String; default `"caisson.home-manager"`)

        : The integration, as `caisson.<namespace>`, that opens the
          refusals.

        `minimal` (Bool; default `false`)

        : Whether the evaluation imports only the modules that
          home-manager lists as necessary, in place of its whole module
          tree.

        `integration` (String; default `"home-manager"`)

        : The integration whose registered configurations the config
          module is found among by name.

        The second argument is an attribute set with these attributes:

        `lib` (Lib; _required_)

        : The library that the configuration is evaluated with.

        `manifest` (AttrSet; _required_)

        : The evaluation's manifest for one system.

        The third argument follows them:

        `args` (AttrSet)

        : The entry point's arguments.

        # Type

        ```
        compose ::
          {
            context? :: String;
            minimal? :: Bool;
            integration? :: String;
          }
          -> { lib :: Lib; manifest :: AttrSet; }
          -> AttrSet
          -> AttrSet
        ```
      */
      compose =
        {
          context ? "caisson.home-manager",
          minimal ? false,
          integration ? "home-manager",
        }:
        given: args:
        let
          common = mkCommonArgs { inherit context minimal integration; } given args;
        in
        common
        // {
          ecosystemArgs = {
            inherit (common)
              check
              configuration
              extraSpecialArgs
              lib
              minimal
              modulesPath
              pkgs
              ;
          };
        };

      /**
        Evaluates a home-manager configuration with the composed
        library, as home-manager's standalone entry point,
        `modules/default.nix`, evaluates it.

        The module list, the module files, the class name, and
        `modulesPath` all come from the directory that `modulesPath`
        names, so home-manager decides what is evaluated. Beside the
        library that the evaluation runs on, it differs from the
        upstream entry point in the package set: `useNixpkgsModule`
        defaults to false, so `pkgs` is the set that the home-manager
        configuration is given, as it is where home-manager's NixOS
        module sets `useGlobalPkgs`.

        The result contains the evaluation as the upstream entry point
        returns it, as `value`, beside the `config`, `options`, and
        `graph` that caisson uses. The value checks the assertions and
        the option definitions when it is forced. `config`, `options`,
        and `graph` check neither.

        # Inputs

        `manifest`

        : The evaluation's manifest for one system.

        The second argument is an attribute set with these attributes,
        the evaluator call that
        [`compose`](lib.md#lib.caisson.home-manager.compose) returns as
        `ecosystemArgs`:

        `configuration` (Module; _required_)

        : The module that imports the configuration's modules.

        `pkgs` (Pkgs; _required_)

        : The package set.

        `lib` (Lib; _required_)

        : The library that the modules run on.

        `modulesPath` (String; _required_)

        : The `modules` directory in the home-manager source.

        `minimal` (Bool; default `false`)

        : Whether the module list contains only the necessary modules.

        `check` (Bool; default `true`)

        : Whether option definitions are checked.

        `useNixpkgsModule` (Bool; default `false`)

        : Whether the module list contains home-manager's nixpkgs
          module.

        `extraSpecialArgs` (AttrSet; default `{ }`)

        : The special arguments that the modules receive. The `lib`
          and `modulesPath` of the call take the place of entries with
          those names.

        # Type

        ```
        evaluate ::
          AttrSet
          -> {
            configuration :: Module;
            pkgs :: Pkgs;
            lib :: Lib;
            modulesPath :: String;
            minimal? :: Bool;
            check? :: Bool;
            useNixpkgsModule? :: Bool;
            extraSpecialArgs? :: AttrSet;
          }
          -> AttrSet
        ```
      */
      evaluate =
        # The lib-construction step of `modules/default.nix`,
        # `import ./lib/stdlib-extended.nix lib`, rebuilds the nixpkgs
        # fixpoint through `extend` and drops every attribute the
        # composition contributed: the modules would run on a library
        # reassembled inside the evaluator. Everything else that entry
        # point does is reproduced here line for line against the same
        # source tree, with the composed library standing where it built
        # a library. With the nixpkgs module of home-manager, `pkgs`
        # would be nixpkgs imported again from the path of that set under
        # the `nixpkgs.config` and `nixpkgs.overlays` of the home-manager
        # configuration, and the config and the overlays of the package
        # config would be left out.
        manifest:
        {
          configuration,
          pkgs,
          lib,
          modulesPath,
          minimal ? false,
          check ? true,
          useNixpkgsModule ? false,
          extraSpecialArgs ? { },
        }:
        let
          collectFailed = cfg: map (x: x.message) (lib.filter (x: !x.assertion) cfg.assertions);

          showWarnings =
            res:
            let
              f = w: x: builtins.trace "\x1b[1;31mwarning: ${w}\x1b[0m" x;
            in
            lib.foldr f res res.config.warnings;

          # home-manager's module list, built over `pkgs`. The list
          # imports modules from `pkgs.path`.
          hmModulesOver =
            pkgs:
            import "${modulesPath}/modules.nix" {
              inherit
                check
                pkgs
                minimal
                lib
                useNixpkgsModule
                ;
            };
          hmModules = hmModulesOver pkgs;

          evaluationOf =
            modules:
            lib.evalModules {
              inherit modules;
              class = "homeManager";
              inherit specialArgs;
            };

          # The `lib` and `modulesPath` of the call come last, so the
          # modules receive them whatever `extraSpecialArgs` holds.
          specialArgs = extraSpecialArgs // {
            inherit modulesPath;
            # The `lib` argument every module receives.
            # `evalModules` builds that argument from the `lib` its
            # `lib/modules.nix` closed over, which is the
            # fixpoint the `nixpkgs-lib` entry imported rather than
            # what this composition built, and `// specialArgs` in
            # that file is where a caller says otherwise. Naming it
            # here is what puts the composed library, `lib.hm` among
            # its attributes, in front of the modules.
            inherit lib;
          };

          rawModule = evaluationOf ([ configuration ] ++ hmModules);

          # The evaluation caisson takes the nested configurations, the
          # exports and the checks from, whose module list needs no
          # package set (`deferOptionCheckBeside`).
          unchecked = evaluationOf (
            [ configuration ]
            ++ final.caisson.integrations.modulesOverPkgSetPlaceholder {
              real = hmModules;
              placeholder = hmModulesOver final.caisson.integrations.pkgSetPlaceholder;
            }
            ++ [ final.caisson.integrations.uncheckedModule ]
          );

          moduleChecks =
            raw:
            showWarnings (
              let
                failed = collectFailed raw.config;
                failedStr = lib.concatStringsSep "\n" (map (x: "- ${x}") failed);
              in
              if failed == [ ] then
                raw
              else
                throw ''

                  Failed assertions:
                  ${failedStr}''
            );

          withExtraAttrs =
            rawModule':
            let
              module = moduleChecks rawModule';
            in
            module
            // {
              inherit (module.config.home) activationPackage;

              # home-manager keeps this name beside activationPackage
              # for the configurations that use it.
              activation-script = module.config.home.activationPackage;

              newsDisplay = rawModule'.config.news.display;
              newsEntries = lib.sort (a: b: a.time > b.time) (
                lib.filter (a: a.condition) rawModule'.config.news.entries
              );

              inherit (module._module.args) pkgs;

              extendModules = args: withExtraAttrs (rawModule'.extendModules args);
            };
          deferred = final.caisson.integrations.deferOptionCheckBeside manifest unchecked rawModule;
        in
        {
          value = withExtraAttrs deferred.value;
          inherit (deferred)
            config
            options
            graph
            confirm
            ;
        };

      # The evaluator step of a home-manager configuration, on the lib
      # and manifest it is evaluated with: the evaluation over the composition, with the
      # `ecosystemArgs` of the `WithEcosystemArgs` variant merged over the composed call last.
      # `variant` is what `compose` takes, the entry point and its
      # module list. An integration that evaluates the class the other
      # way builds
      # its configurations from this.
      evaluation =
        variant: args: given:
        let
          composed = compose variant given args;
          ecosystemArgs =
            composed.ecosystemArgs
            // final.caisson.integrations.ecosystemArgsBeside { attr = "extraSpecialArgs"; } args;
          evaluated = evaluate given.manifest ecosystemArgs;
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
          # Where home-manager came from, as `resolveSrcIn` resolved it,
          # with the refusal of a source of the wrong kind or of a
          # second source beside the declared one
          # (`secondSourceRefusalOf`), each opening with the context of
          # the entry point.
          ecosystems.home-manager =
            let
              context = variant.context or "caisson.home-manager";
              explicit = args.ecosystemSrc or null;
              account = final.caisson.integrations.ecosystemAccountOf (ecosystemOf context) {
                inherit explicit;
                inherit (given) manifest;
              };
            in
            account
            // {
              refusal =
                if account.refusal != null then
                  account.refusal
                else
                  secondSourceRefusalOf {
                    inherit context;
                    what = whatOf given.manifest;
                  } given.manifest explicit;
            };
          # What evalModules received: each module the configuration
          # module imports, then home-manager's module list. A
          # configuration module given through `ecosystemArgs` is
          # recorded as a single module.
          modules =
            final.caisson.integrations.evaluatedModulesOf {
              attr = "configuration";
            } args composed.configurationModules
            ++ [
              (final.caisson.integrations.ecosystemUnit {
                key = "home-manager";
                project = "home-manager";
                file = "modules/modules.nix";
              })
            ];
          # `activationPackage` is the activation package of the
          # home-manager configuration, which a NixOS, nix-darwin, or
          # system-manager configuration above runs when it is activated
          # itself. `standaloneActivationPackage` is what
          # `home-manager switch` builds and runs: the same activation,
          # after the drift check against the configurations above
          # (`standaloneActivationOf`).
          #
          # Both record the same generation, the activation package of
          # the home-manager configuration. `home-manager switch` sets
          # the profile of the generations to what it built when that
          # holds `gen-version`, and then runs `activate` with
          # `--driver-version 1`, which leaves the profile to the
          # program that runs it. The standalone activation leaves
          # `gen-version` out, so `home-manager switch` sets no profile,
          # and runs `activate` of the activation package without
          # `--driver-version`, so that `activate` sets the profile to
          # the activation package, as when a NixOS configuration runs
          # it.
          #
          # `username` is the user of the home-manager configuration,
          # `home.username`, taken from the evaluated options without
          # checking the assertions of the home-manager configuration.
          # home-manager's assertions use `home.homeDirectory`. A
          # home-manager configuration whose user has no account in the
          # configuration above may leave it unset. The configuration
          # above takes the user from here and refuses that
          # home-manager configuration with an assertion that names it.
          outputs = {
            inherit (evaluated.config.home) username;
            inherit (value) activationPackage;
            standaloneActivationPackage = selection.standaloneActivationOf {
              inherit (value) pkgs;
              package = value.activationPackage;
              omit = [ "gen-version" ];
              arguments = ''
                set -- "$@" --caisson-end
                while [ "$1" != --caisson-end ]; do
                  case $1 in
                    --driver-version) shift 2 ;;
                    *)
                      set -- "$@" "$1"
                      shift
                      ;;
                  esac
                done
                shift
              '';
              check =
                if value.config.caisson.drift.warn or true then
                  selection.driftCheckOf {
                    jq = "${value.pkgs.jq}/bin/jq";
                    optionText = "`caisson.drift.warn`";
                    # The profiles of this home-manager configuration
                    # that the NixOS configuration above sets, taken from
                    # the profile adapter over these evaluated options.
                    profiles = selection.profilesSetBySystemConfiguration (
                      given.manifest // { value = { inherit (value) config; }; }
                    );
                  } given.manifest
                else
                  "";
            };
          };
        };

      # The integrations whose configurations are the NixOS, nix-darwin
      # and system-manager configurations a home-manager configuration
      # can be nested in.
      systemConfigurationTypes = [
        "nixos"
        "nix-darwin"
        "system-manager"
      ];

      # A home-manager configuration is published as
      # `homeConfigurations.<name>`, the evaluated home-manager
      # configuration, which is what the home-manager CLI evaluates, with
      # the standalone activation as `activationPackage`
      # (`standaloneActivationPackage` of the outputs). A
      # home-manager configuration nested in a NixOS, nix-darwin, or
      # system-manager configuration is named `<name>@<configuration>`,
      # the name the home-manager configuration is declared under and
      # the name that NixOS, nix-darwin, or system-manager configuration
      # is declared under. The CLI looks for `$USER@$(hostname)`, so a
      # home-manager configuration named after its user is found there.
      # A home-manager
      # configuration with no such configuration above it keeps its
      # name.
      exportsTo = {
        upstream.attrset = "homeConfigurations";
        value =
          manifest:
          manifest.value
          // {
            activationPackage = manifest.outputs.standaloneActivationPackage;
            activation-script = manifest.outputs.standaloneActivationPackage;
          };
        name =
          { name, manifest }:
          let
            systemConfiguration = final.caisson.integrations.nearestOf systemConfigurationTypes manifest;
            systemConfigurationName =
              if systemConfiguration == null then null else systemConfiguration.name or null;
          in
          if systemConfigurationName == null then
            { value = name; }
          else
            {
              value = "${name}@${systemConfigurationName}";
              description = "named ${name}@${systemConfigurationName} from its name and the name of the ${
                { nixos = "NixOS"; }.${systemConfiguration.type} or systemConfiguration.type
              } configuration it is under";
            };
      };

      # The profile adapter of a home-manager configuration: where the
      # Nix profiles of the home-manager configuration are, what each
      # holds, and what sets each, as data taken from the evaluated
      # home-manager configuration of `manifest`. The activation
      # module of a NixOS or nix-darwin configuration uses it to install the packages it sets,
      # and `topside profile list` prints the profiles from it.
      #
      # `activate` is the program that activates the home-manager
      # configuration, the `activate` script of its activation
      # package. Each profile has `path`, the shell text of its path,
      # `holds`, the store path it holds once the home-manager
      # configuration is applied, and `setBy`, what sets it:
      # `activation`, the `activate` script run as the user, or
      # `systemConfiguration`, a switch of the NixOS or nix-darwin configuration the
      # home-manager configuration is nested in, which builds the profile as
      # part of the system.
      #
      # `generations` is the home-manager profile, whose generations
      # `home-manager generations` lists. Each generation is an
      # activation package. home-manager puts it in
      # `$XDG_STATE_HOME/nix/profiles` when that directory exists, and
      # in `/nix/var/nix/profiles/per-user/$USER` otherwise
      # (`modules/lib-bash/activation-init.sh` of home-manager).
      # `activate` sets it when it is run with no driver version, as
      # the units of a NixOS configuration run it, and `home-manager switch` sets
      # it before it runs `activate`.
      #
      # `packages` is the profile that holds `home.path`, the packages
      # of the home-manager configuration, at `home.profileDirectory`.
      # By default `activate` installs `home.path` there with `nix-env`
      # or `nix profile`. Where home-manager's option
      # `submoduleSupport.externalPackageInstall` is true, which
      # `caisson.useUserPackages` sets, the path is
      # `/etc/profiles/per-user/<user>` and the NixOS configuration
      # sets it. A system-manager configuration refuses a
      # home-manager configuration nested in it that sets
      # `caisson.useUserPackages`.
      profileAdapter =
        manifest:
        let
          inherit (manifest.value.config) home;
          # A module list written for a test may leave out the file of
          # home-manager that declares `submoduleSupport`, and then the
          # activation installs the packages, as with the option false.
          externalPackageInstall =
            (manifest.value.config.submoduleSupport or { }).externalPackageInstall or false;
        in
        {
          activate = "${manifest.outputs.activationPackage}/activate";
          profiles = {
            generations = {
              path = "\${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/home-manager";
              holds = manifest.outputs.activationPackage;
              setBy = "activation";
            };
            packages = {
              path = home.profileDirectory;
              holds = home.path;
              setBy = if externalPackageInstall then "systemConfiguration" else "activation";
            };
          };
        };

      /**
        Builds a configuration of the home-manager integration from
        [`compose`](lib.md#lib.caisson.home-manager.compose) and
        [`evaluate`](lib.md#lib.caisson.home-manager.evaluate). The
        `lib.caisson.home-manager` and `lib.caisson.home-manager-minimal`
        entry points build their configurations with it, and differ in
        the module list alone.

        The configuration is a home-manager configuration: it is declared
        under `caisson.children.home-manager`, published under
        `homeConfigurations`, and evaluated per system.

        # Inputs

        `variant`

        : What `compose` takes: `context`, `minimal`, and `integration`.

        `args`

        : The entry point's arguments, as
          [`mkConfiguration`](lib.md#lib.caisson.home-manager.mkConfiguration)
          takes them.

        # Type

        ```
        configuration ::
          {
            context? :: String;
            minimal? :: Bool;
            integration? :: String;
          }
          -> AttrSet
          -> Configuration
        ```
      */
      configuration =
        variant: args:
        selection.mkModuleConfiguration {
          selection = {
            class = "homeManager";
            integration = variant.integration or "home-manager";
            inherit args;
          };
          type = "home-manager";
          # A home-manager configuration is evaluated per system: it
          # has an evaluation result for each system its parent
          # evaluates its children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # A home-manager configuration is activated for its user. Its
          # identity is its activation package; its marker is a file
          # under `$HOME/.local/state`, named by `$HOME` and not by
          # `$XDG_STATE_HOME`, which a unit of a NixOS configuration and a shell
          # may set differently. The home-manager module
          # `activation-marker` writes. The configurations with an
          # activation nested in the home-manager configuration
          # check it. Its profile adapter (`profileAdapter`) says where
          # its profiles are and what sets each.
          activation = {
            identity = manifest: manifest.outputs.activationPackage.outPath;
            marker = manifest: "$HOME/.local/state/caisson/markers/${selection.markerFileName manifest}";
            inherit profileAdapter;
          };
          # Each evaluation result of a home-manager configuration
          # checks that its activation package builds, the package
          # `home-manager switch` builds and activates.
          checks =
            { outputs, ... }:
            {
              activation = {
                derivation = outputs.activationPackage;
                category = "build";
                description = "the activation package of the home-manager configuration builds";
              };
            };
          evaluate = evaluation variant args;
        };

      integration = selection.mkIntegration {
        name = "home-manager";
        class = "homeManager";
        # A home-manager configuration that is a top configuration, as the
        # home-manager CLI evaluates it: the evaluated home-manager
        # configuration, with its `activationPackage`. Where the
        # composition declares several systems, it is the evaluated
        # home-manager configurations by system, and where it has none,
        # the empty set (`integrations.topValue`).
        top = selection.topValue;
        /**
          Builds a home-manager configuration, which describes one
          user's files, packages, and services. It is evaluated with the
          home-manager evaluator, the modules under `modules` in its
          home-manager source. A home-manager configuration is declared
          under `caisson.children.home-manager.<name>` in a module in
          any configuration, or finalized as a top configuration.

          A home-manager configuration is evaluated per system, once for
          each system that its parent evaluates its children for. Nested
          in a configuration evaluated per system, such as a NixOS,
          nix-darwin, system-manager, or home-manager configuration, it
          is evaluated for the same system as that configuration. Nested
          in a configuration evaluated once that states its `system`, it
          is evaluated for that system. Nested in any other configuration
          evaluated once, such as a structural configuration or the
          top configuration, it is evaluated for the systems in force there.
          In the top configuration, those are the `systems` given to `mkLib`.
          A configuration above it lists other systems with
          `caisson.forChildren.systems`. The list applies to the
          configurations nested in that configuration, down to the first
          configuration that is evaluated for a system or states a list.

          `configModule` defaults to the configuration registered as
          `configs/home-manager/<name>`, where `<name>` is the
          home-manager configuration name. `home.username` defaults to
          its attribute name: `alice` for
          `caisson.children.home-manager.alice`. A module in the
          home-manager configuration may set a different username.

          The home-manager configuration runs on the package set that
          `defaultPkgs` selects (see
          [`pkgSetOf`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetOf)).
          A home-manager configuration constructed with no `defaultPkgs`
          and nested in a NixOS configuration runs on the package set
          that the NixOS configuration runs on, unless the NixOS
          configuration sets `caisson.forChildren.defaultPkgs`. `pkgs` in
          the home-manager configuration is that package set. The
          evaluation leaves out home-manager's nixpkgs module, as
          home-manager's NixOS module does under `useGlobalPkgs`.
          So `nixpkgs.config` and `nixpkgs.overlays` belong in the
          package config. A configuration whose modules define either
          is refused, under `mkForce` too, with a message that names
          each option and the file that defines it
          ([`nixpkgsOptionsRefusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.nixpkgsOptionsRefusalModule)).
          The modules can also use the package set of
          any package config for that system, as
          `lib.caisson.nixpkgs.pkgSets.<name>.children.nixpkgs.<system>.value`.

          A home-manager configuration nested in a NixOS, nix-darwin, or
          system-manager configuration gets the childless evaluation
          result of the nearest such configuration above it. The
          integration passes `config` from that result to the
          home-manager configuration as the module argument `osConfig`,
          and that configuration's class as `osClass`. That class is
          `nixos`, `darwin`, or `systemManager`. These are the arguments
          that home-manager's NixOS and nix-darwin modules pass to a
          home-manager configuration they embed. The childless evaluation
          leaves out the child configurations, because the home-manager
          configuration is one of them. A home-manager configuration with
          none of these configurations above it gets `osConfig = null`,
          as a home-manager configuration evaluated by home-manager alone
          does. An `osConfig` passed to `mkConfiguration` takes the place
          of that `config`.

          home-manager's legacy argument `nixosConfig` stays null. Its
          fontconfig module uses `nixosConfig.home-manager.useUserPackages`,
          an option that only home-manager's NixOS module declares, and
          caisson does not use that module.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The home-manager configuration's module. When it is
            null, the configuration registered under its name. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none. Further
            modules of the class come from `moduleImports`.

          `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

          : The home-manager source tree: a function of the dependencies
            passed to `mkLib` that returns it, such as
            `dependencies: dependencies.home-manager`. When it is null,
            the source resolves from the composition, as
            [Ecosystem sources](../concepts/ecosystem-sources.md)
            describes.

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

          : The package set that the configuration runs on: a function
            that receives the package sets available for its system, by
            package config name, and returns the set to run on. When it
            is null, the selection that the nearest configuration above
            makes applies, which inside a NixOS configuration is that
            configuration's package set, and the package set named
            `default` where none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from the `homeManager` class in
            `lib.caisson.modules`, a function of the library that the
            configuration is evaluated with. It replaces the class's
            default selection, which is every entry named `default`
            followed by what the configurations above added. A selection
            given here gets `modules.homeManager."caisson/activation-drift"`,
            and the parent module that a NixOS, nix-darwin, or
            system-manager configuration adds,
            `modules.homeManager."caisson/nixos-parent"` or
            `modules.homeManager."caisson/darwin-parent"`, only if it
            lists them.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : A selection added to that selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the class's default
            selection, matched by registry key, such as
            `lib: [ lib.caisson.modules.homeManager.<name> ]`. A module
            that the default does not contain is not an error. It removes
            nothing from `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The configuration's tags, in place of its default tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes nothing from
            `tags`.

          `osConfig` (Null | AttrSet; default `null`)

          : The value of the module argument `osConfig`. When it is null,
            a home-manager configuration nested in a NixOS, nix-darwin,
            or system-manager configuration gets the `config` of the
            nearest such configuration, and any other home-manager
            configuration gets null.

          `check` (Null | Bool; default `null`)

          : home-manager's `check` argument, which checks option
            definitions. Null passes `true`.

          # Type

          ```
          mkConfiguration ::
            {
              configModule? :: Null | Module;
              ecosystemSrc? :: Null | (AttrSet -> Source);
              defaultPkgs? :: Null | (AttrSet -> Pkgs);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              osConfig? :: Null | AttrSet;
              check? :: Null | Bool;
            }
            -> Configuration
          ```

          # Examples

          ```nix
          {
            caisson.children.home-manager.alice =
              lib.caisson.home-manager.mkConfiguration { };
          }
          ```
        */
        mkConfiguration =
          {
            # The module of the home-manager configuration. When
            # absent, the configuration registered under its name
            # (`lib.caisson.configs.home-manager.<name>`). A
            # configuration with nothing registered under its name is
            # refused. A top configuration whose `mkLib` call passes no `name`
            # is not refused when nothing is registered for the
            # integration, and has no config module. Pass
            # `configModule = { };` for none.
            # Further modules of the class are selected with
            # `moduleImports`, from the registry. home-manager's module
            # list belongs to the entry point: mkConfiguration
            # evaluates with the whole module tree,
            # lib.caisson.home-manager-minimal.mkConfiguration with the
            # necessary modules alone.
            configModule ? null,
            # The home-manager source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.home-manager`. When absent,
            # resolved from the composition's declarations.
            ecosystemSrc ? null,
            # The package set the home-manager configuration runs on:
            # a function that receives the package sets available
            # where it is declared, as an attribute set by package
            # config name, each for the system it is evaluated for, and
            # returns the set to run on. When absent, the selection of
            # the nearest
            # configuration above, which inside a NixOS configuration
            # is the set of that configuration, and the set named
            # `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the homeManager class of the registry.
            # It replaces the default of the class, which is every
            # entry named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the homeManager class, matched by registry key: a function
            # of the configuration's lib,
            # `lib: [ lib.caisson.modules.homeManager.<name> ]`. Naming
            # a module the default does not hold is not an error. It
            # does not remove a module beside `moduleImports`.
            excludedDefaultModuleImports ? null,
            # The tags of the configuration, a list of strings, in place
            # of its default tags.
            tags ? null,
            # Tags added to the tags, whichever apply.
            extraTags ? null,
            # Tags removed from the default tags. It does not remove a tag beside
            # `tags`.
            excludedDefaultTags ? null,
            # The value of the module argument `osConfig`. When absent,
            # a home-manager configuration nested in a NixOS,
            # nix-darwin, or system-manager configuration gets the
            # `config` of the nearest such configuration, and any other
            # home-manager configuration gets null.
            osConfig ? null,
            # home-manager's `check`.
            check ? null,
          }@args:
          configuration { } args;
        /**
          The variant of
          [`mkConfiguration`](lib.md#lib.caisson.home-manager.mkConfiguration)
          that also takes `ecosystemArgs`, merged over the composed
          evaluator call last. It is how to pass the `lib` argument that
          home-manager takes. Its `extraSpecialArgs` join the special
          arguments that caisson supplies. Those are `lib`, `modulesPath`,
          and `osConfig`; `osClass` inside a NixOS, nix-darwin, or
          system-manager configuration; and `darwinConfig` inside a
          nix-darwin configuration. A special argument with one of those
          names is refused. Pass `ecosystemArgs.lib` or
          `ecosystemArgs.modulesPath` to replace `lib` or `modulesPath`.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

          : As for `mkConfiguration`.

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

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

          `osConfig` (Null | AttrSet; default `null`)

          : As for `mkConfiguration`.

          `check` (Null | Bool; default `null`)

          : As for `mkConfiguration`.

          `ecosystemArgs` (Null | AttrSet; default `null`)

          : Merged over the composed evaluator call, last. That call
            passes `configuration`, `pkgs`, `lib`, `modulesPath`,
            `minimal`, and `check`. Its `extraSpecialArgs` join the
            special arguments that caisson supplies, and may not name
            `lib` or `modulesPath`. Its `lib` and `modulesPath` replace
            those that the modules receive.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              ecosystemSrc? :: Null | (AttrSet -> Source);
              defaultPkgs? :: Null | (AttrSet -> Pkgs);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              osConfig? :: Null | AttrSet;
              check? :: Null | Bool;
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
            osConfig ? null,
            check ? null,
            ecosystemArgs ? null,
          }@args:
          configuration { } args;
        extra = {
          # What an alt over this class builds on: the composition,
          # the evaluator's call, and the two put together as a
          # configuration of this integration (`configuration`, given
          # what `compose` takes and the arguments of the entry
          # point). Both module lists come out of the same
          # home-manager source and run through the same evaluation,
          # so the entry points differ in the module list alone.
          inherit compose evaluate configuration;
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        home-manager =
          let
            prevNs = (prev.caisson or { }).home-manager or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };

      # home-manager's library under the name home-manager's modules
      # use, from the composition's declared home-manager; forced
      # only when used. This entry is where `lib.hm` comes from, so a
      # home-manager evaluation runs on one composed library that
      # already carries it.
      hm = (prev.hm or { }) // hmLibDeclared;

      # The home-manager maintainers merged into the nixpkgs
      # maintainer list, which is what the `meta.maintainers` type
      # check of nixpkgs uses (modules/lib/stdlib-extended.nix of the
      # home-manager source does the same). nixpkgs imports its list
      # from a file beside the `lib` directory, so this name forces
      # that file, and a composition whose `nixpkgs-lib` part is the
      # lib directory alone (the nixpkgs.lib mirror) has no list to
      # import: forced only when something uses the merged list. A
      # composition that declares no home-manager has no maintainers
      # to merge and leaves the list as it found it.
      maintainers =
        (prev.maintainers or { }) // (if declaredSrc != null then hmLibDeclared.maintainers else { });
    };

}
