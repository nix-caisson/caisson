# SPDX-License-Identifier: MIT
#
# The nixos integration: it owns the `nixos` class and
# evaluates it with `nixos/lib/eval-config.nix` from a nixpkgs source
# tree, over the composed library. `compose` (in compose.nix) is the
# composition of the class, shared with any integration that evaluates
# the class another way.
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
      # The source of the NixOS module collection: `nixos/modules` and
      # `nixos/lib/eval-config.nix`, of the composition's `nixos` key.
      # The library the modules run on is the composed lib, from the
      # `nixpkgs-lib` key, and the package set is a package config,
      # from the `nixpkgs` key: three parts, each from a separate key.
      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "nixos";
        context = "caisson.nixos";
        # What the evaluators of the class read: eval-config and NixOS'
        # module list for nixos and a microvm guest, and the library of
        # NixOS for nixos-minimal.
        holds = [
          "nixos/lib/default.nix"
          "nixos/lib/eval-config.nix"
          "nixos/modules/module-list.nix"
        ];
      };

      composeNixos = import ./compose.nix;

      # What `nixosSystem` of the nixpkgs flake adds to a configuration
      # from the flake it is called from, here from `src`, the source
      # of the module collection, when that source is a flake: the
      # store path of the flake as `nixpkgs.flake.source`, which pins
      # `nixpkgs` in the flake registry and in `nix.nixPath`, and the
      # version suffix and revision the library of the flake carries
      # (lib/flake-version-info.nix of nixpkgs). Each is a default,
      # which a module of the configuration may replace. A source that
      # is not a flake gets none of them, as with eval-config.
      flakeSourceModule =
        src:
        let
          flake = final.caisson.integrations.flakeSourceOf src;
        in
        final.caisson.integrations.caissonModule {
          key = "caisson.nixos.flakeSource";
          file = "caisson-nixos:flakeSource";
          module =
            { lib, ... }:
            {
              _file = "caisson-nixos:flakeSource";
              config =
                if flake == null then
                  { }
                else
                  {
                    nixpkgs.flake.source = lib.mkDefault flake.outPath;
                    system.nixos.versionSuffix = lib.mkDefault ".${
                      builtins.substring 0 8 (flake.lastModifiedDate or "19700101")
                    }.${flake.shortRev or "dirty"}";
                    system.nixos.revision = lib.mkDefault (flake.rev or null);
                  };
            };
        };

      # The composition of the class, on the lib and manifest the configuration is evaluated with: the
      # module list, the special arguments, the system, the package
      # sets and the resolved nixpkgs source, from the caisson
      # arguments. Every entry point here builds on it, and so does an
      # integration that evaluates the nixos class with another
      # evaluator (nixos-minimal), through `lib.caisson.nixos.compose`.
      compose =
        {
          context ? "lib.caisson.nixos.mkConfiguration",
          # Whether the evaluation carries NixOS' nixpkgs module, so
          # the package set lands on `nixpkgs.pkgs`; without it, the
          # set is the `pkgs` module argument.
          nixpkgsModule ? true,
          # The integration whose registered configurations the
          # configuration is found among by name: `nixos-minimal` for
          # the minimal evaluator, `microvm` for a microvm guest.
          integration ? "nixos",
        }:
        given: args:
        let
          composed = composeNixos { inherit context nixpkgsModule integration; } given args;
          src = resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            inherit (given) manifest;
          };
        in
        composed
        // {
          inherit src;
          # An evaluation with NixOS' module list gets what
          # `nixosSystem` adds when the module collection comes from a
          # flake. Without that list, the options it sets are not
          # declared.
          modules = composed.modules ++ (if nixpkgsModule then [ (flakeSourceModule src) ] else [ ]);
          # Where the module collection came from, as `src` was
          # resolved, which the manifest records as `ecosystems.nixos`.
          srcAccount = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit (given) manifest;
          };
        };

      # The evaluator's call, on the lib and manifest the configuration is evaluated with: eval-config
      # over the composition, for the configuration's system.
      # `baseModules` is passed where the entry point names NixOS'
      # module list itself. `ecosystemArgs`, which only the pattern of
      # the `WithEcosystemArgs` variant admits, is merged over the call last.
      evaluate =
        { explicitBaseModules }:
        args: given:
        let
          common = compose { } given args;
          callArgs = {
            modules = common.modules;
            specialArgs = common.specialArgs;
            # `nixos/lib/eval-config.nix` of the nixpkgs source
            # defaults `lib` to `import ../../lib`, the library of the
            # source tree it lives in. Naming it makes the composed library
            # what the evaluation runs on: its `evalModules`, its
            # merging and its type checking, and the library the
            # result publishes as `.lib`.
            lib = common.lib;
            system = common.system;
          }
          // (
            if explicitBaseModules then
              { baseModules = import "${common.src}/nixos/modules/module-list.nix"; }
            else
              { }
          )
          // final.caisson.integrations.ecosystemArgsBeside { } args;
          deferred = final.caisson.integrations.deferOptionCheck given.manifest (
            import "${common.src}/nixos/lib/eval-config.nix" callArgs
          );
          inherit (deferred) value;
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # Where the module collection came from, as `src` was resolved.
          ecosystems.nixos = common.srcAccount;
          # What eval-config received: NixOS' module list, then the
          # modules of the composition.
          modules = [
            (final.caisson.integrations.ecosystemUnit {
              key = "nixos";
              project = "nixpkgs";
              file = "nixos/modules/module-list.nix";
            })
          ]
          ++ common.modules;
          # What `nixos-rebuild` reads from a configuration, each a
          # reference into `config.system.build`.
          outputs = {
            toplevel = value.config.system.build.toplevel;
            vm = value.config.system.build.vm;
            vmWithBootLoader = value.config.system.build.vmWithBootLoader;
            images = value.config.system.build.images;
          };
        };

      # A NixOS configuration is published as
      # `nixosConfigurations.<name>`, the evaluated configuration,
      # which is what `nixos-rebuild` reads.
      exportsTo = {
        value = manifest: manifest.value;
        upstream.attrset = "nixosConfigurations";
      };

      configuration =
        variant: args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nixos";
            inherit args;
          };
          type = "nixos";
          # A NixOS configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # A NixOS configuration is activated on a computer; the
          # configurations with an activation nested in the NixOS
          # configuration check its marker.
          activation = final.caisson.integrations.systemConfigurationActivation;
          # Each evaluation result of a NixOS configuration checks that
          # its system closure builds, the closure `nixos-rebuild`
          # builds and switches to.
          checks =
            { outputs, ... }:
            {
              toplevel = {
                derivation = outputs.toplevel;
                category = "build";
                description = "the system closure of the NixOS configuration builds";
              };
            };
          evaluate = evaluate variant args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nixos";
        # A NixOS configuration that is a caisson top, as a tool reads it: the
        # evaluated configuration, which is what `nixos-rebuild --file`
        # reads and what a test or the REPL evaluates with no
        # configuration above it. Where the composition declares several
        # systems, it is the evaluated configurations by
        # system, and where it has none, the empty set: the evaluation
        # results are named as anything published is (`integrations.topValue`).
        # Its name is the name the composition declares on mkLib.
        top = final.caisson.integrations.topValue;
        class = "nixos";
        # What these return is a configuration, an attribute set that holds
        # the integration as `type` and is called as a function of
        # `{ name, parent }` through `__functor`: a parent that declares it under
        # `caisson.children.nixos.<name>` finalizes it, and
        # `mkTopConfiguration` finalizes it at a caisson top. The colmena node
        # constructors take the same arguments, and
        # `lib.caisson.nixos-minimal` these plus `prefix`. The
        # configuration is evaluated per system, once for each system its
        # parent evaluates its children for, and its package sets come from the composition,
        # through the manifest; `defaultPkgs` selects the set it runs
        # on.
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.nixos.<name>`), if any. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry. The base module list belongs to the
            # entry point: mkConfiguration and mkConfigurationFull
            # evaluate with NixOS' module list,
            # lib.caisson.nixos-minimal.mkConfiguration without it.
            configModule ? null,
            # The nixpkgs source tree: a function of the dependencies
            # passed to mkLib that returns it, `dependencies:
            # dependencies.nixpkgs`. When absent, resolved from the
            # composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, as an attribute set by package config name,
            # each for the system it is evaluated for, and returns the
            # set to run on. `defaultPkgs = pkgSets: pkgSets.stable;`
            # selects the set of the package config named `stable`.
            # A configuration nested in this NixOS configuration runs on
            # the selected set unless it or a configuration between them selects
            # another. When absent, the selection of the
            # nearest configuration above, and the set named `default`
            # where none above selects.
            defaultPkgs ? null,
            # The selection over the nixos class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nixos class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.nixos.<name> ]`. Naming a
            # module the default does not hold is not an error. It does
            # not remove a module beside `moduleImports`.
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
          configuration { explicitBaseModules = false; } args;
        # The same arguments and `ecosystemArgs`, the evaluator's
        # arguments merged over the composed call last. Its
        # `specialArgs` join the special argument caisson supplies,
        # `lib`, which it may not name.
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
          configuration { explicitBaseModules = false; } args;
        extra = {
          # eval-config with nixpkgs' module list passed explicitly as
          # `baseModules`. The signature is that of `mkConfiguration`.
          mkConfigurationFull =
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
            }@args:
            configuration { explicitBaseModules = true; } args;
          # What an alt over this class reads: the composition, and
          # how a configuration of the class is published.
          inherit compose exportsTo;
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        nixos =
          let
            prevNs = (prev.caisson or { }).nixos or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
