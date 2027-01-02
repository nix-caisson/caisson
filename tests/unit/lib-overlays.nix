# SPDX-License-Identifier: MIT
{
  lib,
  inputs ? { },
}:
let
  # The passed lib is the composed library from the unit test flake,
  # with the framework namespaces: `caisson-core` (machinery,
  # registry, manifest) and `caisson` (the integrations).
  mkFlakePartsModule = lib.caisson.flake-parts.mkModule;
  mkLibOverlay = lib.caisson-core.mkLibOverlay;
  mkModule = lib.caisson-core.mkModule;

  # caisson's flake-parts integration overlay, recovered from this
  # composition's manifest, so test compositions can register it
  # the way a consumer registering the exported overlay would.
  flakePartsOverlay = lib.caisson-core.libManifest.libOverlays.flake-parts;
  structuralOverlay = lib.caisson-core.libManifest.libOverlays.structural;

  # Test-facing mkLib: registers the flake-parts and structural
  # integrations into every test composition (so composed test
  # libraries have caisson.flake-parts.mkTopConfiguration and
  # caisson.structural.mkTopConfiguration), and otherwise defers to
  # caisson-core.mkLib.
  # Malformed arguments pass through untouched so the machinery's
  # shape errors stay observable.
  testMkLib =
    args:
    let
      raw = args.libOverlays or (_lib: { });
    in
    if !(builtins.isAttrs args) || !(builtins.isFunction raw) then
      lib.caisson-core.mkLib args
    else
      lib.caisson-core.mkLib (
        {
          # Every registered entry that is not an entry of caisson-core,
          # where the default is the entries named `default`: the test
          # compositions register the integrations they use under their
          # names and compose them all.
          libOverlayImports =
            coreLib:
            builtins.filter (entry: entry.project != "caisson-core") (
              builtins.attrValues coreLib.caisson-core.libManifest.libOverlays
            );
        }
        // args
        // {
          libOverlays =
            coreLib:
            {
              flake-parts = flakePartsOverlay;
              structural = structuralOverlay;
            }
            // raw coreLib;
        }
      );

  # The names the test bodies use: the caisson namespace, with the
  # machinery reachable at its top level as well as under
  # `caisson-core`.
  caisson = lib.caisson // {
    inherit (lib.caisson-core) mkLibOverlay mkModule importApply;
    mkLib = testMkLib;
  };

  # Two lib overlays that import each other, by key.
  cyclicLibOverlays = rec {
    a = {
      key = "a";
      imports = [ b ];
      overlay = final: prev: { cyclic-a = true; };
    };
    b = {
      key = "b";
      imports = [ a ];
      overlay = final: prev: { cyclic-b = true; };
    };
  };

  mockDependencies = {
    # The real nixpkgs.lib mirror, a source tree with lib/, which the
    # nixpkgs-lib entry reads by input name. Its `lib` is what test
    # bodies read.
    nixpkgs-lib = inputs.nixpkgs-lib;
  }
  // (
    if inputs ? parent-flake-parts then
      { flake-parts = inputs.parent-flake-parts; }
    else if inputs ? flake-parts then
      { flake-parts = inputs.flake-parts; }
    else
      { }
  );

  mkTestLib =
    {
      libOverlays ? { },
      ...
    }@args:
    caisson.mkLib ({ dependencies = mockDependencies; } // args);

  # The errors Nix raises when a call does not match the pattern of an
  # entry point, as `expectedError` values: the entry point is named
  # in the message, so `fn` is the binding the pattern is written
  # under. `[^']*` steps over the colour codes the evaluator puts
  # inside the quotes; `name` may be an alternation, for a call that
  # leaves more than one required argument out.
  argumentError = fn: kind: name: {
    type = "TypeError";
    msg = "function '[^']*${fn}[^']*' called ${kind} argument '[^']*${name}[^']*'";
  };
  missingArgument = fn: argumentError fn "without required";
  unexpectedArgument = fn: argumentError fn "with unexpected";

  # `allowUnfree` of the package config `probe`, constructed with
  # `args` in a library whose nixpkgsConfig registry holds `default`,
  # which sets it, and whose structural registry holds `site`.
  packageConfigUnfree =
    args:
    (mkTestLib {
      dependencies = mockDependencies // {
        inherit (inputs) nixpkgs;
      };
      systems = [ "x86_64-linux" ];
      libOverlays = _lib: {
        nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
      };
      modules = lib: {
        nixpkgsConfig.default = lib.caisson.nixpkgs.mkModule ({ ... }: { allowUnfree = true; });
        structural.site = lib.caisson.structural.mkModule ({ ... }: { });
      };
      pkgSets = lib: {
        probe = lib.caisson.nixpkgs.mkConfiguration ({ configModule = { }; } // args);
      };
    }).caisson-core.libManifest.pkgSets.probe.config.allowUnfree;

  # Package configs for a composition whose package sets are stand-in
  # values: `pkgSets` on mkLib, declaring a config per name whose set
  # for each system is the value given under that system.
  stubPkgSetsBySystem =
    sets: _lib:
    builtins.mapAttrs (
      _: bySystem:
      { name, parent }:
      {
        _type = "caisson-manifest";
        type = "nixpkgs";
        inherit name parent;
        children.nixpkgs = builtins.mapAttrs (system: pkgs: {
          _type = "caisson-manifest";
          type = "nixpkgs";
          name = system;
          value = pkgs;
        }) bySystem;
      }
    ) sets;

  # The same, with each config building a set for x86_64-linux alone,
  # the value given.
  stubPkgSets =
    sets: stubPkgSetsBySystem (builtins.mapAttrs (_: pkgs: { x86_64-linux = pkgs; }) sets);

  # The manifest of the package config `probe` with the module
  # `configModule`, evaluated over `config.nix` of the nixpkgs of the
  # unit test flake, for x86_64-linux.
  packageConfigWith =
    configModule:
    (mkTestLib {
      dependencies = mockDependencies // {
        inherit (inputs) nixpkgs;
      };
      systems = [ "x86_64-linux" ];
      libOverlays = _lib: {
        nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
      };
      pkgSets = lib: { probe = lib.caisson.nixpkgs.mkConfiguration { inherit configModule; }; };
    }).caisson-core.libManifest.pkgSets.probe;

  # The package config `default` with no module, built from the stub
  # nixpkgs source of tests/unit/nixpkgs-stub for x86_64-darwin and
  # aarch64-darwin.
  stubSourcePkgSets =
    (mkTestLib {
      dependencies = mockDependencies // {
        nixpkgs = ./nixpkgs-stub;
      };
      systems = [
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      libOverlays = _lib: {
        nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
      };
      pkgSets = lib: { default = lib.caisson.nixpkgs.mkConfiguration { }; };
    }).caisson-core.libManifest.pkgSets.default;

  # The value of an option of the type `type` that a single module defines
  # as `value`.
  moduleOption =
    type: value:
    (lib.evalModules {
      modules = [
        {
          options.value = lib.mkOption { inherit type; };
          config.value = value;
        }
      ];
    }).config.value;

  # The integrations the parent registers, each with its entry
  # points.
  integrationNames = [
    "nixos"
    "nixos-minimal"
    "nixos-test"
    "nix-unit"
    "nix-darwin"
    "hjem"
    "home-manager"
    "home-manager-minimal"
    "flake-parts"
    "structural"
    "caisson-colmena"
    "caisson-disko"
    "disko"
    "caisson-facter"
    "caisson-microvm"
    "microvm"
    "caisson-nixops4-composite"
    "caisson-nixops4-resource"
    "terranix"
    "system-manager"
    "treefmt-nix"
    "nvf"
    "nixvim"
    "nemacs"
    "nix-topology"
    "kubenix"
    "nixidy"
  ];

in
{
  importApply = {
    "test: applies static args to a function" = {
      expr =
        let
          fn = args: { result = args.x + args.y; };
          applied = caisson.importApply fn {
            x = 1;
            y = 2;
          };
        in
        applied.result;
      expected = 3;
    };

    "test: preserves wrapper metadata while applying args" = {
      expr =
        let
          wrappedModule = {
            _file = "wrapper";
            imports = [
              (args: { result = args.x; })
            ];
          };
          applied = caisson.importApply wrappedModule { x = 7; };
        in
        {
          file = applied._file;
          result = (builtins.head applied.imports).result;
        };
      expected = {
        file = "wrapper";
        result = 7;
      };
    };

    "test: handles nested wrappers while applying args" = {
      expr =
        let
          wrappedModule = {
            _file = "outer";
            imports = [
              {
                _file = "inner";
                imports = [
                  (args: { result = args.x + 1; })
                ];
              }
            ];
          };
          applied = caisson.importApply wrappedModule { x = 4; };
        in
        {
          outerFile = applied._file;
          innerFile = (builtins.head applied.imports)._file;
          result = (builtins.head (builtins.head applied.imports).imports).result;
        };
      expected = {
        outerFile = "outer";
        innerFile = "inner";
        result = 5;
      };
    };

    "test: wraps path imports with _file and imports" = {
      expr =
        let
          modulePath = builtins.toFile "import-apply-path-module.nix" ''
            args: { result = args.x * 2; }
          '';
          applied = caisson.importApply modulePath { x = 4; };
        in
        {
          file = builtins.toString applied._file;
          result = (builtins.head applied.imports).result;
        };
      expected =
        let
          modulePath = builtins.toFile "import-apply-path-module.nix" ''
            args: { result = args.x * 2; }
          '';
        in
        {
          file = builtins.toString modulePath;
          result = 8;
        };
    };

    "test: handles path imports that already contain wrappers" = {
      expr =
        let
          modulePath = builtins.toFile "import-apply-wrapped-path-module.nix" ''
            {
              _file = "inner-module";
              imports = [ (args: { result = args.msg; }) ];
            }
          '';
          applied = caisson.importApply modulePath { msg = "ok"; };
        in
        {
          outerFile = builtins.toString applied._file;
          innerFile = (builtins.head applied.imports)._file;
          result = (builtins.head (builtins.head applied.imports).imports).result;
        };
      expected =
        let
          modulePath = builtins.toFile "import-apply-wrapped-path-module.nix" ''
            {
              _file = "inner-module";
              imports = [ (args: { result = args.msg; }) ];
            }
          '';
        in
        {
          outerFile = builtins.toString modulePath;
          innerFile = "inner-module";
          result = "ok";
        };
    };

    "test: keeps the other attributes of a wrapper while applying args" = {
      expr =
        let
          wrappedModule = {
            _file = "wrapper";
            key = "probe";
            imports = [
              (args: { result = args.x; })
            ];
            options.kept = "options";
            config.kept = "config";
          };
          applied = caisson.importApply wrappedModule { x = 7; };
        in
        builtins.removeAttrs applied [ "imports" ]
        // {
          result = (builtins.head applied.imports).result;
        };
      expected = {
        _file = "wrapper";
        key = "probe";
        options.kept = "options";
        config.kept = "config";
        result = 7;
      };
    };

    "test: works when function ignores provided args" = {
      expr =
        let
          fn = _args: { fixed = true; };
          applied = caisson.importApply fn { ignored = 1; };
        in
        applied.fixed;
      expected = true;
    };

  };

  mkModule = {
    "test: applies the flat closure attrset" = {
      expr =
        let
          module =
            {
              closure-lib,
              mkModule,
              ...
            }:
            { config, ... }:
            {
              hasDependencies = builtins.isAttrs closure-lib.caisson.dependencies;
              hasLib = builtins.isAttrs closure-lib;
              hasMkMod = builtins.isFunction mkModule;
            };
          result = mkFlakePartsModule module;
          evaluated = result { config = { }; };
        in
        evaluated.hasDependencies && evaluated.hasLib && evaluated.hasMkMod;
      expected = true;
    };

    "test: closure args can be ignored with an open pattern" = {
      expr =
        let
          module =
            { ... }:
            { config, ... }:
            {
              ok = true;
            };
          evaluated = (mkFlakePartsModule module) { config = { }; };
        in
        evaluated.ok;
      expected = true;
    };

    "test: throws on a plain attrset module" = {
      expr = builtins.tryEval (mkFlakePartsModule {
        options = { };
      });
      expected = {
        success = false;
        value = false;
      };
    };

    "test: path modules get _file and a path-based dedup key" = {
      expr =
        let
          modulePath = builtins.toFile "mk-module-path-module.nix" ''
            { ... }: { config, ... }: { ok = true; }
          '';
          result = mkFlakePartsModule modulePath;
        in
        {
          file = builtins.toString result._file;
          key = result.key;
          ok = ((builtins.head result.imports) { config = { }; }).ok;
        };
      expected =
        let
          modulePath = builtins.toFile "mk-module-path-module.nix" ''
            { ... }: { config, ... }: { ok = true; }
          '';
        in
        {
          file = builtins.toString modulePath;
          key = builtins.toString modulePath;
          ok = true;
        };
    };

    "test: the same path wrapped twice yields the same key" = {
      expr =
        let
          modulePath = builtins.toFile "mk-module-dedup-module.nix" ''
            { ... }: { config, ... }: { ok = true; }
          '';
          a = mkFlakePartsModule modulePath;
          b = mkFlakePartsModule modulePath;
        in
        a.key == b.key;
      expected = true;
    };

    "test: handles wrapped module with _file and imports" = {
      expr =
        let
          innerModule =
            { mkModule, ... }:
            { config, ... }:
            {
              hasMkMod = builtins.isFunction mkModule;
            };
          wrapped = {
            _file = "test-wrapper";
            imports = [ innerModule ];
          };
          result = mkFlakePartsModule wrapped;
        in
        builtins.isAttrs result && builtins.hasAttr "_file" result && builtins.hasAttr "imports" result;
      expected = true;
    };
  };

  mkModuleFactory = {
    "test: mkModule returns class-specific normalizer" = {
      expr = builtins.isFunction (caisson.mkModule "test-class");
      expected = true;
    };

    "test: class-specific mkModule closes nested mkModule over same class" = {
      expr =
        let
          mkTestClassModule = caisson.mkModule "test-class";
          module =
            { mkModule, ... }:
            { config, ... }:
            let
              nested = mkModule (
                nestedClosure:
                { config, ... }:
                let
                  nestedResult =
                    (nestedClosure.mkModule (
                      { ... }:
                      { config, ... }:
                      {
                        nestedOk = true;
                      }
                    ))
                      { config = { }; };
                in
                {
                  nestedMkModProducesModule = nestedResult.nestedOk or false;
                }
              );
              nestedResult = nested { config = { }; };
            in
            {
              nestedMkModProducesModule = nestedResult.nestedMkModProducesModule or false;
            };
          result = (mkTestClassModule module) { config = { }; };
        in
        result.nestedMkModProducesModule;
      expected = true;
    };

    "test: class-specific mkModule closures are independent across classes" = {
      expr =
        let
          mkClassA = caisson.mkModule "class-a";
          mkClassB = caisson.mkModule "class-b";

          classModule =
            classLabel:
            { mkModule, ... }:
            { config, ... }:
            let
              nested = mkModule (
                { ... }:
                { config, ... }:
                {
                  nestedLabel = classLabel;
                }
              );
              nestedResult = nested { config = { }; };
            in
            {
              label = classLabel;
              inherit (nestedResult) nestedLabel;
            };

          resultA = (mkClassA (classModule "class-a")) { config = { }; };
          resultB = (mkClassB (classModule "class-b")) { config = { }; };
        in
        {
          classA = resultA.label == "class-a" && resultA.nestedLabel == "class-a";
          classB = resultB.label == "class-b" && resultB.nestedLabel == "class-b";
        };
      expected = {
        classA = true;
        classB = true;
      };
    };

    "test: flake-parts.mkModule is equivalent to mkModule \"flake\"" = {
      expr =
        let
          module =
            {
              closure-lib,
              mkModule,
              ...
            }:
            { config, ... }:
            {
              hasDependencies = builtins.isAttrs closure-lib.caisson.dependencies;
              hasLib = builtins.isAttrs closure-lib;
              nestedOk =
                (mkModule (
                  { ... }:
                  { config, ... }:
                  {
                    ok = true;
                  }
                ))
                  { config = { }; };
            };

          viaAlias = (caisson.flake-parts.mkModule module) { config = { }; };
          viaFactory = ((caisson.mkModule "flake") module) { config = { }; };
        in
        {
          viaAlias = {
            hasDependencies = viaAlias.hasDependencies;
            hasLib = viaAlias.hasLib;
            nestedOk = viaAlias.nestedOk.ok or false;
          };
          viaFactory = {
            hasDependencies = viaFactory.hasDependencies;
            hasLib = viaFactory.hasLib;
            nestedOk = viaFactory.nestedOk.ok or false;
          };
        };
      expected = {
        viaAlias = {
          hasDependencies = true;
          hasLib = true;
          nestedOk = true;
        };
        viaFactory = {
          hasDependencies = true;
          hasLib = true;
          nestedOk = true;
        };
      };
    };
  };

  mkLibOverlay = {
    "test: applies the closure attrset to the overlay" = {
      expr =
        (caisson.mkLibOverlay (
          { closure-lib, ... }:
          {
            overlay = final: prev: {
              hasPkgs = builtins.hasAttr "nixpkgs-lib" closure-lib.caisson.dependencies;
            };
          }
        )).overlay
          { }
          { };
      expected = {
        hasPkgs = true;
      };
    };

    "test: the built overlay is normalized to imports and overlay" = {
      expr = builtins.attrNames (caisson.mkLibOverlay ({ ... }: { overlay = final: prev: { }; }));
      expected = [
        "imports"
        "overlay"
      ];
    };

    "test: closure args can be ignored with an open pattern" = {
      expr = (caisson.mkLibOverlay ({ ... }: { overlay = final: prev: { foo = "bar"; }; })).overlay {
        final = "fake";
      } { prev = "fake"; };
      expected = {
        foo = "bar";
      };
    };

    "test: closure provides a recursive mkLibOverlay" = {
      expr =
        (caisson.mkLibOverlay (
          { mkLibOverlay, ... }:
          {
            overlay = final: prev: { hasMkLibOverlay = builtins.isFunction mkLibOverlay; };
          }
        )).overlay
          { }
          { };
      expected = {
        hasMkLibOverlay = true;
      };
    };

    "test: throws when the body is a bare overlay function" = {
      expr = builtins.tryEval (
        # a body of `final: prev:` without the { overlay } wrapper is an error
        builtins.attrNames (caisson.mkLibOverlay ({ ... }: final: prev: { foo = "bar"; }))
      );
      expected = {
        success = false;
        value = false;
      };
    };

    "test: throws on a bare attrset" = {
      expr = builtins.tryEval ((caisson.mkLibOverlay { foo = "bar"; }).overlay { } { });
      expected = {
        success = false;
        value = false;
      };
    };

    "test: throws on an integer" = {
      expr = builtins.tryEval ((caisson.mkLibOverlay 42) { } { });
      expected = {
        success = false;
        value = false;
      };
    };
  };

  structuredOverlay = {
    "test: structured overlay is applied correctly" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              test = mkLibOverlay (
                { ... }:
                {
                  overlay = final: prev: { structuredVal = "ok"; };
                  imports = [ ];
                }
              );
            };
          };
        in
        myLib.structuredVal or "missing";
      expected = "ok";
    };

    "test: imports are applied before main overlay" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              test = mkLibOverlay (
                { ... }:
                {
                  overlay = final: prev: {
                    sawImport = prev.fromImport or "missing";
                  };
                  imports = [
                    (mkLibOverlay ({ ... }: { overlay = final: prev: { fromImport = "set"; }; }))
                  ];
                }
              );
            };
          };
        in
        myLib.sawImport;
      expected = "set";
    };

    "test: prev.namespace is populated when main overlay runs" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              test = mkLibOverlay (
                { ... }:
                {
                  overlay = final: prev: {
                    myNs = (prev.myNs or { }) // {
                      fromMain = true;
                    };
                  };
                  imports = [
                    (mkLibOverlay (
                      { ... }:
                      {
                        overlay = final: prev: {
                          myNs = {
                            fromImport = true;
                          };
                        };
                      }
                    ))
                  ];
                }
              );
            };
          };
        in
        myLib.myNs;
      expected = {
        fromImport = true;
        fromMain = true;
      };
    };

    "test: nested structured imports" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              test = mkLibOverlay (
                { ... }:
                {
                  overlay = final: prev: {
                    sawDeep = prev.deepVal or "missing";
                  };
                  imports = [
                    (mkLibOverlay (
                      { ... }:
                      {
                        overlay = final: prev: {
                          sawDeeper = prev.deeperVal or "missing";
                        };
                        imports = [
                          (mkLibOverlay ({ ... }: { overlay = final: prev: { deeperVal = "deep"; }; }))
                        ];
                      }
                    ))
                    (mkLibOverlay ({ ... }: { overlay = final: prev: { deepVal = "shallow"; }; }))
                  ];
                }
              );
            };
          };
        in
        {
          sawDeep = myLib.sawDeep;
          sawDeeper = myLib.sawDeeper;
        };
      expected = {
        sawDeep = "shallow";
        sawDeeper = "deep";
      };
    };
  };

  registries = {
    # The registries under `lib.caisson` are read from the manifest of
    # the library, and a lib overlay that writes a registry attribute
    # into the library adds nothing to them.
    # A group of the registry of configurations that names the class of
    # an integration rather than the integration is refused, with the
    # directory it should move to, whether the configurations are read
    # from the registry or found by name by a top configuration.
    "test: configurations registered under a class name are refused with the integration directory" = {
      expr =
        (mkTestLib {
          name = "class-keyed";
          configs = testLib: {
            flake.class-keyed = testLib.caisson.flake-parts.mkModule ({ ... }: { ... }: { });
          };
        }).caisson.configs;
      expectedError = {
        type = "ThrownError";
        msg = "`configs/flake` names the class `flake` rather than an integration; move it to `configs/flake-parts`";
      };
    };

    "test: a top configuration refuses configurations registered under a class name" = {
      expr =
        (mkTestLib {
          name = "class-keyed";
          configs = testLib: {
            flake.class-keyed = testLib.caisson.flake-parts.mkModule ({ ... }: { ... }: { });
          };
        }).caisson.flake-parts.mkTopConfiguration
          { };
      expectedError = {
        type = "ThrownError";
        msg = "move it to `configs/flake-parts`";
      };
    };

    "test: configurations registered under a name that is no integration are refused" = {
      expr =
        (mkTestLib {
          configs = testLib: {
            not-an-integration.probe = testLib.caisson.structural.mkModule ({ ... }: { ... }: { });
          };
        }).caisson.configs;
      expectedError = {
        type = "ThrownError";
        msg = "`configs/not-an-integration` names no integration of this library";
      };
    };

    # A group that names no integration is listed with its entries,
    # and only reading one of its entries is refused, so the
    # configurations of the other groups are read beside it.
    "test: configurations beside a group that names no integration are read" = {
      expr =
        let
          configs =
            (mkTestLib {
              configs = testLib: {
                not-an-integration.probe = testLib.caisson.structural.mkModule ({ ... }: { ... }: { });
                structural.probe = testLib.caisson.structural.mkModule ({ ... }: { ... }: { });
              };
            }).caisson.configs;
        in
        {
          groups = builtins.mapAttrs (_: builtins.attrNames) configs;
          inherit (configs.structural.probe) key;
          refused = (builtins.tryEval configs.not-an-integration.probe).success;
        };
      expected = {
        groups = {
          not-an-integration = [ "probe" ];
          structural = [ "probe" ];
        };
        key = "configs.structural.probe@";
        refused = false;
      };
    };

    "test: configurations registered under integration names are taken" = {
      expr = builtins.attrNames (
        (mkTestLib {
          configs = testLib: {
            flake-parts.probe = testLib.caisson.flake-parts.mkModule ({ ... }: { ... }: { });
            structural.probe = testLib.caisson.structural.mkModule ({ ... }: { ... }: { });
          };
        }).caisson.configs
      );
      expected = [
        "flake-parts"
        "structural"
      ];
    };

    "test: the registries are read from the manifest" = {
      expr =
        let
          myLib = mkTestLib {
            modules = testLib: {
              nixos.local = testLib.caisson.mkModule "nixos" ({ ... }: { config.local = true; });
            };
            libOverlays = _lib: {
              writer = mkLibOverlay (
                { mkModule, ... }:
                {
                  imports = [ ];
                  overlay = _final: prev: {
                    caisson-core = prev.caisson-core // {
                      modules.nixos.written = mkModule "nixos" ({ ... }: { });
                    };
                  };
                }
              );
            };
          };
        in
        {
          modules = builtins.attrNames myLib.caisson.modules.nixos;
          # Each module is the module of the manifest's registry, in a
          # module keyed by the name the project that registered it
          # gives it and that project, inside a module keyed by its
          # registry key and that project, here a composition with no
          # name.
          fromManifest =
            builtins.mapAttrs (
              _: builtins.mapAttrs (_: module: builtins.head (builtins.head module.imports).imports)
            ) myLib.caisson.modules == myLib.caisson-core.libManifest.modules
            && myLib.caisson.modules.nixos.local.key == "modules.nixos.local@"
            &&
              (builtins.head myLib.caisson.modules.nixos.local.imports).key == "registered.modules.nixos.local@";
          libOverlays =
            builtins.attrNames myLib.caisson.libOverlays
            == builtins.attrNames myLib.caisson-core.libManifest.libOverlays;
        };
      expected = {
        modules = [ "local" ];
        fromManifest = true;
        libOverlays = true;
      };
    };

    # A project `counter-project` registers `counter`, a module given
    # as a value, with no key. A composition that lists the project
    # reads the entry as `counter-project/counter`, and the library of
    # the project reads it as `counter`. Evaluating a module list that
    # selects the entry from both registries imports the module a single
    # time, so the list it appends to has a single element. The registry keys of the two reads
    # stay as each registry names the entry.
    "test: an entry read from the registry of a composition and from the library of its project is imported once" =
      {
        expr =
          let
            counter =
              { lib, ... }:
              {
                options.counted = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                };
                config.counted = [ "counter" ];
              };
            projectLib = caisson.mkLib {
              dependencies = mockDependencies;
              name = "counter-project";
              modules = _lib: { generic.counter = counter; };
            };
            consumerLib = caisson.mkLib {
              dependencies = mockDependencies;
              name = "consumer";
              projects = _dependencies: {
                counter-project.modules.generic.counter = counter;
              };
            };
            fromConsumer = consumerLib.caisson.modules.generic."counter-project/counter";
            fromProject = projectLib.caisson.modules.generic.counter;
          in
          {
            counted =
              (lib.evalModules {
                modules = [
                  fromConsumer
                  fromProject
                ];
              }).config.counted;
            keys = [
              fromConsumer.key
              fromProject.key
            ];
          };
        expected = {
          counted = [ "counter" ];
          keys = [
            "modules.generic.counter-project/counter@counter-project"
            "modules.generic.counter@counter-project"
          ];
        };
      };

    # Each integration of caisson has the module that declares its
    # `caisson.children.<integration>` option. The evaluation result of a configuration
    # holds configurations of the integrations whose modules the
    # configuration imports: the names under `caisson.children`.
    "test: an integration has the module that declares its configurations" = {
      expr = {
        key = lib.caisson.nixos.childrenModule.key;
        declared = lib.caisson.integrations.integrationsIn {
          caisson = {
            children.nixos = { };
            exported.nixos = { };
            exportNote.nixos = { };
            exports.configurations = { };
          };
        };
      };
      expected = {
        key = "caisson-children:nixos";
        declared = [ "nixos" ];
      };
    };

    # The parent of a home-manager configuration is the nearest NixOS
    # or nix-darwin configuration above it: of the nearest ancestor of
    # each integration, the ancestor with the most ancestors.
    "test: nearestOf finds the nearest ancestor of the given integrations" = {
      expr =
        let
          outer = {
            name = "outer";
            ancestors = [ "lib" ];
          };
          inner = {
            name = "inner";
            ancestors = [
              "lib"
              "outer"
            ];
          };
          nearestOf = lib.caisson.integrations.nearestOf [
            "nixos"
            "nix-darwin"
          ];
        in
        {
          nearer =
            (nearestOf {
              nearest = {
                nixos = outer;
                nix-darwin = inner;
              };
            }).name;
          nearerFirst =
            (nearestOf {
              nearest = {
                nixos = inner;
                nix-darwin = outer;
              };
            }).name;
          one = (nearestOf { nearest.nix-darwin = outer; }).name;
          other = nearestOf { nearest.structural = inner; };
        };
      expected = {
        nearer = "inner";
        nearerFirst = "inner";
        one = "outer";
        other = null;
      };
    };

    # caisson's `darwin-parent` home-manager module gives no home
    # directory when the nix-darwin configuration above the home-manager
    # configuration declares no account for its user, and reading
    # `home.homeDirectory` fails with a message that opens with the name
    # of the module. The module is evaluated with the options it sets
    # and a manifest whose nearest nix-darwin configuration declares no
    # account.
    "test: the darwin-parent home-manager module names itself where it gives no home directory" = {
      expr =
        let
          darwin = {
            type = "nix-darwin";
            ancestors = [ ];
            value.config = {
              users.users = { };
              nix.enable = false;
            };
          };
          moduleLib = lib // {
            caisson = lib.caisson // {
              evalManifest.nearest.nix-darwin = darwin;
            };
          };
          option = type: default: lib.mkOption { inherit type default; };
          evaluated = lib.evalModules {
            specialArgs.lib = moduleLib;
            modules = [
              (import (inputs.parent.outPath + "/modules/homeManager/darwin-parent") { })
              {
                options = {
                  home.username = option lib.types.str "alice";
                  home.homeDirectory = lib.mkOption { type = lib.types.str; };
                  home.uid = option (lib.types.nullOr lib.types.int) null;
                  home.packages = option (lib.types.listOf lib.types.raw) [ ];
                  programs.home-manager.enable = option lib.types.bool false;
                  programs.home-manager.package = option lib.types.raw null;
                  submoduleSupport.enable = option lib.types.bool false;
                  nix.enable = option lib.types.bool true;
                  nix.package = option lib.types.raw null;
                };
              }
            ];
          };
        in
        evaluated.config.home.homeDirectory;
      expectedError = {
        type = "ThrownError";
        msg = "caisson's `darwin-parent` home-manager module: the home-manager configuration of `alice` is nested in a nix-darwin configuration that declares no account";
      };
    };

    # The `caisson-disko-layout` NixOS module refuses a layout whose
    # devices produce NixOS settings under a key it does not copy, with
    # a message that opens with the name of the module. The module is
    # called with a manifest whose nearest caisson-disko configuration
    # produces `networking`.
    "test: the caisson-disko-layout NixOS module names itself where it refuses a layout" = {
      expr =
        let
          moduleLib = lib // {
            caisson-core = lib.caisson-core // {
              evalManifest.nearest.caisson-disko = {
                name = "probe";
                outputs.nixosConfig.networking.hostId = "00000000";
              };
            };
          };
        in
        ((import (inputs.parent.outPath + "/modules/nixos/caisson-disko-layout") { }) {
          lib = moduleLib;
        }).fileSystems;
      expectedError = {
        type = "ThrownError";
        msg = "caisson's `caisson-disko-layout` NixOS module: the disk layout[[:space:]]+`probe` produces NixOS settings under[[:space:]]+networking, which the module does not copy";
      };
    };

    # An entry belongs to the configuration whose exports hold it, as a
    # reader of the configurations of an integration, when no
    # configuration of that integration is between the entry and that
    # configuration on the path of the entry. Systems and the configurations of other
    # integrations on the path do not count. The last segment is the
    # entry itself.
    "test: belongsHere stops at the nearest configuration of its integration" = {
      expr =
        let
          segment = type: name: { inherit type name; };
          entry = path: { inherit path; };
          belongs = lib.caisson.integrations.belongsHere "nixos";
        in
        {
          direct = belongs (entry [
            (segment "system" "x86_64-linux")
            (segment "nixos" "node")
          ]);
          insideALayout = belongs (entry [
            (segment "structural" "rack")
            (segment "caisson-disko" "nas-1")
            (segment "system" "x86_64-linux")
            (segment "nixos" "nas-1")
          ]);
          insideANode = belongs (entry [
            (segment "system" "x86_64-linux")
            (segment "nixos" "node")
            (segment "system" "x86_64-linux")
            (segment "nixos" "image")
          ]);
        };
      expected = {
        direct = true;
        insideALayout = true;
        insideANode = false;
      };
    };
  };

  mkLib = {
    # A library that no mkLib built carries no lib manifest:
    # `lib.caisson.dependencies` and `lib.caisson.root` are null there.
    "test: lib.caisson.dependencies and lib.caisson.root are null in a library that no mkLib built" = {
      expr =
        let
          framework = (import (inputs.parent.outPath + "/lib-overlays/framework") { }).overlay;
          bare = lib.fix (
            final:
            {
              caisson-core = lib.caisson-core // {
                libManifest = null;
              };
            }
            // framework final { }
          );
        in
        {
          inherit (bare.caisson) dependencies root;
        };
      expected = {
        dependencies = null;
        root = null;
      };
    };

    "test: bootstraps correctly" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              test = mkLibOverlay (
                { ... }:
                {
                  overlay = final: prev: {
                    composedVal = "ok";
                  };
                }
              );
            };
          };
        in
        myLib.composedVal or "missing";
      expected = "ok";
    };

    "test: multiple overlays compose via prev" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              first = mkLibOverlay ({ ... }: { overlay = final: prev: { fromFirst = "a"; }; });
              second = mkLibOverlay (
                { ... }: { overlay = final: prev: { fromSecond = prev.fromFirst or "missing"; }; }
              );
            };
          };
        in
        myLib.fromSecond;
      expected = "a";
    };

    "test: overlay accesses final for fixpoint" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              first = mkLibOverlay (
                { ... }: { overlay = final: prev: { fromFirst = final.fromSecond or "missing"; }; }
              );
              second = mkLibOverlay ({ ... }: { overlay = final: prev: { fromSecond = "b"; }; });
            };
          };
        in
        myLib.fromFirst;
      expected = "b";
    };

    "test: libOverlayImports filters overlays" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              kept = mkLibOverlay ({ ... }: { overlay = final: prev: { keptVal = "yes"; }; });
              dropped = mkLibOverlay ({ ... }: { overlay = final: prev: { droppedVal = "no"; }; });
            };
            libOverlayImports = lib: [ lib.caisson-core.libManifest.libOverlays.kept ];
          };
        in
        {
          kept = myLib.keptVal or "missing";
          dropped = myLib ? droppedVal;
        };
      expected = {
        kept = "yes";
        dropped = false;
      };
    };

    "test: no local overlays produces valid lib" = {
      expr =
        let
          myLib = mkTestLib { };
        in
        builtins.hasAttr "caisson" myLib;
      expected = true;
    };

    "test: modules function receives final lib with caisson namespace" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            modules = callbackLib: {
              flake = {
                inspect = callbackLib.caisson.flake-parts.mkModule (
                  { ... }:
                  {
                    flake.inspect = {
                      hasNamespace = callbackLib ? caisson;
                      hasMkModule = builtins.isFunction callbackLib.caisson-core.mkModule;
                      hasMkFlakeModule = builtins.isFunction callbackLib.caisson.flake-parts.mkModule;
                      hasMkLibOverlay = builtins.isFunction callbackLib.caisson-core.mkLibOverlay;
                      hasImportApply = builtins.isFunction callbackLib.caisson-core.importApply;
                    };
                  }
                );
              };
            };
          };
          outputs = myLib.caisson.flake-parts.mkTopConfiguration {
            configModule = myLib.caisson.flake-parts.mkModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
              }
            );
            moduleImports = lib: [ lib.caisson.modules.flake.inspect ];
          };
        in
        outputs.inspect;
      expected = {
        hasNamespace = true;
        hasMkModule = true;
        hasMkFlakeModule = true;
        hasMkLibOverlay = true;
        hasImportApply = true;
      };
    };

    "test: modules function lib has applied local lib overlays" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            libOverlays = _lib: {
              provider = mkLibOverlay (
                { ... }:
                {
                  overlay = _final: _prev: {
                    fromCallbackOverlay = "overlay-visible";
                  };
                }
              );
            };
            modules = callbackLib: {
              flake = {
                inspect = callbackLib.caisson.flake-parts.mkModule (
                  { ... }:
                  {
                    flake.callbackSawOverlay = callbackLib.fromCallbackOverlay or "missing";
                  }
                );
              };
            };
          };
          outputs = myLib.caisson.flake-parts.mkTopConfiguration {
            configModule = myLib.caisson.flake-parts.mkModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
              }
            );
            moduleImports = lib: [ lib.caisson.modules.flake.inspect ];
          };
        in
        outputs.callbackSawOverlay;
      expected = "overlay-visible";
    };

    "test: modules function lib and returned lib share fixpoint values" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            libOverlays = _lib: {
              marker = mkLibOverlay (
                { ... }:
                {
                  overlay = _final: _prev: {
                    identityMarker = "same-fixpoint";
                  };
                }
              );
            };
            modules = callbackLib: {
              flake = {
                inspect = callbackLib.caisson.flake-parts.mkModule (
                  { ... }:
                  { lib, ... }:
                  {
                    flake.fixpoint = {
                      callbackMarker = callbackLib.identityMarker or "missing";
                      runtimeMarker = lib.identityMarker or "missing";
                    };
                  }
                );
              };
            };
          };
          outputs = myLib.caisson.flake-parts.mkTopConfiguration {
            configModule = myLib.caisson.flake-parts.mkModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
              }
            );
            moduleImports = lib: [ lib.caisson.modules.flake.inspect ];
          };
        in
        outputs.fixpoint;
      expected = {
        callbackMarker = "same-fixpoint";
        runtimeMarker = "same-fixpoint";
      };
    };

    # A package entry with no project is refused by the function that
    # places it, and the message names that function.
    "test: packagesOutput refuses an entry with no project and names itself" = {
      expr = lib.caisson.nixpkgs.packagesOutput [
        {
          attrPath = [ "local" ];
          project = null;
          package = null;
          file = null;
        }
      ] { };
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.nixpkgs\\.packagesOutput: the package `local` names\\s+no project";
      };
    };

    # The package overlay registry on mkLib (`pkgOverlays`) is the only
    # route for package overlays: the flake-parts option that once held
    # them is not declared, so setting it is the module system's
    # undeclared-option error.
    "test: caisson.nixpkgs.overlays.all is not an option" = {
      expr =
        let
          outputs = lib.caisson.flake-parts.mkTopConfiguration {
            configModule = mkFlakePartsModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
                caisson.nixpkgs.overlays.all.legacy =
                  _namespace: _final: _prev:
                  { };
              }
            );
            moduleImports = lib: [ lib.caisson.modules.flake.nixpkgs ];
          };
        in
        builtins.deepSeq (builtins.attrNames outputs) true;
      expectedError = {
        type = "ThrownError";
        msg = "The option `caisson\\.nixpkgs\\.overlays' does not exist";
      };
    };

    # A package config evaluates over `config.nix` of nixpkgs, which
    # takes an undeclared name as a free-form config value. A
    # definition under `caisson` that no option declares is refused
    # with the module system's error and its suggestion, for one
    # misspelled option and for two. The package config reads
    # `config.nix` of the nixpkgs of the unit test flake and builds no
    # package set.
    "test: a misspelled caisson.nixpkgs option in a package config is refused with a suggestion" = {
      expr = (packageConfigWith { caisson.nixpkgs.extraOverlay = [ ]; }).systems;
      expectedError = {
        type = "ThrownError";
        msg = "The option `caisson\\.nixpkgs\\.extraOverlay' does not exist\\.(.|\n)*Did you mean `caisson\\.nixpkgs\\.extraOverlays'";
      };
    };

    "test: two misspelled caisson.nixpkgs options in a package config are refused" = {
      expr =
        (packageConfigWith {
          caisson.nixpkgs.extraOverlay = [ ];
          caisson.nixpkgs.system = [ "x86_64-linux" ];
        }).systems;
      expectedError = {
        type = "ThrownError";
        msg = "The option `caisson\\.nixpkgs\\.(extraOverlay|system)' does not exist";
      };
    };

    "test: a package config keeps the free-form names of nixpkgs config" = {
      expr =
        let
          probe = packageConfigWith {
            allowUnfree = true;
            unitFreeForm = "kept";
          };
        in
        {
          inherit (probe) systems;
          inherit (probe.config) allowUnfree unitFreeForm;
        };
      expected = {
        systems = [ "x86_64-linux" ];
        allowUnfree = true;
        unitFreeForm = "kept";
      };
    };

    # `pkgs/top-level/default.nix` of the nixpkgs source builds the
    # package sets of a package config, so the systems it supports are
    # those of the source. The stub source builds a set for
    # x86_64-darwin and refuses aarch64-darwin, and the stdenv stages it
    # boots run on the composed lib.
    "test: the nixpkgs source decides which systems a package config builds a set for" = {
      expr = (stubSourcePkgSets.children.nixpkgs.x86_64-darwin).value;
      expected = {
        system = "x86_64-darwin";
        stageLibIsComposed = true;
        stdenvLibIsComposed = true;
      };
    };

    # The history of the library ends with the registrations of its
    # package configs. A package config is declared before them, so it
    # holds the events of the library that come before them.
    "test: a package config holds the history of the library it is declared under" = {
      expr =
        let
          libManifest =
            (mkTestLib {
              dependencies = mockDependencies // {
                nixpkgs = ./nixpkgs-stub;
              };
              systems = [ "x86_64-darwin" ];
              libOverlays = _lib: {
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
              pkgSets = lib: { default = lib.caisson.nixpkgs.mkConfiguration { }; };
            }).caisson-core.libManifest;
          eventsOf = builtins.map (event: "${event.operation} ${event.key}");
          libEvents = eventsOf libManifest.history;
          configEvents = eventsOf (libManifest.pkgSets.default.history or [ ]);
        in
        {
          recordsEvents = configEvents != [ ];
          isLibPrefix = configEvents == lib.take (builtins.length configEvents) libEvents;
          after = lib.drop (builtins.length configEvents) libEvents;
        };
      expected = {
        recordsEvents = true;
        isLibPrefix = true;
        after = [ "registry pkgSets.default" ];
      };
    };

    "test: a system the nixpkgs source refuses is refused with its error" = {
      expr = (stubSourcePkgSets.children.nixpkgs.aarch64-darwin).value.system;
      expectedError = {
        type = "ThrownError";
        msg = "The stub nixpkgs does not support aarch64-darwin\\.";
      };
    };

    # A package config builds its default selection itself, and
    # `excludedDefaultModuleImports` removes registered modules from it,
    # matched by registry key. Excluding a module the default does not
    # hold is no error.
    "test: a package config leaves an excluded module out of its default selection" = {
      expr =
        let
          pkgSets =
            (mkTestLib {
              dependencies = mockDependencies // {
                inherit (inputs) nixpkgs;
              };
              systems = [ "x86_64-linux" ];
              libOverlays = _lib: {
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
              modules = lib: {
                nixpkgsConfig = {
                  default = lib.caisson.nixpkgs.mkModule ({ ... }: { allowUnfree = true; });
                  spare = lib.caisson.nixpkgs.mkModule ({ ... }: { allowBroken = true; });
                };
              };
              pkgSets = lib: {
                kept = lib.caisson.nixpkgs.mkConfiguration { configModule = { }; };
                excluded = lib.caisson.nixpkgs.mkConfiguration {
                  configModule = { };
                  excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixpkgsConfig.default ];
                };
                absent = lib.caisson.nixpkgs.mkConfiguration {
                  configModule = { };
                  excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixpkgsConfig.spare ];
                };
              };
            }).caisson-core.libManifest.pkgSets;
          unfree = name: pkgSets.${name}.config.allowUnfree;
        in
        {
          kept = unfree "kept";
          excluded = unfree "excluded";
          absent = unfree "absent";
        };
      expected = {
        kept = true;
        excluded = false;
        absent = true;
      };
    };

    # A package config makes its selection as every integration does
    # (`moduleImportsOf`), with the same refusals. An exclusion with no
    # registry key is refused whether `moduleImports` is given or not.
    "test: a package config refuses an inline module among its exclusions" = {
      expr = packageConfigUnfree { excludedDefaultModuleImports = _lib: [ { } ]; };
      expectedError = {
        type = "ThrownError";
        msg = "The exclusions from the default selection of the nixpkgsConfig class hold a module with no\\s+registry key, given in `excludedDefaultModuleImports`, in `[^`]*` at line number [0-9]+\\.";
      };
    };

    "test: a package config refuses an inline module among its exclusions beside moduleImports" = {
      expr = packageConfigUnfree {
        moduleImports = lib: [ lib.caisson.modules.nixpkgsConfig.default ];
        excludedDefaultModuleImports = _lib: [ { } ];
      };
      expectedError = {
        type = "ThrownError";
        msg = "The exclusions from the default selection of the nixpkgsConfig class hold a module with no\\s+registry key, given in `excludedDefaultModuleImports`, in `[^`]*` at line number [0-9]+\\.";
      };
    };

    "test: a package config refuses a registered module of another class in moduleImports" = {
      expr = packageConfigUnfree { moduleImports = lib: [ lib.caisson.modules.structural.site ]; };
      expectedError = {
        type = "ThrownError";
        msg = "the package config `probe`, in `[^`]*` at line number [0-9]+: `moduleImports` selects the registered module `modules\\.structural\\.site`,\\s+a module of the class `structural`, and the selection takes modules of the class `nixpkgsConfig`\\.";
      };
    };

    "test: a package config refuses a registered module of another class in extraModuleImports" = {
      expr = packageConfigUnfree { extraModuleImports = lib: [ lib.caisson.modules.structural.site ]; };
      expectedError = {
        type = "ThrownError";
        msg = "the package config `probe`, in `[^`]*` at line number [0-9]+: `extraModuleImports` selects the registered module `modules\\.structural\\.site`,\\s+a module of the class `structural`, and the selection takes modules of the class `nixpkgsConfig`\\.";
      };
    };

    "test: a package config refuses a moduleImports that returns no list" = {
      expr = packageConfigUnfree { moduleImports = _lib: 3; };
      expectedError = {
        type = "ThrownError";
        msg = "the package config `probe`, in `[^`]*` at line number [0-9]+: `moduleImports` is a function that receives the lib of the\\s+configuration and returns a list of registered modules, `moduleImports = lib: \\[ lib\\.caisson\\.modules\\.nixpkgsConfig\\.<name> \\];`,\\s+but it returned an int\\.";
      };
    };

    "test: a package config refuses a moduleImports given as a list" = {
      expr = packageConfigUnfree { moduleImports = [ ]; };
      expectedError = {
        type = "ThrownError";
        msg = "the package config `probe`, in `[^`]*` at line number [0-9]+: `moduleImports` is a function that receives the lib of the\\s+configuration and returns a list of registered modules, `moduleImports = lib: \\[ lib\\.caisson\\.modules\\.nixpkgsConfig\\.<name> \\];`,\\s+but got a list\\.";
      };
    };

    "test: a package config refuses an excludedDefaultModuleImports that returns no list" = {
      expr = packageConfigUnfree { excludedDefaultModuleImports = _lib: 3; };
      expectedError = {
        type = "ThrownError";
        msg = "the package config `probe`, in `[^`]*` at line number [0-9]+: `excludedDefaultModuleImports` is a function that receives the lib of the\\s+configuration and returns a list of registered modules, `excludedDefaultModuleImports = lib: \\[ lib\\.caisson\\.modules\\.nixpkgsConfig\\.<name> \\];`,\\s+but it returned an int\\.";
      };
    };

    "test: a package config adds extraModuleImports to its default selection" = {
      expr = packageConfigUnfree {
        excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixpkgsConfig.default ];
        extraModuleImports = lib: [ lib.caisson.modules.nixpkgsConfig.default ];
      };
      expected = true;
    };

    # A package config records no declaration, so its entry point
    # refuses the tag arguments, as Nix refuses any argument the
    # pattern does not name.
    "test: a package config refuses tags" = {
      expr =
        (mkTestLib {
          dependencies = mockDependencies // {
            nixpkgs = ./nixpkgs-stub;
          };
          libOverlays = _lib: {
            nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
          };
        }).caisson.nixpkgs.mkConfiguration
          {
            configModule = { };
            tags = [ "web" ];
          };
      expectedError = unexpectedArgument "mkConfiguration" "tags";
    };

    "test: the nixpkgs WithEcosystemArgs entry point takes ecosystemArgs = null as omitted" = {
      expr =
        let
          pkgSets =
            (mkTestLib {
              dependencies = mockDependencies // {
                nixpkgs = ./nixpkgs-stub;
              };
              systems = [ "x86_64-darwin" ];
              libOverlays = _lib: {
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
              pkgSets = lib: {
                omitted = lib.caisson.nixpkgs.mkConfigurationWithEcosystemArgs { configModule = { }; };
                explicitNull = lib.caisson.nixpkgs.mkConfigurationWithEcosystemArgs {
                  configModule = { };
                  ecosystemArgs = null;
                };
              };
            }).caisson-core.libManifest.pkgSets;
          valueOf = name: pkgSets.${name}.children.nixpkgs.x86_64-darwin.value;
        in
        valueOf "explicitNull" == valueOf "omitted";
      expected = true;
    };

    # `ecosystemArgs.config` replaces the config the config module
    # evaluates, and is evaluated as nixpkgs evaluates its `config`
    # argument, so the set gets the options `config.nix` declares.
    "test: a package config evaluates the config of its ecosystemArgs" = {
      expr =
        let
          set =
            (mkTestLib {
              dependencies = mockDependencies // {
                inherit (inputs) nixpkgs;
              };
              systems = [ "x86_64-linux" ];
              libOverlays = _lib: {
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
              pkgSets = lib: {
                probe = lib.caisson.nixpkgs.mkConfigurationWithEcosystemArgs {
                  configModule = { };
                  ecosystemArgs.config.allowUnfree = true;
                };
              };
            }).caisson-core.libManifest.pkgSets.probe.children.nixpkgs.x86_64-linux;
        in
        {
          allowUnfree = set.value.config.allowUnfree;
          contentAddressedByDefault = set.value.config.contentAddressedByDefault;
          inherit (set) replacedArgs;
        };
      expected = {
        allowUnfree = true;
        contentAddressedByDefault = false;
        replacedArgs = [ "config" ];
      };
    };

    # The config manifest's `config` is the config passed to nixpkgs,
    # so with `ecosystemArgs.config` it is that config, evaluated.
    "test: a package config records the config of its ecosystemArgs in its manifest" = {
      expr =
        let
          config =
            (mkTestLib {
              dependencies = mockDependencies // {
                inherit (inputs) nixpkgs;
              };
              systems = [ "x86_64-linux" ];
              libOverlays = _lib: {
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
              pkgSets = lib: {
                probe = lib.caisson.nixpkgs.mkConfigurationWithEcosystemArgs {
                  configModule = { };
                  ecosystemArgs.config.allowUnfree = true;
                };
              };
            }).caisson-core.libManifest.pkgSets.probe.config;
        in
        {
          inherit (config) allowUnfree contentAddressedByDefault;
        };
      expected = {
        allowUnfree = true;
        contentAddressedByDefault = false;
      };
    };

    # `ecosystemArgs.overlays` replaces the package overlays the config
    # selects, so the manifests record none, and the set manifest
    # records the replaced argument.
    "test: a package config whose ecosystemArgs replaces overlays records no package overlays" = {
      expr =
        let
          config =
            (mkTestLib {
              dependencies = mockDependencies // {
                nixpkgs = ./nixpkgs-stub;
              };
              systems = [ "x86_64-linux" ];
              libOverlays = _lib: {
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
              pkgOverlays = lib: {
                default = lib.caisson-core.mkPkgOverlay ({ ... }: { overlay = _final: _prev: { }; });
              };
              pkgSets = lib: {
                probe = lib.caisson.nixpkgs.mkConfigurationWithEcosystemArgs {
                  configModule = { };
                  ecosystemArgs.overlays = [ ];
                };
              };
            }).caisson-core.libManifest.pkgSets.probe;
          set = config.children.nixpkgs.x86_64-linux;
        in
        {
          inherit (config) pkgOverlays;
          inherit (set) entries replacedArgs;
        };
      expected = {
        pkgOverlays = [ ];
        entries = [ ];
        replacedArgs = [ "overlays" ];
      };
    };

    # A selection that returns null and a `defaultEcosystemSrc` entry
    # that is null give no source, and the next place is used. The
    # manifest records the place that supplied the source.
    "test: a null ecosystem source selection uses the next place and records it" = {
      expr =
        let
          configuration =
            (mkTestLib {
              dependencies = mockDependencies // {
                nixpkgs = ./nixpkgs-stub;
              };
              systems = [ "x86_64-darwin" ];
              libOverlays = _lib: {
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
              pkgSets = lib: {
                nullSelection = lib.caisson.nixpkgs.mkConfiguration {
                  configModule = { };
                  ecosystemSrc = _dependencies: null;
                };
              };
            }).caisson-core.libManifest.pkgSets.nullSelection;
        in
        {
          inherit (configuration.ecosystems.nixpkgs) from source;
          inherit (configuration.children.nixpkgs.x86_64-darwin.value) system;
        };
      expected = {
        from = "dependencies";
        source = "nixpkgs";
        system = "x86_64-darwin";
      };
    };

    "test: a null defaultEcosystemSrc entry uses the pinned dependency" = {
      expr =
        let
          composition = mkTestLib {
            dependencies = mockDependencies // {
              nixpkgs = ./nixpkgs-stub;
            };
            defaultEcosystemSrc = dependencies: {
              inherit (dependencies) nixpkgs-lib;
              nixpkgs = null;
            };
            systems = [ "x86_64-darwin" ];
            libOverlays = _lib: {
              nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
            };
            pkgSets = lib: { default = lib.caisson.nixpkgs.mkConfiguration { configModule = { }; }; };
          };
          configuration = composition.caisson-core.libManifest.pkgSets.default;
        in
        {
          inherit (configuration.ecosystems.nixpkgs) from source;
          inherit (configuration.children.nixpkgs.x86_64-darwin.value) system;
          ecosystemSrc = composition.caisson-core.ecosystemSrc "nixpkgs" == ./nixpkgs-stub;
        };
      expected = {
        from = "dependencies";
        source = "nixpkgs";
        system = "x86_64-darwin";
        ecosystemSrc = true;
      };
    };

    # The account names the dependency that `resolveEcosystemSrc`
    # resolves, for each place a null selection or a null default
    # falls through to.
    "test: the ecosystem account names the dependency a null selection resolves to" = {
      expr =
        let
          ecosystem = {
            name = "probe";
            context = "probe";
            holds = [ ];
          };
          dependencies = {
            probe.outPath = ./nixpkgs-stub;
            chosen.outPath = ./home-manager-stub;
          };
          resolvedName =
            args:
            let
              account = caisson.integrations.ecosystemAccountOf ecosystem args;
              resolved = caisson.integrations.resolveEcosystemSrc ecosystem args;
            in
            {
              inherit (account) from source;
              matches = resolved.outPath == dependencies.${account.source}.outPath;
            };
        in
        {
          nullSelection = resolvedName {
            explicit = _dependencies: null;
            manifest = { inherit dependencies; };
          };
          nullDefault = resolvedName {
            explicit = _dependencies: null;
            manifest = {
              inherit dependencies;
              defaultEcosystemSrc.probe = null;
            };
          };
          defaultAfterNullSelection = resolvedName {
            explicit = _dependencies: null;
            manifest = {
              inherit dependencies;
              defaultEcosystemSrc.probe = dependencies.chosen;
              defaultEcosystemSrcNames.probe = "chosen";
            };
          };
        };
      expected = {
        nullSelection = {
          from = "dependencies";
          source = "probe";
          matches = true;
        };
        nullDefault = {
          from = "dependencies";
          source = "probe";
          matches = true;
        };
        defaultAfterNullSelection = {
          from = "defaultEcosystemSrc";
          source = "chosen";
          matches = true;
        };
      };
    };

    "test: an ecosystem source that every place gives as null is refused" = {
      expr =
        (mkTestLib {
          defaultEcosystemSrc = dependencies: {
            inherit (dependencies) nixpkgs-lib;
            nixpkgs = null;
          };
          systems = [ "x86_64-darwin" ];
          libOverlays = _lib: {
            nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
          };
          pkgSets = lib: {
            nullSelection = lib.caisson.nixpkgs.mkConfiguration {
              configModule = { };
              ecosystemSrc = _dependencies: null;
            };
          };
        }).caisson-core.libManifest.pkgSets.nullSelection.children.nixpkgs.x86_64-darwin.value.system;
      expectedError = {
        type = "ThrownError";
        msg = "the package config `nullSelection` has no `nixpkgs` ecosystem source";
      };
    };

    # A package config other than `default` that is given no
    # `configModule`, and whose name nothing is registered under, is
    # refused as a package config.
    "test: a package config given no configModule and registered under no name is refused as a package config" =
      {
        expr = packageConfigUnfree { configModule = null; };
        expectedError = {
          type = "ThrownError";
          msg = "caisson: the package config `probe` is given no `configModule`, and[[:space:]]+no configuration is registered under its name, at configs/nixpkgs/probe";
        };
      };

    # A relative string is not a source tree. Its refusal fails only
    # the configuration whose source it is: the outputs of the top
    # configuration that do not read that configuration evaluate.
    "test: an ecosystem source that is not a source tree fails only its configuration" = {
      expr =
        let
          top = (mkTestLib { systems = [ "x86_64-linux" ]; }).caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.flake-parts.inner = lib.caisson.flake-parts.mkConfiguration {
                  ecosystemSrc = _dependencies: "not-a-source";
                  configModule = {
                    systems = [ "x86_64-linux" ];
                  };
                };
              };
          };
        in
        {
          modules = builtins.isList (builtins.attrNames top.modules);
          registries = top.checks.x86_64-linux ? registries;
          inner = (builtins.tryEval top.caisson.manifest.children.flake-parts.inner.value).success;
        };
      expected = {
        modules = true;
        registries = true;
        inner = false;
      };
    };

    "test: modules.flake attrset receives working modules in flake-parts.mkTopConfiguration" = {
      expr =
        let
          myLib = mkTestLib {
            modules = _lib: {
              flake =
                let
                  testMod = mkModule "flake" (
                    { ... }:
                    { config, ... }:
                    {
                      options = { };
                    }
                  );
                in
                {
                  test = testMod;
                };
            };
          };
        in
        builtins.hasAttr "caisson" myLib;
      expected = true;
    };

    "test: modules registered via lib aliases work in flake-parts.mkTopConfiguration" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            modules = callbackLib: {
              flake = {
                fromAlias = callbackLib.caisson.flake-parts.mkModule (
                  { ... }:
                  {
                    flake.fromAlias = true;
                  }
                );
              };
            };
          };
          outputs = myLib.caisson.flake-parts.mkTopConfiguration {
            configModule = myLib.caisson.flake-parts.mkModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
              }
            );
            moduleImports = lib: [ lib.caisson.modules.flake.fromAlias ];
          };
        in
        outputs.fromAlias or false;
      expected = true;
    };

    "test: libOverlays registered via lib aliases work" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            libOverlays = _lib: {
              fromAlias = lib.caisson-core.mkLibOverlay (
                { ... }:
                {
                  overlay = _final: _prev: {
                    overlayViaAlias = true;
                  };
                }
              );
            };
          };
        in
        myLib.overlayViaAlias or false;
      expected = true;
    };

    "test: function-valued libOverlays receives the core lib" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            libOverlays = coreLib: {
              fromFunction = coreLib.caisson-core.mkLibOverlay (
                { ... }:
                {
                  overlay = _final: _prev: {
                    overlayViaFunctionArg = true;
                  };
                }
              );
            };
          };
        in
        myLib.overlayViaFunctionArg or false;
      expected = true;
    };

    "test: function-valued modules receives final composed lib" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            libOverlays = coreLib: {
              marker = coreLib.caisson-core.mkLibOverlay (
                { ... }:
                {
                  overlay = _final: _prev: {
                    functionModulesMarker = "present";
                  };
                }
              );
            };
            modules = runtimeLib: {
              flake = {
                inspect = runtimeLib.caisson.flake-parts.mkModule (
                  { ... }:
                  { lib, ... }:
                  {
                    flake.functionModules = {
                      callbackLib = runtimeLib.functionModulesMarker or "missing";
                      moduleLib = lib.functionModulesMarker or "missing";
                    };
                  }
                );
              };
            };
          };
          outputs = myLib.caisson.flake-parts.mkTopConfiguration {
            configModule = myLib.caisson.flake-parts.mkModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
              }
            );
            moduleImports = lib: [ lib.caisson.modules.flake.inspect ];
          };
        in
        outputs.functionModules;
      expected = {
        callbackLib = "present";
        moduleLib = "present";
      };
    };

    "test: the builder composes the library of nixpkgs that it calls" = {
      # The functions every integration is written from call functions
      # of the library of nixpkgs through the composed library, so
      # composing them alone composes that library, from the
      # `nixpkgs-lib` of the dependencies, and `positionAt` evaluates.
      expr =
        let
          myLib = lib.caisson-core.mkLib {
            dependencies = { inherit (mockDependencies) nixpkgs-lib; };
            libOverlayImports = coreLib: [ coreLib.caisson-core.libManifest.libOverlays.integrations ];
            libOverlays = coreLib: {
              integrations = coreLib.caisson-core.mkLibOverlay (
                inputs.parent.outPath + "/lib-overlays/integrations"
              );
            };
          };
        in
        {
          builder = myLib.caisson.integrations ? mkModuleConfiguration;
          upstream = myLib ? evalModules;
          composed = builtins.filter (key: builtins.match "caisson-core/.*" key == null) (
            builtins.map (entry: entry.key) myLib.caisson-core.libManifest.entries
          );
          position = myLib.caisson.integrations.positionAt "${builtins.storeDir}/0000-source/sub/a.nix" 3;
        };
      expected = {
        builder = true;
        upstream = true;
        composed = [
          "nixpkgs-lib"
          "framework"
          "integrations"
        ];
        position = {
          project = null;
          file = "sub/a.nix";
          line = 3;
        };
      };
    };

    "test: lib.caisson.mkLib hands every function argument the framework names" = {
      # `libOverlays` and `libOverlayImports` receive a library that
      # holds caisson-core alone; `modules` receives the next stage.
      # Each finds the names of the framework under `lib.caisson`,
      # reading the registry from the manifest of the same library,
      # and the composed library has them too.
      expr =
        let
          seen = stage: given: {
            ${stage} =
              given.caisson ? mkLib
              && builtins.isFunction given.caisson.mkModules
              &&
                builtins.attrNames given.caisson.libOverlays
                == builtins.attrNames given.caisson-core.libManifest.libOverlays;
          };
          myLib = lib.caisson.mkLib {
            dependencies = mockDependencies;
            projects = _dependencies: { };
            libOverlayImports = given: [
              given.caisson-core.libManifest.libOverlays.probe
              given.caisson-core.libManifest.libOverlays.integrations
            ];
            libOverlays = given: {
              probe = given.caisson.mkLibOverlay (
                { ... }:
                {
                  overlay = _final: _prev: seen "libOverlays" given;
                }
              );
              integrations = given.caisson.mkLibOverlay (inputs.parent.outPath + "/lib-overlays/integrations");
            };
            extraLibOverlayImports = given: [
              {
                imports = [ ];
                overlay = _final: _prev: seen "extraLibOverlayImports" given;
              }
            ];
            modules = given: {
              generic.probe = given.caisson.mkModule "generic" (
                { ... }:
                {
                  config = seen "modules" given;
                }
              );
            };
          };
        in
        {
          inherit (myLib) libOverlays extraLibOverlayImports;
          # The registered module is inside the two modules that key it.
          modules =
            (builtins.head (builtins.head myLib.caisson.modules.generic.probe.imports).imports).config.modules;
          composed =
            builtins.attrNames myLib.caisson.libOverlays
            == builtins.attrNames myLib.caisson-core.libManifest.libOverlays
            && myLib.caisson.libOverlays ? probe;
          malformed =
            (builtins.tryEval (
              lib.caisson.mkLib {
                dependencies = mockDependencies;
                projects = _dependencies: { };
                modules = 42;
              }
            )).success;
        };
      expected = {
        libOverlays = true;
        extraLibOverlayImports = true;
        modules = true;
        composed = true;
        malformed = false;
      };
    };

    "test: a registration named nixpkgs-lib replaces the nixpkgs-lib entry" = {
      # The upstream lib is the entry of the `nixpkgs-lib` integration,
      # imported by the key `nixpkgs-lib`; a registration under that
      # name replaces it for every overlay that imports it, the
      # integrations of caisson included.
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            libOverlays = _lib: {
              nixpkgs-lib = mkLibOverlay (
                { ... }:
                {
                  overlay = _final: prev: prev // lib // { customBaseMarker = "from-base"; };
                }
              );
              test = mkLibOverlay (
                { mkLibOverlay, ... }:
                {
                  imports = [
                    (mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs-lib") // { key = "nixpkgs-lib"; })
                  ];
                  overlay = final: prev: {
                    sawBase = final.customBaseMarker or "missing";
                  };
                }
              );
            };
          };
        in
        myLib.sawBase;
      expected = "from-base";
    };
  };

  libOverlaysComposedThroughMkLib = {
    "test: a library with no registered lib overlays holds the caisson namespace" = {
      expr =
        let
          myLib = mkTestLib { };
        in
        builtins.hasAttr "caisson" myLib && builtins.isAttrs myLib.caisson;
      expected = true;
    };

    "test: overlays applied in order (later sees earlier via prev)" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              aFirst = mkLibOverlay ({ ... }: { overlay = final: prev: { orderA = "first"; }; });
              bSecond = mkLibOverlay (
                { ... }: { overlay = final: prev: { orderB = prev.orderA or "missing"; }; }
              );
            };
          };
        in
        myLib.orderB;
      expected = "first";
    };

    "test: fixpoint via final across overlays" = {
      expr =
        let
          myLib = mkTestLib {
            libOverlays = _lib: {
              aProvider = mkLibOverlay (
                { ... }:
                {
                  overlay = final: prev: {
                    resolved = final.provided or "missing";
                  };
                }
              );
              bProvider = mkLibOverlay ({ ... }: { overlay = final: prev: { provided = "here"; }; });
            };
          };
        in
        myLib.resolved;
      expected = "here";
    };
  };

  flake-parts-mkConfiguration = {
    # The entry point is a pattern function with no `...`: an argument
    # the pattern does not name is Nix's function-argument error,
    # raised before the composition is entered. `tryEval` cannot catch
    # it, so each refusal is an expected error.
    "test: refuses inputs (they belong to mkLib)" = {
      expr = lib.caisson.flake-parts.mkTopConfiguration {
        inputs = { };
        configModule = { };
      };
      expectedError = unexpectedArgument "mkConfiguration" "inputs";
    };

    "test: refuses modules, which configModule and moduleImports give" = {
      expr = lib.caisson.flake-parts.mkTopConfiguration {
        modules = [ ];
        configModule = { };
      };
      expectedError = unexpectedArgument "mkConfiguration" "modules";
    };

    "test: refuses evaluator arguments outside the WithEcosystemArgs variant" = {
      expr = lib.caisson.flake-parts.mkTopConfiguration {
        configModule = { };
        ecosystemArgs = { };
      };
      expectedError = unexpectedArgument "mkConfiguration" "ecosystemArgs";
    };

    "test: filteredArgs strips reserved keys" = {
      # The composed mkFlake call is built from named arguments; this
      # checks the removeAttrs idiom in isolation.
      expr =
        let
          args = {
            configModule = "should-be-removed";
            modules = "should-be-removed";
            moduleImports = "should-be-removed";
            systems = [ "x86_64-linux" ];
            customKey = "should-survive";
          };
          filteredArgs = builtins.removeAttrs args [
            "configModule"
            "modules"
            "moduleImports"
          ];
        in
        {
          hasConfigModule = filteredArgs ? configModule;
          hasModules = filteredArgs ? modules;
          hasModuleImports = filteredArgs ? moduleImports;
          hasSystems = filteredArgs ? systems;
          hasCustomKey = filteredArgs ? customKey;
        };
      expected = {
        hasConfigModule = false;
        hasModules = false;
        hasModuleImports = false;
        hasSystems = true;
        hasCustomKey = true;
      };
    };

    "test: ecosystemArgs special arguments join those caisson supplies" = {
      expr =
        let
          selection = lib.caisson.integrations;
          args.ecosystemArgs = {
            specialArgs.userArg = "hello";
            class = "other";
          };
        in
        {
          special = selection.ecosystemSpecialArgsOf { context = "probe"; } { lib = "composed-lib"; } args;
          beside = selection.ecosystemArgsBeside { } args;
          none = selection.ecosystemSpecialArgsOf { context = "probe"; } { lib = "composed-lib"; } { };
          noneBeside = selection.ecosystemArgsBeside { } { ecosystemArgs = null; };
        };
      expected = {
        special = {
          value = {
            lib = "composed-lib";
            userArg = "hello";
          };
          modules = [ ];
        };
        beside.class = "other";
        none = {
          value.lib = "composed-lib";
          modules = [ ];
        };
        noneBeside = { };
      };
    };

    # A refused name is left out of the special arguments, and a
    # module that refuses the configuration is added, so the
    # configuration is evaluated and its values fail.
    "test: ecosystemArgs special arguments that name one caisson supplies keep its value" = {
      expr =
        (lib.caisson.integrations.ecosystemSpecialArgsOf { context = "probe"; } { lib = "composed-lib"; } {
          ecosystemArgs.specialArgs.lib = "other";
        }).value;
      expected.lib = "composed-lib";
    };

    "test: ecosystemArgs special arguments may not name one caisson supplies" = {
      expr =
        let
          special =
            lib.caisson.integrations.ecosystemSpecialArgsOf { context = "probe"; } { lib = "composed-lib"; }
              {
                ecosystemArgs.specialArgs.lib = "other";
              };
        in
        lib.caisson.integrations.raiseRefusal (builtins.head special.modules);
      expectedError = {
        type = "ThrownError";
        msg = "probe: `ecosystemArgs.specialArgs` names `lib`, which caisson supplies";
      };
    };

    # An `ecosystemArgs` that is not an attribute set adds nothing to
    # the evaluator's call, and `ecosystemSpecialArgsOf` refuses it.
    "test: ecosystemArgs that is not an attribute set is left out of the evaluator's call" = {
      expr = {
        beside = lib.caisson.integrations.ecosystemArgsBeside { } { ecosystemArgs = [ ]; };
        special =
          (lib.caisson.integrations.ecosystemSpecialArgsOf { context = "probe"; } { lib = "composed-lib"; } {
            ecosystemArgs.specialArgs = [ ];
          }).value;
      };
      expected = {
        beside = { };
        special.lib = "composed-lib";
      };
    };

    "test: the framework module and the default default are selected by name" = {
      # Every entry named `core`, the local entry and the `<project>/core`
      # of a consumed project, is the framework module of the class;
      # every entry named `default` is the default default, what
      # moduleImports selects when omitted. The library lists `dep`.
      expr =
        let
          selection =
            (caisson.mkLib {
              dependencies = mockDependencies;
              projects = _dependencies: { dep.modules = { }; };
            }).caisson.integrations;
          registry = {
            core = "c";
            default = "d";
            "dep/core" = "dc";
            "dep/default" = "dd";
            "dep/other" = "do";
            not-default = "n";
            other = "o";
          };
        in
        {
          cores = selection.coreModules registry;
          defaults = selection.defaultModuleImports registry;
        };
      expected = {
        cores = [
          "c"
          "dc"
        ];
        defaults = [
          "d"
          "dd"
        ];
      };
    };

    "test: moduleImports can filter modules" = {
      expr =
        let
          moduleImports = lib: [ lib.caisson.modules.flake.a ];
          localLib.caisson.modules.flake = {
            a = "mod-a";
            b = "mod-b";
          };
          selected = moduleImports localLib;
        in
        {
          hasA = builtins.elem "mod-a" selected;
          hasB = builtins.elem "mod-b" selected;
        };
      expected = {
        hasA = true;
        hasB = false;
      };
    };

    "test: modules attrset registers flake modules via mkModule" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;

            modules = _lib: {
              testClass = {
                test = mkModule "test-class" ({ ... }: { config, ... }: { });
              };
              flake = {
                fromModules = mkModule "flake" (
                  { ... }:
                  { config, ... }:
                  {
                    flake.fromModules = true;
                  }
                );
              };
            };
          };

          outputs = myLib.caisson.flake-parts.mkTopConfiguration {
            configModule = myLib.caisson.flake-parts.mkModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
              }
            );
            moduleImports = lib: [ lib.caisson.modules.flake.fromModules ];
          };
        in
        outputs.fromModules or false;
      expected = true;
    };

    "test: modules attrset alone can register flake modules" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;

            modules = _lib: {
              flake = {
                fromModulesOnly = mkModule "flake" (
                  { ... }:
                  { config, ... }:
                  {
                    flake.fromModulesOnly = true;
                  }
                );
              };
            };
          };

          outputs = myLib.caisson.flake-parts.mkTopConfiguration {
            configModule = myLib.caisson.flake-parts.mkModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
              }
            );
            moduleImports = lib: [ lib.caisson.modules.flake.fromModulesOnly ];
          };
        in
        outputs.fromModulesOnly or false;
      expected = true;
    };

    "test: flake-parts.mkTopConfiguration works when modules.flake is absent" = {
      expr =
        let
          myLib = caisson.mkLib {
            dependencies = mockDependencies;
            modules = _lib: {
              testClass = {
                only = mkModule "test-class" ({ ... }: { });
              };
            };
          };
          outputs = myLib.caisson.flake-parts.mkTopConfiguration {
            configModule = myLib.caisson.flake-parts.mkModule (
              { ... }:
              {
                systems = [ "x86_64-linux" ];
              }
            );
          };
        in
        outputs ? checks;
      expected = true;
    };

    # A structural top configuration returns the registry parts of
    # `caisson.exports`. A flake-parts top configuration keeps the flake
    # outputs in their upstream shapes and has every one of those parts
    # in its manifest, in its `lib` output and its `caisson.manifest`
    # output. It also publishes the modules that
    # `caisson.flakeOutputs.modules` selects in its `modules` output.
    # A flake-parts top configuration that imports the `flake` module
    # `caisson/nixpkgs` also publishes the package overlays in its
    # `overlays` output.
    "test: a structural top configuration returns the registry exports and a flake-parts top configuration has them in its manifest" =
      {
        expr =
          let
            myLib = mkTestLib { systems = [ "x86_64-linux" ]; };
            parts = [
              "evalDataDirs"
              "libOverlays"
              "modules"
              "pkgOverlays"
              "sourceDirs"
            ];
            structural = myLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = { };
            };
            flake = myLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                systems = [ "x86_64-linux" ];
              };
            };
            held = set: builtins.filter (name: set ? ${name}) parts;
          in
          {
            structural = held structural;
            flake = held flake;
            libManifest = held flake.lib.caisson-core.evalManifest.outputs.exports;
            outputManifest = held flake.caisson.manifest.outputs.exports;
          };
        expected = {
          structural = [
            "evalDataDirs"
            "libOverlays"
            "modules"
            "pkgOverlays"
            "sourceDirs"
          ];
          flake = [ "modules" ];
          libManifest = [
            "evalDataDirs"
            "libOverlays"
            "modules"
            "pkgOverlays"
            "sourceDirs"
          ];
          outputManifest = [
            "evalDataDirs"
            "libOverlays"
            "modules"
            "pkgOverlays"
            "sourceDirs"
          ];
        };
      };
  };

  errorPaths = {
    # Only terranix adds `pkgsArgumentModule`; nixidy gives its modules
    # the package set as a special argument. The doc comment of
    # `pkgsArgumentModule` says which integration adds it, and how
    # nixidy gives its modules the package set.
    "test: the pkgsArgumentModule doc comment says terranix adds it and nixidy passes pkgs" = {
      expr =
        let
          source = builtins.readFile (inputs.parent.outPath + "/lib-overlays/integrations/pkg-sets.nix");
          count = pattern: (builtins.length (builtins.split pattern source) - 1) / 2;
        in
        {
          terranix = count "The terranix integration[[:space:]]+adds it";
          nixidy = count "The nixidy integration gives its modules that set as the special[[:space:]]+argument `pkgs`";
        };
      expected = {
        terranix = 1;
        nixidy = 1;
      };
    };

    # A resource with no NixOS configuration is refused with a message
    # that says it declares none.
    "test: nixosConfigurationOf refuses a resource with no NixOS configuration" = {
      expr = lib.caisson.caisson-nixops4-resource.nixosConfigurationOf {
        context = "probe";
        resource = "web";
        declared = { };
      };
      expectedError = {
        type = "ThrownError";
        msg = "probe: the resource .web. declares no NixOS configuration";
      };
    };

    "test: callConsumerFlake names an input whose follows paths form a cycle" = {
      expr = (lib.caisson.callConsumerFlake { path = ./fixtures/follows-cycle; }).value;
      expectedError = {
        type = "ThrownError";
        msg = "input `second` of .* follows\\s+`first`, and the follows paths of `first`, `second` form a cycle";
      };
    };

    "test: callConsumerFlake names an input whose follows path reaches no input" = {
      expr =
        (lib.caisson.callConsumerFlake {
          path = ./fixtures/follows-unresolved;
          pool.dependency = { };
        }).value;
      expectedError = {
        type = "ThrownError";
        msg = "input `nested` of .* is declared\\s+as `follows = \"dependency/absent\"` but could not be resolved";
      };
    };

    "test: callConsumerFlake names an input from a formal argument of outputs that the pool lacks" = {
      expr =
        (lib.caisson.callConsumerFlake {
          path = ./fixtures/formal-inputs;
          pool.declared.text = "declared";
        }).value;
      expectedError = {
        type = "ThrownError";
        msg = "input `formal` of .* is declared\\s+as an input but could not be resolved";
      };
    };

    "test: mkLibOverlay with null throws" = {
      expr = builtins.tryEval ((caisson.mkLibOverlay null) { } { });
      expected = {
        success = false;
        value = false;
      };
    };

    "test: mkModule with null throws" = {
      # null is not a function taking the closure attrset; plain values must
      # be imported/registered directly, so mkModule rejects them loudly.
      expr = builtins.tryEval (mkFlakePartsModule null);
      expected = {
        success = false;
        value = false;
      };
    };
  };

  mirror = {
    # `lib.caisson` holds every name of `lib.caisson-core`, in the
    # flake's library, in a library a module evaluation runs on, and in
    # a package set's library. The manifests under `lib.caisson` are
    # that library's manifests: the configuration's evaluation manifest
    # and the package set's manifest.
    "test: lib.caisson mirrors every name of lib.caisson-core" = {
      expr =
        let
          mirrorOf = given: {
            missing = builtins.filter (name: !(given.caisson ? ${name})) (
              builtins.attrNames given.caisson-core
            );
            manifests = builtins.all (name: given.caisson.${name} == given.caisson-core.${name}) [
              "evalManifest"
              "pkgsManifest"
              "libManifest"
            ];
          };
          composition = mkTestLib {
            dependencies = mockDependencies // {
              inherit (inputs) nixpkgs;
            };
            name = "mirror";
            systems = [ "x86_64-linux" ];
            libOverlays = _lib: {
              nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
            };
            pkgSets = lib: { probe = lib.caisson.nixpkgs.mkConfiguration { configModule = { }; }; };
          };
          evaluation = composition.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                options.mirror = lib.mkOption { type = lib.types.raw; };
                config.mirror = mirrorOf lib // {
                  name = lib.caisson.evalManifest.type;
                };
              };
          };
          setLib = composition.caisson-core.libManifest.pkgSets.probe.children.nixpkgs.x86_64-linux.value.lib;
        in
        {
          library = mirrorOf lib;
          evaluation = evaluation.caisson.manifest.value.config.mirror;
          packageSet = mirrorOf setLib // {
            name = setLib.caisson.pkgsManifest.name;
          };
        };
      expected = {
        library = {
          missing = [ ];
          manifests = true;
        };
        evaluation = {
          missing = [ ];
          manifests = true;
          name = "structural";
        };
        packageSet = {
          missing = [ ];
          manifests = true;
          name = "x86_64-linux";
        };
      };
    };

    # caisson adds names under `lib.caisson` alone. The names of
    # `lib.caisson-core` in a library that composes caisson are the
    # names of `lib.caisson-core` in a library that composes
    # caisson-core alone.
    "test: caisson adds no name to lib.caisson-core" = {
      expr =
        let
          coreAlone = lib.caisson-core.mkLib { dependencies = { }; };
        in
        builtins.filter (name: !(coreAlone.caisson-core ? ${name})) (builtins.attrNames lib.caisson-core);
      expected = [ ];
    };
  };

  types = {
    "test: libOverlay type accepts a built overlay" = {
      expr = lib.caisson.types.libOverlay.check (mkLibOverlay ({ ... }: { overlay = final: prev: { }; }));
      expected = true;
    };

    "test: libOverlay type accepts nested imports" = {
      expr = lib.caisson.types.libOverlay.check {
        imports = [
          {
            imports = [ ];
            overlay = final: prev: { };
          }
        ];
        overlay = final: prev: { };
      };
      expected = true;
    };

    "test: libOverlay type rejects a bare overlay function" = {
      expr = lib.caisson.types.libOverlay.check (final: prev: { });
      expected = false;
    };

    "test: libOverlay type rejects a malformed import" = {
      expr = lib.caisson.types.libOverlay.check {
        imports = [ (final: prev: { }) ];
        overlay = final: prev: { };
      };
      expected = false;
    };

    # Two lib overlays that import each other: a cycle of keys, which
    # caisson-core composes.
    "test: libOverlay type accepts imports that form a cycle of keys" = {
      expr = lib.caisson.types.libOverlay.check cyclicLibOverlays.a;
      expected = true;
    };

    # Each step builds the entry it imports again, as `mkLibOverlay`
    # does when two files import each other, so the entries differ and
    # only their keys repeat.
    "test: libOverlay type accepts imports that build a cycle of keys again at each step" = {
      expr =
        let
          entryNamed = name: other: {
            key = name;
            imports = [ (entryNamed other name) ];
            overlay = final: prev: { };
          };
        in
        lib.caisson.types.libOverlay.check (entryNamed "a" "b");
      expected = true;
    };

    "test: libOverlay type rejects a malformed import inside a cycle of keys" = {
      expr =
        let
          a = {
            key = "a";
            imports = [ b ];
            overlay = final: prev: { };
          };
          b = {
            key = "b";
            imports = [
              a
              {
                key = "c";
                overlay = { };
              }
            ];
            overlay = final: prev: { };
          };
        in
        lib.caisson.types.libOverlay.check a;
      expected = false;
    };

    # Each entry imports the next two, built again at each step. The
    # check reads each key once, so it reads 202 entries here, where
    # reading every path through the imports would read more than 2^100.
    "test: libOverlay type reads an import that many entries share once" = {
      expr =
        let
          entry = index: {
            key = "e${builtins.toString index}";
            imports =
              if index >= 200 then
                [ ]
              else
                [
                  (entry (index + 1))
                  (entry (index + 2))
                ];
            overlay = final: prev: { };
          };
        in
        lib.caisson.types.libOverlay.check (entry 0);
      expected = true;
    };

    # The exports of a configuration are checked entry by entry, when an
    # entry is read.
    "test: an exported lib overlay whose imports form a cycle of keys is read" = {
      expr =
        builtins.map (imported: imported.key)
          (lib.caisson.types.libOverlays.merge
            [
              "caisson"
              "exports"
              "libOverlays"
            ]
            [
              {
                file = "exports";
                value = cyclicLibOverlays;
              }
            ]
          ).a.imports;
      expected = [ "b" ];
    };

    # An exported data directory is a path or a string that names a
    # store path, which carries store-path context.
    "test: an exported data directory that is a string without store-path context is refused" = {
      expr =
        (lib.caisson.types.dataDirs.merge
          [
            "caisson"
            "exports"
            "sourceDirs"
          ]
          [
            {
              file = "exports";
              value.k.n = "not/a/store/path";
            }
          ]
        ).k.n;
      expectedError = {
        type = "ThrownError";
        msg = "is not a path or a string that names a store path: it is a string without store-path context\\. Make it with the entry constructor, such as `lib\\.caisson\\.mkSourceDir \\./dir`\\.";
      };
    };

    # An exported overlay that is not an overlay is refused with the
    # noun of one entry, what the entry is, and the constructor.
    "test: an exported lib overlay that is an int is refused with its constructor" = {
      expr =
        (lib.caisson.types.libOverlays.merge
          [
            "caisson"
            "exports"
            "libOverlays"
          ]
          [
            {
              file = "exports";
              value.bad = 1;
            }
          ]
        ).bad;
      expectedError = {
        type = "ThrownError";
        msg = "The entry `bad` of `caisson\\.exports\\.libOverlays` is not a library overlay \\(\\{ imports \\? \\[ \\], overlay \\}\\): it is an int\\. Make it with `lib\\.caisson\\.mkLibOverlay \\./dir`\\.";
      };
    };
    "test: an exported lib overlay that is an empty set is refused with its constructor" = {
      expr =
        (lib.caisson.types.libOverlays.merge
          [
            "caisson"
            "exports"
            "libOverlays"
          ]
          [
            {
              file = "exports";
              value.bad = { };
            }
          ]
        ).bad;
      expectedError = {
        type = "ThrownError";
        msg = "The entry `bad` of `caisson\\.exports\\.libOverlays` is not a library overlay \\(\\{ imports \\? \\[ \\], overlay \\}\\): it is an attribute set without a function `overlay`\\. Make it with `lib\\.caisson\\.mkLibOverlay \\./dir`\\.";
      };
    };
    # An exported lib overlay whose import is misshapen is refused with
    # the import, not the entry.
    "test: an exported lib overlay whose import has no overlay is refused with the import" = {
      expr =
        (lib.caisson.types.libOverlays.merge
          [
            "caisson"
            "exports"
            "libOverlays"
          ]
          [
            {
              file = "exports";
              value.a = {
                key = "a";
                imports = [ { key = "b"; } ];
                overlay = _: _: { };
              };
            }
          ]
        ).a;
      expectedError = {
        type = "ThrownError";
        msg = "The entry `a` of `caisson\\.exports\\.libOverlays` imports `b`, which is not a library overlay \\(\\{ imports \\? \\[ \\], overlay \\}\\): it is an attribute set without a function `overlay`\\. Make it with `lib\\.caisson\\.mkLibOverlay \\./dir`\\.";
      };
    };
    "test: an exported lib overlay whose imports is not a list is refused with what it is" = {
      expr =
        (lib.caisson.types.libOverlays.merge
          [
            "caisson"
            "exports"
            "libOverlays"
          ]
          [
            {
              file = "exports";
              value.a = {
                key = "a";
                imports = "b";
                overlay = _: _: { };
              };
            }
          ]
        ).a;
      expectedError = {
        type = "ThrownError";
        msg = "The entry `a` of `caisson\\.exports\\.libOverlays` is not a library overlay \\(\\{ imports \\? \\[ \\], overlay \\}\\): it is an attribute set whose `imports` is a string, not a list\\. Make it with `lib\\.caisson\\.mkLibOverlay \\./dir`\\.";
      };
    };
    "test: an exported lib overlay whose nested import is misshapen is refused with its position" = {
      expr =
        (lib.caisson.types.libOverlays.merge
          [
            "caisson"
            "exports"
            "libOverlays"
          ]
          [
            {
              file = "exports";
              value.a = {
                key = "a";
                imports = [
                  {
                    key = "b";
                    overlay = _: _: { };
                    imports = [ 3 ];
                  }
                ];
                overlay = _: _: { };
              };
            }
          ]
        ).a;
      expectedError = {
        type = "ThrownError";
        msg = "The entry `a` of `caisson\\.exports\\.libOverlays` imports the import 0 of `b`, which is not a library overlay \\(\\{ imports \\? \\[ \\], overlay \\}\\): it is an int\\. Make it with `lib\\.caisson\\.mkLibOverlay \\./dir`\\.";
      };
    };
    "test: an exported package overlay that is an int is refused with its constructor" = {
      expr =
        (lib.caisson.types.pkgOverlays.merge
          [
            "caisson"
            "exports"
            "pkgOverlays"
          ]
          [
            {
              file = "exports";
              value.bad = 1;
            }
          ]
        ).bad;
      expectedError = {
        type = "ThrownError";
        msg = "The entry `bad` of `caisson\\.exports\\.pkgOverlays` is not a package overlay \\(\\{ imports \\? \\[ \\], overlay \\}\\): it is an int\\. Make it with `lib\\.caisson\\.mkPkgOverlay \\./dir`\\.";
      };
    };
    "test: an exported package overlay that is an empty set is refused with its constructor" = {
      expr =
        (lib.caisson.types.pkgOverlays.merge
          [
            "caisson"
            "exports"
            "pkgOverlays"
          ]
          [
            {
              file = "exports";
              value.bad = { };
            }
          ]
        ).bad;
      expectedError = {
        type = "ThrownError";
        msg = "The entry `bad` of `caisson\\.exports\\.pkgOverlays` is not a package overlay \\(\\{ imports \\? \\[ \\], overlay \\}\\): it is an attribute set without a function `overlay`\\. Make it with `lib\\.caisson\\.mkPkgOverlay \\./dir`\\.";
      };
    };
    "test: an exported data directory that is a store path string is read" = {
      expr =
        (lib.caisson.types.dataDirs.merge
          [
            "caisson"
            "exports"
            "sourceDirs"
          ]
          [
            {
              file = "exports";
              value.k.n = "${./fixtures/hello-flake}";
            }
          ]
        ).k.n;
      expected = "${./fixtures/hello-flake}";
    };

    # `mkIntegration` generates the types of every integration from its
    # name and its class.
    "test: every integration has a module type and a configuration type" = {
      expr = builtins.listToAttrs (
        builtins.map (name: {
          inherit name;
          value = builtins.attrNames lib.caisson.${name}.types;
        }) integrationNames
      );
      expected = builtins.listToAttrs (
        builtins.map (name: {
          inherit name;
          value = [
            "configuration"
            "module"
          ];
        }) integrationNames
      );
    };

    "test: the types name the class and the integration" = {
      expr = {
        module = lib.caisson.home-manager.types.module.description;
        configuration = lib.caisson.home-manager.types.configuration.description;
      };
      expected = {
        module = "module of the class `homeManager`";
        configuration = "home-manager configuration (what `lib.caisson.home-manager.mkConfiguration` returns)";
      };
    };

    # A configuration of nixos-minimal is a nixos configuration, and
    # its modules are of the class nixos.
    "test: an integration over the class of another has the types of the owner" = {
      expr = builtins.mapAttrs (_: type: type.description) lib.caisson.nixos-minimal.types;
      expected = builtins.mapAttrs (_: type: type.description) lib.caisson.nixos.types;
    };

    # The types an integration adds are added to its module type and
    # its configuration type.
    "test: the nixpkgs integration adds its types beside the module and configuration types" = {
      expr = builtins.attrNames lib.caisson.nixpkgs.types;
      expected = [
        "configuration"
        "module"
        "nixpkgs"
        "nixpkgsOverlay"
      ];
    };

    # An integration's overlay merges its `types` over the `types` an
    # earlier overlay put in its namespace. Each alt integration over
    # the nixos class does too.
    "test: a type an earlier overlay adds to nixos.types or an alt's types stays" = {
      expr =
        let
          composed = mkTestLib {
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              nixos-minimal = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos-minimal");
              microvm = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/microvm");
              extra = mkLibOverlay (
                { ... }:
                {
                  overlay = _final: prev: {
                    caisson = (prev.caisson or { }) // {
                      nixos = (prev.caisson.nixos or { }) // {
                        types.extra = "kept";
                      };
                      nixos-minimal = (prev.caisson.nixos-minimal or { }) // {
                        types.minimalExtra = "kept";
                      };
                      microvm = (prev.caisson.microvm or { }) // {
                        types.microvmExtra = "kept";
                      };
                    };
                  };
                }
              );
            };
            libOverlayImports =
              coreLib:
              let
                registered = coreLib.caisson-core.libManifest.libOverlays;
              in
              [
                registered.extra
                registered.nixos
                registered.nixos-minimal
                registered.microvm
              ];
          };
        in
        {
          nixos = builtins.attrNames composed.caisson.nixos.types;
          nixos-minimal = builtins.attrNames composed.caisson.nixos-minimal.types;
          microvm = builtins.attrNames composed.caisson.microvm.types;
        };
      expected = {
        nixos = [
          "configuration"
          "extra"
          "module"
        ];
        nixos-minimal = [
          "configuration"
          "extra"
          "minimalExtra"
          "module"
        ];
        microvm = [
          "configuration"
          "extra"
          "microvmExtra"
          "module"
        ];
      };
    };

    "test: the module type takes a registered module of its class" = {
      expr = builtins.isAttrs (
        moduleOption lib.caisson.nixos.types.module lib.caisson.modules.nixos.default
      );
      expected = true;
    };

    "test: the module type takes a module that states no class" = {
      expr = builtins.length (moduleOption lib.caisson.nixos.types.module ({ ... }: { })).imports;
      expected = 1;
    };

    # A module registered in the class generic may be imported by a
    # module of any class, so the module type of every class takes it.
    "test: the module type takes a registered module of the class generic" = {
      expr = builtins.isAttrs (
        moduleOption lib.caisson.nixos.types.module lib.caisson.modules.generic.caisson
      );
      expected = true;
    };

    "test: the module type refuses a registered module of another class" = {
      expr = moduleOption lib.caisson.nixos.types.module lib.caisson.modules.homeManager.default;
      expectedError = {
        type = "ThrownError";
        msg = "is a module of[[:space:]]+the class `homeManager`, and the option takes a module of the class `nixos`";
      };
    };

    "test: the module type refuses a module whose _class is another" = {
      expr = moduleOption lib.caisson.nixos.types.module { _class = "darwin"; };
      expectedError = {
        type = "ThrownError";
        msg = "the class `darwin`, and the option takes a module of the class `nixos`";
      };
    };

    "test: the configuration type takes what mkConfiguration returns" = {
      expr = lib.caisson.structural.types.configuration.check (
        lib.caisson.structural.mkConfiguration { moduleImports = _lib: [ ]; }
      );
      expected = true;
    };

    "test: the configuration type refuses a value that is not a configuration" = {
      expr = lib.caisson.structural.types.configuration.check { };
      expected = false;
    };
  };

  mkLibArgumentShapes = {
    # mkLib's registration arguments take exactly one shape: a function
    # (`lib: { ... }`). The checks fire as soon
    # as the returned lib is used.
    "test: mkLib throws when modules is an attrset" = {
      expr = builtins.tryEval (builtins.seq (mkTestLib { modules = { }; }) true);
      expected = {
        success = false;
        value = false;
      };
    };

    "test: mkLib throws when libOverlays is an attrset" = {
      expr = builtins.tryEval (builtins.seq (mkTestLib { libOverlays = { }; }) true);
      expected = {
        success = false;
        value = false;
      };
    };
  };

  ecosystemResolution =
    let
      # A minimal terranix "ecosystem": the adapter only needs
      # lib.terranixConfiguration, so a stub shows which source
      # resolution chose.
      # A terranix source tree whose core records the tree's name,
      # one of `declared`, `explicit` and `input`.
      terranixStub = probe: ./terranix-stub + "/${probe}";
      # The package set of the compositions below: the JSON writer
      # alone, returning a record of what it wrote, with
      # `overrideAttrs` merging the passthru the integration adds.
      writerPkgs = {
        formats.json = _: {
          generate = name: value: {
            inherit name value;
            overrideAttrs = attrs: attrs;
          };
        };
      };
      # Test compositions register caisson's real terranix integration
      # (built from its source file, like the flake-parts
      # registration) alongside the harness's flake-parts
      # registration. A terranix configuration is evaluated per
      # system the composition declares, here a single system, so a top
      # configuration is the evaluation result for that system: what the stub returns.
      mkResolutionLib =
        extra:
        caisson.mkLib (
          {
            dependencies = mockDependencies;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = writerPkgs; };
            libOverlays = _lib: {
              terranix = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/terranix");
            };
          }
          // extra
        );
    in
    {
      "test: a declared ecosystem resolves for an adapter" = {
        expr =
          let
            myLib = mkResolutionLib {
              defaultEcosystemSrc = dependencies: { terranix = terranixStub "declared"; };
            };
          in
          (myLib.caisson.terranix.mkTopConfiguration {
            configModule = { };
          }).passthru.stubbed;
        expected = "declared";
      };

      "test: an explicit ecosystemSrc beats the declaration" = {
        expr =
          let
            myLib = mkResolutionLib {
              defaultEcosystemSrc = dependencies: { terranix = terranixStub "declared"; };
            };
          in
          (myLib.caisson.terranix.mkTopConfiguration {
            ecosystemSrc = dependencies: terranixStub "explicit";
            configModule = { };
          }).passthru.stubbed;
        expected = "explicit";
      };

      # `ecosystemSrc` selects from the dependencies of the flake, so a
      # configuration gives it as a function; a value is refused before
      # resolution runs.
      "test: an ecosystemSrc given as a value is refused" = {
        expr =
          let
            myLib = mkResolutionLib { };
          in
          (myLib.caisson.terranix.mkTopConfiguration {
            ecosystemSrc = {
              outPath = terranixStub "explicit";
            };
            configModule = { };
          }).passthru.stubbed;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.terranix: the `ecosystemSrc` of the terranix top configuration[^.]* is a function of the dependencies passed to mkLib that\\s+returns the source to use, `ecosystemSrc = dependencies: dependencies\\.<name>;`,\\s+but got a set\\.";
        };
      };

      "test: an input with the exact name is the last place resolution looks" = {
        expr =
          let
            myLib = mkResolutionLib {
              dependencies = mockDependencies // {
                terranix = terranixStub "input";
              };
            };
          in
          (myLib.caisson.terranix.mkTopConfiguration {
            configModule = { };
          }).passthru.stubbed;
        expected = "input";
      };

      "test: the declaration beats the exact-name input" = {
        expr =
          let
            myLib = mkResolutionLib {
              dependencies = mockDependencies // {
                terranix = terranixStub "input";
              };
              defaultEcosystemSrc = dependencies: { terranix = terranixStub "declared"; };
            };
          in
          (myLib.caisson.terranix.mkTopConfiguration {
            configModule = { };
          }).passthru.stubbed;
        expected = "declared";
      };

      "test: a full miss throws at the adapter" = {
        expr =
          builtins.tryEval
            ((mkResolutionLib { }).caisson.terranix.mkTopConfiguration {
              configModule = { };
            }).passthru.stubbed;
        expected = {
          success = false;
          value = false;
        };
      };

      "test: declarations join the manifest" = {
        expr =
          let
            myLib = mkResolutionLib {
              defaultEcosystemSrc = dependencies: { terranix = terranixStub "declared"; };
            };
          in
          myLib.caisson-core.libManifest.defaultEcosystemSrc.terranix;
        expected = terranixStub "declared";
      };

      # The flake-parts integration imports the lib.nix of the
      # flake-parts source with the modules of its `modules` and
      # `extras` directories. The library it copies into the composed
      # library has the names of the library that the flake of the same
      # source publishes.
      "test: the flake-parts library has the names the flake-parts flake publishes" = {
        expr = builtins.attrNames (mkTestLib { }).flake-parts;
        expected = builtins.attrNames mockDependencies.flake-parts.lib;
      };

      # A flake-parts configuration imports every module of the
      # flake-parts source that an evaluation by the flake of the same
      # source imports, so no built-in module of flake-parts is left out.
      "test: a flake-parts configuration imports every built-in module of flake-parts" = {
        expr =
          let
            prefix = "${toString mockDependencies.flake-parts.outPath}/";
            keysOf =
              graph:
              builtins.concatMap (
                node: (if lib.hasPrefix prefix node.key then [ node.key ] else [ ]) ++ keysOf node.imports
              ) graph;
            upstreamEvaluation = mockDependencies.flake-parts.lib.evalFlakeModule {
              inputs.self.inputs = { };
            } { };
            top = (mkTestLib { }).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.flake-parts.probe = lib.caisson.flake-parts.mkConfiguration {
                    moduleImports = _lib: [ ];
                    configModule = { };
                  };
                };
            };
            upstream = keysOf upstreamEvaluation.graph;
            composed = keysOf top.caisson.manifest.children.flake-parts.probe.value.graph;
          in
          {
            imported = upstream != [ ];
            missing = builtins.filter (key: !builtins.elem key composed) upstream;
          };
        expected = {
          imported = true;
          missing = [ ];
        };
      };

      # A flake-parts source without the module directories that the
      # integration lists the modules of is refused with the files it
      # lacks.
      "test: a flake-parts source without its module directories is refused" = {
        expr =
          ((mkTestLib { }).caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.flake-parts.probe = lib.caisson.flake-parts.mkConfiguration {
                  ecosystemSrc = _dependencies: ./flake-parts-stub;
                  moduleImports = _lib: [ ];
                  configModule = { };
                };
              };
          }).caisson.manifest.children.flake-parts.probe.outputs.flake;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.flake-parts: the `flake-parts` ecosystem source of the flake-parts configuration `probe` does not hold `modules/flake\\.nix`, `modules/perSystem\\.nix`, `extras/flakeModules\\.nix`, and `extras/modules\\.nix`\\.";
        };
      };
    };

  # terranix's core and nixidy's `mkEnv` evaluate their modules without
  # a class, so caisson checks the class that each module it hands them
  # states. The stand-ins in tests/unit/terranix-stub/evaluating and
  # tests/unit/nixidy-stub.nix evaluate the modules as terranix and
  # nixidy do.
  statedClasses =
    let
      # The JSON writer alone, as `ecosystemResolution` has it.
      writerPkgs = {
        formats.json = _: {
          generate = name: value: {
            inherit name value;
            overrideAttrs = attrs: attrs;
          };
        };
      };
      classLib = caisson.mkLib {
        dependencies = mockDependencies;
        systems = [ "x86_64-linux" ];
        pkgSets = stubPkgSets { default = writerPkgs; };
        libOverlays = _lib: {
          terranix = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/terranix");
          nixidy = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixidy");
        };
      };
      terranixWith =
        configModule:
        classLib.caisson.terranix.mkTopConfiguration {
          ecosystemSrc = _dependencies: ./terranix-stub/evaluating;
          inherit configModule;
        };
    in
    {
      "test: a terranix configuration refuses an inline module of another class" = {
        expr =
          (terranixWith {
            _class = "nixos";
          }).passthru.config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.terranix: the module `the inline module of the terranix top configuration[^`]*` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"terranix\"\\.";
        };
      };

      "test: a nixidy configuration refuses an inline module of another class" = {
        expr =
          builtins.attrNames
            (classLib.caisson.nixidy.mkTopConfiguration {
              ecosystemSrc = _dependencies: import ./nixidy-stub.nix;
              configModule = {
                _class = "nixos";
              };
            }).config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.nixidy: the module `the inline module of the nixidy top configuration[^`]*` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"nixidy\"\\.";
        };
      };

      # A function states its class in the module it returns, which
      # the evaluation calls it for.
      "test: a terranix configuration refuses a function module of another class" = {
        expr =
          (terranixWith (
            { pkgs, ... }:
            {
              _class = "nixos";
            }
          )).passthru.config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.terranix: the module `the inline module of the terranix top configuration[^`]*` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"terranix\"\\.";
        };
      };

      "test: a terranix configuration refuses a path module of another class" = {
        expr = (terranixWith ./fixtures/nixos-class.nix).passthru.config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.terranix: the module `[^`]*/fixtures/nixos-class\\.nix` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"terranix\"\\.";
        };
      };

      "test: a terranix configuration refuses a path of another class that its module imports" = {
        expr =
          (terranixWith {
            imports = [ ./fixtures/nixos-class.nix ];
          }).passthru.config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.terranix: the module `[^`]*/fixtures/nixos-class\\.nix` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"terranix\"\\.";
        };
      };

      # The module system checks the class of a module before it drops
      # the disabled modules, so disabling the path keeps the refusal.
      "test: a terranix configuration refuses a disabled path of another class" = {
        expr =
          (terranixWith {
            imports = [ ./fixtures/nixos-class-set.nix ];
            disabledModules = [ ./fixtures/nixos-class-set.nix ];
          }).passthru.config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.terranix: the module `[^`]*/fixtures/nixos-class-set\\.nix` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"terranix\"\\.";
        };
      };

      "test: a terranix configuration refuses a disabled path that holds a function of another class" = {
        expr =
          (terranixWith {
            imports = [ ./fixtures/nixos-class.nix ];
            disabledModules = [ ./fixtures/nixos-class.nix ];
          }).passthru.config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.terranix: the module `[^`]*/fixtures/nixos-class\\.nix` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"terranix\"\\.";
        };
      };

      # A path of the configuration's class is dropped when disabled.
      "test: a terranix configuration drops a disabled path of its class" = {
        expr =
          (terranixWith {
            imports = [ ./fixtures/terranix-variable.nix ];
            disabledModules = [ ./fixtures/terranix-variable.nix ];
          }).passthru.config.variable or { };
        expected = { };
      };

      "test: a terranix configuration refuses a function of another class that its module imports" = {
        expr =
          (terranixWith {
            imports = [
              (
                { ... }:
                {
                  _class = "nixos";
                }
              )
            ];
          }).passthru.config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.terranix: the module `the inline module of the terranix top configuration[^`]*` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"terranix\"\\.";
        };
      };

      "test: a nixidy configuration refuses a function module of another class" = {
        expr =
          builtins.attrNames
            (classLib.caisson.nixidy.mkTopConfiguration {
              ecosystemSrc = _dependencies: import ./nixidy-stub.nix;
              configModule =
                { ... }:
                {
                  _class = "nixos";
                };
            }).config;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.nixidy: the module `the inline module of the nixidy top configuration[^`]*` \\(class: \"nixos\"\\)\\s+cannot be imported into a configuration of the class \"nixidy\"\\.";
        };
      };

      # The checked function is called with the arguments of the
      # evaluation, `pkgs` among them.
      "test: a terranix configuration takes a function module of its class that takes pkgs" = {
        expr =
          (terranixWith (
            { pkgs, ... }:
            {
              _class = "terranix";
              variable.v.default = builtins.attrNames pkgs.formats;
            }
          )).passthru.config.variable.v;
        expected = {
          default = [ "json" ];
        };
      };

      # A module that states the class of the configuration is taken.
      "test: a terranix configuration takes an inline module of its class" = {
        expr =
          (terranixWith {
            _class = "terranix";
            variable.v.default = null;
          }).passthru.config.variable.v;
        expected = {
          default = null;
        };
      };
    };

  # The nixos and nixos-minimal integrations: the composed library is
  # the library a NixOS evaluation runs on, threaded into the
  # evaluator of each. The ecosystem source is a stand-in nixpkgs
  # source tree with the files the integrations read,
  # `nixos/lib/eval-config.nix`, `nixos/lib/default.nix` and
  # `nixos/modules/module-list.nix`, each with the signature of the
  # file it stands in for and its treatment of `lib`, including the
  # `import ../../lib` default that imports the library of the source
  # tree. That `lib` directory throws, so evaluating a configuration
  # without a library fails where the evaluator imports a library.
  nixosLib =
    let
      nixosStub = ./nixos-stub;
      # mockDependencies with the nixos stub added, under a name a
      # composition's `defaultEcosystemSrc` selects.
      dependenciesWithNixos = mockDependencies // {
        inherit nixosStub;
      };
      nixosEcosystemSrc = dependencies: {
        nixpkgs = dependencies.nixosStub;
        nixos = dependencies.nixosStub;
      };
      # A composition with a module registered in the classes nixos,
      # structural, and generic, and the top configuration `configModule`
      # makes in it. Each module adds its name to the option `notes`,
      # which the nixos module declares.
      classSelectionTop =
        configModule:
        let
          noted = note: { config.notes = [ note ]; };
          classLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "class-selection";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
            modules = lib: {
              nixos.notes = lib.caisson.nixos.mkModule (
                { ... }:
                { lib, ... }:
                {
                  options.notes = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [ ];
                  };
                  config.notes = [ "nixos" ];
                }
              );
              structural.site = lib.caisson.structural.mkModule ({ ... }: noted "structural");
              generic.shared = { ... }: noted "generic";
            };
          };
        in
        classLib.caisson-core.finalizeTop (
          classLib.caisson.structural.mkConfiguration {
            moduleImports = _lib: [ ];
            inherit configModule;
          }
        );
      # The `excluded` account of a nixos configuration under
      # `classSelectionTop` whose default holds `nixos.notes`, and
      # whose exclusions are an inline module, which has no registry
      # key, followed by `nixos.notes`.
      keylessAndKeyedExclusions =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.forChildren.extraDefaultModuleImports.nixos = lib: [ lib.caisson.modules.nixos.notes ];
              caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                excludedDefaultModuleImports = lib: [
                  { }
                  lib.caisson.modules.nixos.notes
                ];
              };
            }
          );
        in
        top.children.system.x86_64-linux.children.nixos.host.moduleImports.excluded;
      mkComposition =
        extraOverlays:
        caisson.mkLib {
          dependencies = dependenciesWithNixos;
          defaultEcosystemSrc = nixosEcosystemSrc;
          # A configuration takes its system and its package set from
          # the composition.
          systems = [ "x86_64-linux" ];
          pkgSets = stubPkgSets {
            default = {
              marker = "the default set";
            };
            other = {
              marker = "the other set";
            };
          };
          libOverlays =
            _lib:
            {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              nixos-minimal = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos-minimal");
              # The marker this composition adds and nothing else
              # does: reading it inside the evaluation shows which
              # library got there.
              marker = mkLibOverlay (
                { ... }:
                {
                  overlay = _final: _prev: {
                    caissonMarker = "from-the-composition";
                  };
                }
              );
            }
            // extraOverlays;
        };
      myLib = mkComposition { };
      # A structural top configuration over `myLib` that declares the
      # NixOS configuration `ok`, and the NixOS configuration `h`, which
      # gives `ecosystemArgs`.
      ecosystemArgsTop =
        ecosystemArgs:
        myLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.ok = lib.caisson.nixos.mkConfiguration { configModule = probeModule; };
              caisson.children.nixos.h = lib.caisson.nixos.mkConfigurationWithEcosystemArgs {
                configModule = probeModule;
                inherit ecosystemArgs;
              };
            };
        };
      # A structural top configuration whose NixOS configuration `good`
      # selects the nixos stub and whose NixOS configuration `bad`
      # selects no source, in a composition that gives the `nixos` key
      # no default and pins no dependency named `nixos`. Each sets
      # `probe` to its name.
      missingSourceTop =
        let
          missLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          nixosConfiguration =
            lib: name: ecosystemSrc:
            lib.caisson.nixos.mkConfiguration {
              inherit ecosystemSrc;
              configModule =
                { lib, ... }:
                {
                  options.probe = lib.mkOption { type = lib.types.str; };
                  config.probe = name;
                };
            };
        in
        missLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.good = nixosConfiguration lib "good" (dependencies: dependencies.nixosStub);
              caisson.children.nixos.bad = nixosConfiguration lib "bad" (_dependencies: null);
            };
        };
      # A registered NixOS configuration that declares and sets
      # `registeredAs` to `value`.
      registeredAs =
        value:
        { ... }:
        { lib, ... }:
        {
          options.registeredAs = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
          };
          config.registeredAs = value;
        };
      # A composition that registers `shared` for nixos and
      # nixos-minimal, `full-only` for nixos alone, and `minimal-only`
      # for nixos-minimal alone.
      registeringLib = caisson.mkLib {
        dependencies = dependenciesWithNixos;
        name = "registering";
        defaultEcosystemSrc = nixosEcosystemSrc;
        systems = [ "x86_64-linux" ];
        pkgSets = stubPkgSets { default = { }; };
        libOverlays = _lib: {
          nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
          nixos-minimal = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos-minimal");
        };
        configs = callbackLib: {
          nixos = {
            shared = callbackLib.caisson.nixos.mkModule (registeredAs "nixos");
            full-only = callbackLib.caisson.nixos.mkModule (registeredAs "nixos");
          };
          nixos-minimal = {
            shared = callbackLib.caisson.nixos.mkModule (registeredAs "nixos-minimal");
            minimal-only = callbackLib.caisson.nixos.mkModule (registeredAs "nixos-minimal");
          };
        };
      };
      # The `registeredAs` of each NixOS configuration that a structural
      # top configuration over `registeringLib` declares with
      # `configurations`.
      registeringTop =
        configurations:
        let
          top = registeringLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos = configurations lib;
              };
          };
        in
        builtins.mapAttrs (_: value: value.config.registeredAs or null) top.nixosConfigurations;
      # A composition that registers configurations that declare a
      # configuration of their integration by a registered name: for
      # nixos and for structural, `loop` declares `loop`, `ping`
      # declares `pong`, `pong` declares `ping`, and `host` declares
      # `host` with a module given as `configModule`.
      selfNestingLib =
        let
          declaring =
            integration: name: configModule:
            { ... }:
            { lib, ... }:
            {
              caisson.children.${integration}.${name} = lib.caisson.${integration}.mkConfiguration (
                if configModule == null then { } else { inherit configModule; }
              );
            };
          registered = mkModule: integration: {
            loop = mkModule (declaring integration "loop" null);
            ping = mkModule (declaring integration "pong" null);
            pong = mkModule (declaring integration "ping" null);
            host = mkModule (declaring integration "host" (registeredAs "given" { }));
          };
        in
        caisson.mkLib {
          dependencies = dependenciesWithNixos;
          name = "self-nesting";
          defaultEcosystemSrc = nixosEcosystemSrc;
          systems = [ "x86_64-linux" ];
          pkgSets = stubPkgSets { default = { }; };
          libOverlays = _lib: {
            nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
          };
          configs = callbackLib: {
            nixos = registered callbackLib.caisson.nixos.mkModule "nixos";
            structural = registered callbackLib.caisson.structural.mkModule "structural";
          };
        };
      # A structural top configuration over `selfNestingLib` with the config
      # module `configModule`.
      selfNestingTop =
        configModule:
        selfNestingLib.caisson-core.finalizeTop (
          selfNestingLib.caisson.structural.mkConfiguration {
            moduleImports = _lib: [ ];
            inherit configModule;
          }
        );
      # The NixOS configuration at `names` beneath `manifest`, each
      # evaluated for x86_64-linux.
      nixosAt =
        manifest: names:
        builtins.foldl' (
          above: name: above.children.system.x86_64-linux.children.nixos.${name}
        ) manifest names;
      # The structural configuration at `names` beneath `manifest`.
      structuralAt =
        manifest: names: builtins.foldl' (above: name: above.children.structural.${name}) manifest names;
      # A composition that registers a home-manager configuration
      # `alice`, beside the nixos integrations, and that entry of its
      # registry of configurations.
      otherClassLib = caisson.mkLib {
        dependencies = dependenciesWithNixos;
        name = "other-class";
        defaultEcosystemSrc = nixosEcosystemSrc;
        systems = [ "x86_64-linux" ];
        pkgSets = stubPkgSets { default = { }; };
        libOverlays = _lib: {
          nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
          nixos-minimal = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos-minimal");
          home-manager = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/home-manager");
        };
        configs = callbackLib: {
          home-manager.alice = callbackLib.caisson.home-manager.mkModule ({ ... }: { ... }: { });
        };
      };
      otherClassEntry = otherClassLib.caisson.configs.home-manager.alice;
      # A composition that registers the terranix integration, with
      # the systems `extra` gives.
      crossingLib =
        extra:
        caisson.mkLib (
          {
            dependencies = mockDependencies;
            libOverlays = _lib: {
              terranix = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/terranix");
            };
          }
          // extra
        );
      # A composition of the structural and terranix integrations
      # through `lib.caisson.mkLib`, with the arguments `extra` gives.
      pkgSetsLib =
        extra:
        lib.caisson.mkLib (
          {
            dependencies = mockDependencies;
            projects = _dependencies: { };
            libOverlayImports =
              given:
              builtins.filter (entry: entry.project != "caisson-core") (
                builtins.attrValues given.caisson-core.libManifest.libOverlays
              );
            libOverlays = given: {
              structural = structuralOverlay;
              terranix = given.caisson.mkLibOverlay (inputs.parent.outPath + "/lib-overlays/terranix");
            };
          }
          // extra
        );
      # The names of the package configs that `mkLib` registers for a
      # composition of the nixpkgs and structural integrations, with the
      # stub nixpkgs source in tests/unit/nixpkgs-stub and one system,
      # and with the arguments `extra` gives.
      packageConfigNames =
        mkLib: extra:
        builtins.attrNames
          (mkLib (
            {
              dependencies = mockDependencies // {
                nixpkgs = ./nixpkgs-stub;
              };
              systems = [ "x86_64-darwin" ];
              projects = _dependencies: { };
              libOverlayImports =
                given:
                builtins.filter (entry: entry.project != "caisson-core") (
                  builtins.attrValues given.caisson-core.libManifest.libOverlays
                );
              libOverlays = _lib: {
                structural = structuralOverlay;
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
            }
            // extra
          )).caisson-core.libManifest.pkgSets;
      # A composition that declares a single system, a stand-in package
      # config, and a NixOS configuration registered under the name
      # `probe`, which records the name and the system of its
      # evaluation result.
      publishingLib = caisson.mkLib {
        dependencies = dependenciesWithNixos;
        name = "publishing";
        defaultEcosystemSrc = nixosEcosystemSrc;
        systems = [ "x86_64-linux" ];
        pkgSets = stubPkgSets { default = { }; };
        libOverlays = _lib: {
          nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
        };
        configs = callbackLib: {
          nixos.probe = callbackLib.caisson.nixos.mkModule (
            { ... }:
            { lib, ... }:
            {
              imports = [ probeModule ];
              seenLib.name = lib.caisson-core.evalManifest.name;
              seenLib.system = lib.caisson-core.evalManifest.system;
            }
          );
        };
      };
      # A configuration module that records what the library the
      # module system handed it contains. It declares the option it
      # sets, the way a NixOS configuration module declares anything
      # the base modules do not, so it reads the same under the
      # minimal evaluator, which takes no base modules.
      probeModule =
        { lib, ... }:
        {
          options.seenLib = lib.mkOption {
            type = lib.types.attrs;
            default = { };
          };
          config.seenLib = {
            # An attribute this composition contributed and nixpkgs
            # does not have: present only if the library the modules
            # run on is the composed library.
            marker = lib.caissonMarker or null;
            # A nixpkgs function, so the composed library is still
            # nixpkgs' library and not a bare marker.
            nixpkgs = lib.isFunction lib.id;
          };
        };
      configuration = myLib.caisson.nixos.mkTopConfiguration {
        configModule = probeModule;
      };
      minimalConfiguration = myLib.caisson.nixos-minimal.mkTopConfiguration {
        configModule = probeModule;
      };
      # A structural top configuration over one system that declares the
      # NixOS configuration `original` and exports what `exported`
      # selects of its NixOS configurations.
      selectorTop =
        exported:
        (caisson.mkLib {
          dependencies = dependenciesWithNixos;
          name = "selector";
          defaultEcosystemSrc = nixosEcosystemSrc;
          systems = [ "x86_64-linux" ];
          libOverlays = _lib: {
            nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
          };
        }).caisson.structural.mkTopConfiguration
          {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.original = lib.caisson.nixos.mkConfiguration {
                  configModule = probeModule;
                };
                caisson.exported.nixos = exported;
              };
          };
      # A structural top configuration over one system that declares the
      # NixOS configuration `original` and the structural configuration
      # `original`, and the selector `module` returns.
      sameNameTop =
        module:
        (caisson.mkLib {
          dependencies = dependenciesWithNixos;
          name = "same-name";
          defaultEcosystemSrc = nixosEcosystemSrc;
          systems = [ "x86_64-linux" ];
          libOverlays = _lib: {
            nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
          };
        }).caisson.structural.mkTopConfiguration
          {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                imports = [ module ];
                caisson.children.nixos.original = lib.caisson.nixos.mkConfiguration {
                  configModule = probeModule;
                };
                caisson.children.structural.original = lib.caisson.structural.mkConfiguration {
                  moduleImports = _lib: [ ];
                  configModule = { };
                };
              };
          };
      # The marker of the set the perSystem of a flake runs on, in a
      # composition with `default` for x86_64-linux alone and `arm` for
      # aarch64-linux alone, or with `swapped`, `default` for
      # aarch64-linux alone and `other` for x86_64-linux alone. The
      # flake is evaluated for x86_64-linux.
      splitSystemsMarker =
        {
          swapped ? false,
          defaultPkgs ? null,
        }:
        let
          x86.x86_64-linux.marker = "the x86 set";
          arm.aarch64-linux.marker = "the arm set";
          composition = caisson.mkLib {
            dependencies = mockDependencies;
            name = "split-systems";
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSetsBySystem (
              if swapped then
                {
                  default = arm;
                  other = x86;
                }
              else
                {
                  default = x86;
                  inherit arm;
                }
            );
          };
        in
        (composition.caisson-core.finalizeTop (
          composition.caisson.flake-parts.mkConfiguration {
            inherit defaultPkgs;
            moduleImports = _lib: [ ];
            configModule = {
              systems = [ "x86_64-linux" ];
              perSystem =
                { pkgs, ... }:
                {
                  legacyPackages.marker = pkgs.marker;
                };
            };
          }
        )).outputs.flake.legacyPackages.x86_64-linux.marker;
      # The error of a flake for x86_64-linux that runs on the package
      # config `name`, which builds no set for it.
      splitSystemsRefusal = name: {
        type = "ThrownError";
        msg = "[^.]caisson\\.flake-parts: the package config `${name}` builds no set for x86_64-linux,\\s+which the flake for x86_64-linux needs";
      };
    in
    {
      # A configuration with no source for its evaluator's ecosystem
      # is refused whole, as one whose source the check refuses is:
      # the other configurations and the top configuration's attribute names
      # evaluate, and the configuration fails with the refusal.
      "test: a nixos configuration with no nixos source fails only that configuration" = {
        expr = {
          names = builtins.attrNames missingSourceTop.configurations.nixos;
          good = missingSourceTop.configurations.nixos.good.config.probe;
          top = builtins.elem "configurations" (builtins.attrNames missingSourceTop);
          bad = (builtins.tryEval missingSourceTop.configurations.nixos.bad.config.probe).success;
        };
        expected = {
          names = [
            "bad"
            "good"
          ];
          good = "good";
          top = true;
          bad = false;
        };
      };

      "test: a nixos configuration with no nixos source is refused with its name" = {
        expr = missingSourceTop.configurations.nixos.bad.config.probe;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.nixos: the nixos configuration `bad` for x86_64-linux has no `nixos` ecosystem source\\.";
        };
      };

      # The top configuration of a mkLib call with a `name` is named as
      # a top configuration, by that name.
      "test: a nixos top configuration with a name and no nixos source is refused as the top configuration" =
        {
          expr =
            (
              (caisson.mkLib {
                dependencies = dependenciesWithNixos;
                name = "probe";
                systems = [ "x86_64-linux" ];
                pkgSets = stubPkgSets { default = { }; };
                libOverlays = _lib: {
                  nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                };
              }).caisson.nixos.mkTopConfiguration
                {
                  ecosystemSrc = _dependencies: null;
                  configModule = probeModule;
                }
            ).config.seenLib;
          expectedError = {
            type = "ThrownError";
            msg = "caisson\\.nixos: the nixos top configuration `probe` for x86_64-linux has no `nixos` ecosystem source\\.";
          };
        };

      # An `ecosystemSrc` that is not a function is refused with the
      # name of the configuration that gives it.
      "test: an ecosystemSrc that is not a function is refused with the name of its configuration" = {
        expr =
          (
            (caisson.mkLib {
              dependencies = dependenciesWithNixos;
              systems = [ "x86_64-linux" ];
              pkgSets = stubPkgSets { default = { }; };
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              };
            }).caisson.structural.mkTopConfiguration
              {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.b = lib.caisson.nixos.mkConfiguration {
                      ecosystemSrc = "nixosStub";
                      configModule = probeModule;
                    };
                  };
              }
          ).configurations.nixos.b.config.seenLib;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.nixos: the `ecosystemSrc` of the nixos configuration `b` for x86_64-linux is a function of the dependencies passed to mkLib that";
        };
      };

      # The manifest of a refused configuration records the refusal,
      # so a tool that walks the manifests can report it. The manifest
      # of a configuration that is not refused records null.
      "test: the manifest of a refused configuration records the refusal" = {
        expr =
          let
            nixos = missingSourceTop.caisson.manifest.children.system.x86_64-linux.children.nixos;
          in
          {
            good = nixos.good.refusal;
            bad =
              builtins.match "caisson\\.nixos: the nixos configuration `bad` for x86_64-linux has no `nixos` ecosystem source\\.(.|\n)*" nixos.bad.refusal
              != null;
          };
        expected = {
          good = null;
          bad = true;
        };
      };

      # The proof that the composed library is passed to the modules of
      # a NixOS configuration: while the configuration is evaluated, a
      # module sees the composition's marker and a nixpkgs function on
      # the same library. `evalModules` builds the `lib` module argument from
      # the library its `lib/modules.nix` closed over, which is
      # the fixpoint the `nixpkgs-lib` entry read rather than what
      # this composition built, so the marker is there only because the
      # composition names `lib` among the special arguments.
      "test: the modules of a nixos configuration see the composed library" = {
        expr = configuration.config.seenLib;
        expected = {
          marker = "from-the-composition";
          nixpkgs = true;
        };
      };

      # The evaluator's `lib` argument, which `eval-config.nix`
      # publishes back as `lib` on the result: the module system, the
      # merging and the type checking of the evaluation all run on it.
      "test: eval-config runs on the composed library" = {
        expr = configuration.libArgument.caissonMarker or null;
        expected = "from-the-composition";
      };

      # The same library is passed to the minimal evaluator, which takes it
      # as the argument of `nixos/lib/default.nix` rather than of
      # `evalModules`.
      "test: the minimal evaluator runs on the composed library" = {
        expr = {
          argument = minimalConfiguration.libArgument.caissonMarker or null;
          modules = minimalConfiguration.config.seenLib;
        };
        expected = {
          argument = "from-the-composition";
          modules = {
            marker = "from-the-composition";
            nixpkgs = true;
          };
        };
      };

      # The minimal evaluator takes no base modules, so the option the
      # module list of the source tree declares is absent from that
      # evaluation, while mkConfigurationFull passes the list
      # explicitly.
      "test: only the full entry point passes the base module list" = {
        expr = {
          minimal = minimalConfiguration.config.stub.fromBaseModules or null;
          full =
            (myLib.caisson.integrations.topValue (
              myLib.caisson-core.finalizeTop (
                myLib.caisson.nixos.mkConfigurationFull {
                  configModule = probeModule;
                }
              )
            )).config.stub.fromBaseModules;
        };
        expected = {
          minimal = null;
          full = true;
        };
      };

      # The `WithEcosystemArgs` variant replaces the library like any
      # evaluator argument, on both entry points: `eval-config.nix`
      # takes `lib` directly, and the minimal evaluator takes it through
      # the import of `nixos/lib`.
      "test: the WithEcosystemArgs variant replaces the library of a nixos evaluation" = {
        expr =
          (myLib.caisson.integrations.topValue (
            myLib.caisson-core.finalizeTop (
              myLib.caisson.nixos.mkConfigurationWithEcosystemArgs {
                configModule = probeModule;
                ecosystemArgs.lib = myLib // {
                  caissonMarker = "from-ecosystemArgs";
                };
              }
            )
          )).libArgument.caissonMarker or null;
        expected = "from-ecosystemArgs";
      };

      "test: the WithEcosystemArgs variant replaces the library of a minimal evaluation" = {
        expr =
          (myLib.caisson.integrations.topValue (
            myLib.caisson-core.finalizeTop (
              myLib.caisson.nixos-minimal.mkConfigurationWithEcosystemArgs {
                configModule = probeModule;
                ecosystemArgs.lib = myLib // {
                  caissonMarker = "from-ecosystemArgs";
                };
              }
            )
          )).libArgument.caissonMarker or null;
        expected = "from-ecosystemArgs";
      };

      # The manifest of a configuration records the arguments it handed
      # to its evaluator as it gave them: the names of the attributes of
      # `ecosystemArgs`, and the file and line number where the
      # configuration gave them. The modules receive the special
      # arguments given in `ecosystemArgs.specialArgs`.
      "test: a configuration records the evaluator arguments it gave" =
        let
          withEcosystemArgsArgs = {
            configModule =
              { fromSpecialArgs, ... }:
              {
                imports = [ probeModule ];
                config.seenLib.fromSpecialArgs = fromSpecialArgs;
              };
            ecosystemArgs.specialArgs = {
              fromSpecialArgs = "given";
              unused = _: null;
            };
          };
          withEcosystemArgs =
            (myLib.caisson-core.finalizeTop (
              myLib.caisson.nixos.mkConfigurationWithEcosystemArgs withEcosystemArgsArgs
            )).x86_64-linux;
        in
        {
          expr = {
            inherit (withEcosystemArgs) evaluatorArgs;
            received = withEcosystemArgs.value.config.seenLib.fromSpecialArgs;
          };
          expected = {
            # The record names this file relative to the source of the
            # unit tests, the flake in `tests/unit`, which holds it. The
            # library has no root and lists no project, so no project
            # holds the file.
            evaluatorArgs.ecosystemArgs = {
              names = [ "specialArgs" ];
              position = {
                project = null;
                file = "lib-overlays.nix";
                inherit (builtins.unsafeGetAttrPos "ecosystemArgs" withEcosystemArgsArgs) line;
              };
            };
            received = "given";
          };
        };

      # A configuration that gives no `ecosystemArgs` records an empty
      # set, on either entry point.
      "test: a configuration without evaluator arguments records none" = {
        expr = {
          plain =
            (myLib.caisson-core.finalizeTop (
              myLib.caisson.nixos.mkConfiguration { configModule = probeModule; }
            )).x86_64-linux.evaluatorArgs;
          withEcosystemArgs =
            (myLib.caisson-core.finalizeTop (
              myLib.caisson.nixos.mkConfigurationWithEcosystemArgs { configModule = probeModule; }
            )).x86_64-linux.evaluatorArgs;
        };
        expected = {
          plain = { };
          withEcosystemArgs = { };
        };
      };

      # An `ecosystemArgs.modules` replaces the module list that caisson
      # composed, and a list without the framework module of the class
      # leaves the configuration without options under `caisson`. The
      # refusal names the configuration and the argument.
      "test: an ecosystemArgs that replaces the module list is refused with the module it leaves out" = {
        expr =
          builtins.attrNames
            (myLib.caisson-core.finalizeTop (
              myLib.caisson.nixos.mkConfigurationWithEcosystemArgs {
                configModule = probeModule;
                ecosystemArgs.modules = [ probeModule ];
              }
            )).x86_64-linux.checks.x86_64-linux;
        expectedError = {
          type = "ThrownError";
          msg = "the nixos evaluator, such as `modules`, or `configuration` for";
        };
      };

      # An `ecosystemArgs`, or an `ecosystemArgs.specialArgs`, that is
      # not an attribute set is refused in the configuration that gives
      # it: the configurations beside it and the listing of the outputs
      # evaluate, and its manifest records no names.
      "test: an ecosystemArgs that is not an attribute set fails only its configuration" = {
        expr = {
          names = builtins.attrNames (ecosystemArgsTop [ ]).nixosConfigurations;
          specialNames = builtins.attrNames (ecosystemArgsTop { specialArgs = [ ]; }).nixosConfigurations;
          ok = (ecosystemArgsTop { specialArgs = [ ]; }).nixosConfigurations.ok.config.seenLib.marker;
          evaluatorArgs =
            (ecosystemArgsTop [ ])
            .caisson.manifest.children.system.x86_64-linux.children.nixos.h.evaluatorArgs.ecosystemArgs.names;
        };
        expected = {
          names = [
            "h"
            "ok"
          ];
          specialNames = [
            "h"
            "ok"
          ];
          ok = "from-the-composition";
          evaluatorArgs = [ ];
        };
      };

      "test: an ecosystemArgs that is not an attribute set is refused" = {
        expr = (ecosystemArgsTop [ ]).nixosConfigurations.h.config.seenLib;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.nixos: `ecosystemArgs` is an attribute set of arguments to the evaluator, but got a list\\.";
        };
      };

      "test: an ecosystemArgs.specialArgs that is not an attribute set is refused" = {
        expr = (ecosystemArgsTop { specialArgs = [ ]; }).nixosConfigurations.h.config.seenLib;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.nixos: `ecosystemArgs\\.specialArgs` is an attribute set of special arguments, but got a list\\.";
        };
      };

      # The pkgSet record of a configuration on a package config that
      # builds no set for its system fails with the error that names the
      # integration and the configuration, as the configuration's
      # evaluation does.
      "test: the pkgSet record of a configuration on a package config with no set for its system names the configuration" =
        {
          expr =
            builtins.deepSeq
              (
                (caisson.mkLib {
                  dependencies = dependenciesWithNixos;
                  defaultEcosystemSrc = nixosEcosystemSrc;
                  systems = [ "x86_64-linux" ];
                  pkgSets = stubPkgSetsBySystem {
                    default.x86_64-linux = { };
                    arm.aarch64-linux = { };
                  };
                  libOverlays = _lib: {
                    nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                  };
                }).caisson.structural.mkTopConfiguration
                  {
                    moduleImports = _lib: [ ];
                    configModule =
                      { lib, ... }:
                      {
                        caisson.children.nixos.arm = lib.caisson.nixos.mkConfiguration {
                          configModule = probeModule;
                          defaultPkgs = pkgSets: pkgSets.arm;
                        };
                      };
                  }
              ).caisson.manifest.children.system.x86_64-linux.children.nixos.arm.pkgSet
              true;
          expectedError = {
            type = "ThrownError";
            msg = "[^.]caisson\\.nixos: the package config `arm` builds no set for x86_64-linux,\\s+which the nixos configuration `arm` needs\\.";
          };
        };

      # A NixOS configuration takes its package set from the
      # composition, for the system the composition declares: the set
      # the `defaultPkgs` argument selects from the available sets, and
      # the set named `default` when nothing selects. Each available
      # set stays readable in the modules by config name, from the
      # manifest of the lib (`lib.caisson.nixpkgs.pkgSets` where the
      # nixpkgs integration is registered), whichever is selected.
      "test: a nixos configuration selects its package set when it is constructed" = {
        expr =
          let
            selecting =
              defaultPkgs:
              (myLib.caisson.nixos.mkTopConfiguration {
                inherit defaultPkgs;
                configModule =
                  { lib, ... }:
                  {
                    imports = [ probeModule ];
                    config.seenLib.byName = builtins.mapAttrs (
                      _: config: config.children.nixpkgs.x86_64-linux.value.marker
                    ) lib.caisson-core.libManifest.pkgSets;
                  };
              }).config;
            other = selecting (pkgSets: pkgSets.other);
          in
          {
            default = configuration.config.nixpkgs.pkgs.marker;
            other = other.nixpkgs.pkgs.marker;
            byName = other.seenLib.byName;
            system = configuration.config.stub.system;
            minimal = minimalConfiguration._module.args.pkgs.marker;
            minimalOther =
              (myLib.caisson.nixos-minimal.mkTopConfiguration {
                defaultPkgs = pkgSets: pkgSets.other;
                configModule = { ... }: { };
              })._module.args.pkgs.marker;
          };
        expected = {
          default = "the default set";
          other = "the other set";
          byName = {
            default = "the default set";
            other = "the other set";
          };
          system = "x86_64-linux";
          minimal = "the default set";
          minimalOther = "the other set";
        };
      };

      # A selection holds for the child configurations of the
      # configuration that makes it: a configuration that selects
      # nothing runs on what the nearest configuration above it
      # selected, through levels of any integration. A child
      # configuration can select another set for itself and for the
      # configurations nested in that child. Beside the configuration
      # that makes the selection nothing selects, and a configuration
      # runs on the set named `default`.
      "test: a package set selection holds inside the configuration that makes it" = {
        expr =
          let
            nixosConfiguration =
              lib: args:
              lib.caisson.nixos.mkConfiguration (
                {
                  configModule = { ... }: { };
                }
                // args
              );
            top = myLib.caisson-core.finalizeTop (
              myLib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.beside = nixosConfiguration lib { };
                    caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                      moduleImports = _lib: [ ];
                      defaultPkgs = pkgSets: pkgSets.other;
                      configModule =
                        { lib, ... }:
                        {
                          caisson.children.nixos.inherits = nixosConfiguration lib {
                            configModule =
                              { lib, ... }:
                              {
                                caisson.children.nixos.image = nixosConfiguration lib { };
                              };
                          };
                          caisson.children.nixos.selects = nixosConfiguration lib {
                            defaultPkgs = pkgSets: pkgSets.default;
                            configModule =
                              { lib, ... }:
                              {
                                caisson.children.nixos.image = nixosConfiguration lib { };
                              };
                          };
                        };
                    };
                  };
              }
            );
            nixosConfigurationsIn = manifest: manifest.children.system.x86_64-linux.children.nixos;
            setOf = manifest: manifest.value.config.nixpkgs.pkgs.marker;
            grouped = nixosConfigurationsIn top.children.structural.group;
          in
          {
            beside = setOf (nixosConfigurationsIn top).beside;
            inherits = setOf grouped.inherits;
            insideInherits = setOf (nixosConfigurationsIn grouped.inherits).image;
            selects = setOf grouped.selects;
            insideSelects = setOf (nixosConfigurationsIn grouped.selects).image;
          };
        expected = {
          beside = "the default set";
          inherits = "the other set";
          insideInherits = "the other set";
          selects = "the default set";
          insideSelects = "the default set";
        };
      };

      # A module of a configuration selects the package set of its child
      # configurations (`caisson.forChildren.defaultPkgs`). The
      # configuration itself runs on the set it was constructed with. A
      # child configuration that is constructed with a selection runs on
      # that selection.
      "test: a configuration selects the package set of the configurations declared inside it" = {
        expr =
          let
            nixosConfiguration =
              lib: args:
              lib.caisson.nixos.mkConfiguration (
                {
                  configModule = { ... }: { };
                }
                // args
              );
            parent =
              (myLib.caisson-core.finalizeTop (
                nixosConfiguration myLib {
                  configModule =
                    { lib, ... }:
                    {
                      caisson.forChildren.defaultPkgs = pkgSets: pkgSets.other;
                      caisson.children.nixos.image = nixosConfiguration lib {
                        configModule =
                          { lib, ... }:
                          {
                            caisson.children.nixos.nested = nixosConfiguration lib { };
                          };
                      };
                      caisson.children.nixos.selects = nixosConfiguration lib {
                        defaultPkgs = pkgSets: pkgSets.default;
                      };
                    };
                }
              )).x86_64-linux;
            nixosConfigurationsIn = manifest: manifest.children.system.x86_64-linux.children.nixos;
            setOf = manifest: manifest.value.config.nixpkgs.pkgs.marker;
          in
          {
            parent = setOf parent;
            image = setOf (nixosConfigurationsIn parent).image;
            nested = setOf (nixosConfigurationsIn (nixosConfigurationsIn parent).image).nested;
            selects = setOf (nixosConfigurationsIn parent).selects;
          };
        expected = {
          parent = "the default set";
          image = "the other set";
          nested = "the other set";
          selects = "the default set";
        };
      };

      # Each configuration evaluated per system records which package
      # config it runs on and the configuration that made the
      # selection: its `defaultPkgs`, the `defaultPkgs` of a
      # configuration above it, or the `caisson.forChildren.defaultPkgs`
      # of a parent. Where nothing selects it records `default` and no
      # level. It also records the names of the namespaces of its lib.
      "test: a configuration records the package config it runs on and who selected it" = {
        expr =
          let
            nixosConfiguration =
              lib: args:
              lib.caisson.nixos.mkConfiguration (
                {
                  configModule = { ... }: { };
                }
                // args
              );
            top = myLib.caisson-core.finalizeTop (
              myLib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.beside = nixosConfiguration lib { };
                    caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                      moduleImports = _lib: [ ];
                      defaultPkgs = pkgSets: pkgSets.other;
                      configModule =
                        { lib, ... }:
                        {
                          caisson.children.nixos.inherits = nixosConfiguration lib { };
                          caisson.children.nixos.selects = nixosConfiguration lib {
                            defaultPkgs = pkgSets: pkgSets.default;
                            configModule =
                              { lib, ... }:
                              {
                                caisson.children.nixos.image = nixosConfiguration lib { };
                              };
                          };
                        };
                    };
                  };
              }
            );
            parent =
              (myLib.caisson-core.finalizeTop (
                nixosConfiguration myLib {
                  configModule =
                    { lib, ... }:
                    {
                      caisson.forChildren.defaultPkgs = pkgSets: pkgSets.other;
                      caisson.children.nixos.image = nixosConfiguration lib { };
                    };
                }
              )).x86_64-linux;
            nixosConfigurationsIn = manifest: manifest.children.system.x86_64-linux.children.nixos;
            grouped = nixosConfigurationsIn top.children.structural.group;
            beside = (nixosConfigurationsIn top).beside;
          in
          {
            beside = beside.pkgSet;
            inherits = grouped.inherits.pkgSet;
            selects = grouped.selects.pkgSet;
            insideSelects = (nixosConfigurationsIn grouped.selects).image.pkgSet;
            parent = parent.pkgSet;
            image = (nixosConfigurationsIn parent).image.pkgSet;
            namespaces =
              builtins.elem "mkConfiguration" beside.namespaces.caisson.nixos
              && builtins.elem "namePathOf" beside.namespaces.caisson-core;
          };
        expected =
          let
            group = {
              type = "structural";
              name = "group";
            };
            selectsPath = [
              group
              {
                type = "system";
                name = "x86_64-linux";
              }
              {
                type = "nixos";
                name = "selects";
              }
            ];
          in
          {
            beside = {
              name = "default";
              level = null;
            };
            inherits = {
              name = "other";
              level = [ group ];
            };
            selects = {
              name = "default";
              level = selectsPath;
            };
            insideSelects = {
              name = "default";
              level = selectsPath;
            };
            parent = {
              name = "default";
              level = null;
            };
            image = {
              name = "other";
              level = [ ];
            };
            namespaces = true;
          };
      };

      # Where no configuration from the top configuration down selects, a
      # configuration runs on the set named `default`, and a
      # composition that declares none says so, with the sets it does
      # declare.
      "test: a configuration with no default package set and no selection is refused" = {
        expr =
          let
            noDefault = caisson.mkLib {
              dependencies = dependenciesWithNixos;
              name = "no-default";
              defaultEcosystemSrc = nixosEcosystemSrc;
              systems = [ "x86_64-linux" ];
              pkgSets = stubPkgSets { stable = { }; };
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              };
            };
          in
          (noDefault.caisson.nixos.mkTopConfiguration {
            configModule = { ... }: { };
          }).config.nixpkgs.pkgs;
        expectedError = {
          type = "ThrownError";
          msg = "runs on the package set named `default`,\\s+since no configuration from the top configuration down to it selects one, and the\\s+package sets available here are stable";
        };
      };

      # The same argument selects what a flake's perSystem runs on.
      "test: a flake selects the package set of perSystem when it is constructed" = {
        expr =
          let
            pkgsOf =
              args:
              (myLib.caisson-core.finalizeTop (
                myLib.caisson.flake-parts.mkConfiguration (
                  args
                  // {
                    moduleImports = _lib: [ ];
                    configModule = {
                      systems = [ "x86_64-linux" ];
                      perSystem =
                        { pkgs, ... }:
                        {
                          legacyPackages.marker = pkgs.marker;
                        };
                    };
                  }
                )
              )).outputs.flake.legacyPackages.x86_64-linux.marker;
          in
          {
            default = pkgsOf { };
            other = pkgsOf { defaultPkgs = pkgSets: pkgSets.other; };
          };
        expected = {
          default = "the default set";
          other = "the other set";
        };
      };

      # A package config that builds no set for a system stays among the
      # sets a selection receives there, so selecting it, or running on
      # `default` where `default` is that package config, fails with a
      # message that names the package config and the system.
      "test: a flake that selects a package config with no set for its system is refused with its name" =
        {
          expr = splitSystemsMarker { defaultPkgs = pkgSets: pkgSets.arm; };
          expectedError = splitSystemsRefusal "arm";
        };

      "test: a flake that runs on a default package config with no set for its system is refused with its name" =
        {
          expr = splitSystemsMarker { swapped = true; };
          expectedError = splitSystemsRefusal "default";
        };

      "test: a flake runs on a package config with a set for its system beside one without" = {
        expr = splitSystemsMarker {
          swapped = true;
          defaultPkgs = pkgSets: pkgSets.other;
        };
        expected = "the x86 set";
      };

      # The same holds for the `pkgs` of the `perSystem` of a structural
      # configuration.
      "test: a structural configuration that runs on a package config with no set for its system is refused with its name" =
        {
          expr =
            let
              composition = caisson.mkLib {
                dependencies = mockDependencies;
                name = "split-systems";
                systems = [ "x86_64-linux" ];
                pkgSets = stubPkgSetsBySystem {
                  default.x86_64-linux.marker = "the x86 set";
                  arm.aarch64-linux.marker = "the arm set";
                };
              };
              top = composition.caisson-core.finalizeTop (
                composition.caisson.structural.mkConfiguration {
                  defaultPkgs = pkgSets: pkgSets.arm;
                  moduleImports = _lib: [ ];
                  configModule = {
                    perSystem =
                      { pkgs, lib, ... }:
                      {
                        options.marker = lib.mkOption { type = lib.types.raw; };
                        config.marker = pkgs.marker;
                      };
                  };
                }
              );
            in
            top.value.config.allSystems.x86_64-linux.marker;
          expectedError = {
            type = "ThrownError";
            msg = "[^.]caisson\\.structural: the package config `arm` builds no set for x86_64-linux,\\s+which the `perSystem` of the structural configuration for x86_64-linux needs";
          };
        };

      # A NixOS configuration declared in the top configuration has an evaluation
      # result for each system the composition declares: finalizing it
      # gives its evaluation results by system, also when that is a
      # single system, and none when the composition declares no system.
      # A top configuration read as a tool reads it is the evaluation result where
      # there is a single system, and the evaluation results by system
      # where there are several.
      "test: a nixos configuration has an evaluation result for each system the composition declares" = {
        expr =
          let
            on =
              systems:
              caisson.mkLib {
                dependencies = dependenciesWithNixos;
                name = "probe";
                defaultEcosystemSrc = nixosEcosystemSrc;
                inherit systems;
                libOverlays = _lib: {
                  nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                };
              };
            evaluationResultsOn =
              systems:
              let
                composed = on systems;
              in
              composed.caisson-core.finalizeTop (
                composed.caisson.nixos.mkConfiguration { configModule = probeModule; }
              );
            topOn = systems: (on systems).caisson.nixos.mkTopConfiguration { configModule = probeModule; };
            several = [
              "x86_64-linux"
              "aarch64-linux"
            ];
            x86 = (evaluationResultsOn several).x86_64-linux;
          in
          {
            none = builtins.attrNames (evaluationResultsOn null);
            empty = builtins.attrNames (evaluationResultsOn [ ]);
            single = builtins.attrNames (evaluationResultsOn [ "x86_64-linux" ]);
            several = builtins.mapAttrs (_: result: result.value.config.stub.system) (
              evaluationResultsOn several
            );
            name = x86.name;
            above = {
              inherit (x86.parent) type name;
            };
            topOfNone = topOn null;
            topOfSingle = (topOn [ "x86_64-linux" ]).config.stub.system;
            topOfSeveral = builtins.mapAttrs (_: evaluated: evaluated.config.stub.system) (topOn several);
          };
        expected = {
          none = [ ];
          empty = [ ];
          single = [ "x86_64-linux" ];
          several = {
            aarch64-linux = "aarch64-linux";
            x86_64-linux = "x86_64-linux";
          };
          name = "probe";
          above = {
            type = "system";
            name = "x86_64-linux";
          };
          topOfNone = { };
          topOfSingle = "x86_64-linux";
          topOfSeveral = {
            aarch64-linux = "aarch64-linux";
            x86_64-linux = "x86_64-linux";
          };
        };
      };

      # A configuration declared under the option of another
      # integration is refused, with the option it belongs under.
      "test: a configuration declared under another integration's option is refused" = {
        expr =
          (publishingLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.inner = lib.caisson.structural.mkConfiguration {
                  moduleImports = _lib: [ ];
                };
              };
          }).caisson.manifest.children;
        expectedError = {
          type = "ThrownError";
          msg = "Declare it under `caisson\\.children\\.structural`";
        };
      };

      # A per-system configuration declared under the option of another
      # integration is refused from the declaration, whatever systems
      # are in force: with `systems` absent, with none, and with one.
      "test: a per-system configuration declared under another integration's option is refused with any systems" =
        {
          expr =
            let
              crossedWith =
                extra:
                let
                  top = (crossingLib extra).caisson.structural.mkTopConfiguration {
                    moduleImports = _lib: [ ];
                    configModule =
                      { lib, ... }:
                      {
                        caisson.children.structural.inner = lib.caisson.terranix.mkConfiguration {
                          configModule = { };
                        };
                      };
                  };
                in
                (builtins.tryEval (builtins.attrNames top.caisson.manifest.children)).success;
            in
            {
              absent = crossedWith { };
              none = crossedWith { systems = [ ]; };
              one = crossedWith { systems = [ "x86_64-linux" ]; };
            };
          expected = {
            absent = false;
            none = false;
            one = false;
          };
        };

      # A plain function of `{ name, parent }` that returns a per-system
      # configuration of another integration is refused whatever
      # systems are in force. With none in force, finalizing the
      # configuration evaluates nothing and still holds its
      # integration.
      "test: a plain function returning a per-system configuration of another integration is refused with any systems" =
        {
          expr =
            let
              crossedWith =
                extra:
                let
                  top = (crossingLib extra).caisson.structural.mkTopConfiguration {
                    moduleImports = _lib: [ ];
                    configModule =
                      { lib, ... }:
                      {
                        caisson.children.structural.inner =
                          { name, parent }:
                          lib.caisson.terranix.mkConfiguration {
                            configModule = throw "evaluated";
                          } { inherit name parent; };
                      };
                  };
                in
                (builtins.tryEval (builtins.attrNames top.caisson.manifest.children)).success;
            in
            {
              absent = crossedWith { };
              none = crossedWith { systems = [ ]; };
              one = crossedWith { systems = [ "x86_64-linux" ]; };
            };
          expected = {
            absent = false;
            none = false;
            one = false;
          };
        };

      "test: a plain function returning a per-system configuration of another integration with no systems names the option it belongs under" =
        {
          expr =
            ((crossingLib { }).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.structural.inner =
                    { name, parent }:
                    lib.caisson.terranix.mkConfiguration {
                      configModule = throw "evaluated";
                    } { inherit name parent; };
                };
            }).caisson.manifest.children;
          expectedError = {
            type = "ThrownError";
            msg = "is defined with a terranix configuration, and the option takes a[[:space:]]+structural configuration\\. Declare it under `caisson\\.children\\.terranix`";
          };
        };

      # A child declared as a plain function that returns no manifest is
      # refused with a message that opens with "The configuration" and
      # the option.
      "test: a child that returns no manifest is refused with the option it is declared under" = {
        expr =
          ((crossingLib { }).caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule = {
              caisson.children.structural.inner = { name, parent }: 42;
            };
          }).caisson.manifest.children;
        expectedError = {
          type = "ThrownError";
          msg = "The configuration `caisson\\.children\\.structural\\.inner` did not return a manifest, or manifests by system\\.";
        };
      };

      # A plain function that returns a per-system configuration of the
      # integration of the option is accepted with no systems in force,
      # and adds no child.
      "test: a plain function returning a per-system configuration of the option's integration with no systems adds no child" =
        {
          expr =
            ((crossingLib { }).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.terranix.inner =
                    { name, parent }:
                    lib.caisson.terranix.mkConfiguration {
                      configModule = throw "evaluated";
                    } { inherit name parent; };
                };
            }).caisson.manifest.children;
          expected = { };
        };

      # `lib.caisson.mkLib` passes the entries of `pkgSets` to
      # caisson-core's `mkLib` as given, and that `mkLib` registers a
      # structural configuration as a package config.
      "test: a pkgSets entry that is a structural configuration is registered" = {
        expr =
          let
            pkgSets =
              (pkgSetsLib {
                pkgSets = lib: {
                  odd = lib.caisson.structural.mkConfiguration { moduleImports = _lib: [ ]; };
                  plain =
                    { name, parent }:
                    lib.caisson.structural.mkConfiguration { moduleImports = _lib: [ ]; } { inherit name parent; };
                };
              }).caisson-core.libManifest.pkgSets;
          in
          {
            odd = pkgSets.odd.type;
            plain = pkgSets.plain.type;
          };
        expected = {
          odd = "structural";
          plain = "structural";
        };
      };

      # A call whose `pkgSets` returns the empty set has no package
      # configs, even where the library could build the package config
      # `default`.
      "test: pkgSets returning the empty set gives no package configs" = {
        expr = packageConfigNames lib.caisson.mkLib { pkgSets = _lib: { }; };
        expected = [ ];
      };

      # A call that leaves `pkgSets` out has the package config
      # `default`, where the library can build it.
      "test: a call that leaves pkgSets out has the package config default" = {
        expr = packageConfigNames lib.caisson.mkLib { };
        expected = [ "default" ];
      };

      # A call that gives `pkgSets` registers the same package configs
      # through `lib.caisson.mkLib` as through caisson-core's `mkLib`.
      "test: a call that gives pkgSets registers the same package configs through either mkLib" = {
        expr =
          let
            calls = {
              empty = {
                pkgSets = _lib: { };
              };
              givenNull = {
                pkgSets = null;
              };
              nixpkgs = {
                pkgSets = lib: { stable = lib.caisson.nixpkgs.mkConfiguration { }; };
              };
              structural = {
                pkgSets = lib: {
                  odd = lib.caisson.structural.mkConfiguration { moduleImports = _lib: [ ]; };
                };
              };
            };
            through = mkLib: builtins.mapAttrs (_: packageConfigNames mkLib) calls;
          in
          {
            caisson = through lib.caisson.mkLib;
            core = through lib.caisson-core.mkLib;
          };
        expected =
          let
            names = {
              empty = [ ];
              givenNull = [ ];
              nixpkgs = [ "stable" ];
              structural = [ "odd" ];
            };
          in
          {
            caisson = names;
            core = names;
          };
      };

      # A call that gives `projects = null` lists no projects, through
      # `lib.caisson.mkLib` and through `lib.caisson-core.mkLib` alike.
      # The default list applies only to a call that leaves `projects`
      # out.
      "test: a call that gives projects = null lists no projects through either mkLib" = {
        expr =
          let
            projectsOf =
              mkLib:
              (mkLib {
                dependencies = mockDependencies;
                projects = null;
              }).caisson-core.libManifest.projects;
          in
          {
            caisson = projectsOf lib.caisson.mkLib;
            core = projectsOf lib.caisson-core.mkLib;
          };
        expected = {
          caisson = { };
          core = { };
        };
      };

      # A `lib.caisson.mkLib` call that leaves `projects` out lists
      # caisson, the dependency named `caisson`. Where `dependencies`
      # has no `caisson`, reading the library raises an error that says
      # what to pass.
      "test: a call that leaves projects out with no caisson dependency names the fix when the library is read" =
        {
          expr = (lib.caisson.mkLib { dependencies = mockDependencies; }).caisson-core.libManifest.projects;
          expectedError = {
            type = "ThrownError";
            msg = "this `lib\\.caisson\\.mkLib` call leaves `projects` out, so it lists[[:space:]]+caisson, the dependency named `caisson`, and `dependencies` has no `caisson`\\.[[:space:]]+Pass `projects`, or pin caisson under the name `caisson`\\.";
          };
        };

      # The library of such a call raises its error only when it is
      # read: an attribute set that holds the library unread evaluates
      # its other attributes.
      "test: a call that leaves projects out with no caisson dependency raises nothing until the library is read" =
        {
          expr =
            let
              outputs = {
                lib = lib.caisson.mkLib { dependencies = mockDependencies; };
                value = "read";
              };
            in
            {
              names = builtins.attrNames outputs;
              inherit (outputs) value;
            };
          expected = {
            names = [
              "lib"
              "value"
            ];
            value = "read";
          };
        };

      # A plain function of `{ name, parent }` that returns a manifest
      # of the nixpkgs integration is a package config.
      "test: a pkgSets entry that is a plain function returning a nixpkgs manifest is accepted" = {
        expr =
          (pkgSetsLib {
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = "probe"; };
          }).caisson-core.libManifest.pkgSets.default.children.nixpkgs.x86_64-linux.value;
        expected = "probe";
      };

      "test: a per-system configuration declared under another integration's option with no systems names the option it belongs under" =
        {
          expr =
            ((crossingLib { }).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.structural.inner = lib.caisson.terranix.mkConfiguration {
                    configModule = { };
                  };
                };
            }).caisson.manifest.children;
          expectedError = {
            type = "ThrownError";
            msg = "is defined with a terranix configuration, and the option takes a[[:space:]]+structural configuration\\. Declare it under `caisson\\.children\\.terranix`";
          };
        };

      # A configuration holds its integration as `type` before it is
      # finalized, so reading it evaluates nothing of the
      # configuration.
      "test: a configuration holds its integration before it is finalized" = {
        expr =
          let
            nixpkgsLib = crossingLib {
              libOverlays = _lib: {
                nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
              };
            };
          in
          {
            terranix =
              ((crossingLib { }).caisson.terranix.mkConfiguration {
                configModule = throw "evaluated";
              }).type;
            nixpkgs =
              (nixpkgsLib.caisson.nixpkgs.mkConfiguration {
                configModule = throw "evaluated";
              }).type;
          };
        expected = {
          terranix = "terranix";
          nixpkgs = "nixpkgs";
        };
      };

      # In the tree of manifests a configuration of the minimal evaluator is a NixOS
      # configuration: it is declared where NixOS configurations are,
      # has their type, and is published with them.
      "test: a nixos-minimal configuration is declared and published as a nixos configuration" = {
        expr =
          let
            minimalLib = caisson.mkLib {
              dependencies = dependenciesWithNixos;
              name = "publishing";
              defaultEcosystemSrc = nixosEcosystemSrc;
              systems = [ "x86_64-linux" ];
              pkgSets = stubPkgSets { default = { }; };
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                nixos-minimal = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos-minimal");
              };
            };
            top = minimalLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.small = lib.caisson.nixos-minimal.mkConfiguration {
                    configModule = { ... }: { };
                  };
                };
            };
            small = top.caisson.manifest.children.system.x86_64-linux.children.nixos.small;
          in
          {
            type = small.type;
            published = builtins.attrNames top.nixosConfigurations;
            # The minimal evaluator ran: its evaluation result has no `system.build`.
            minimal = !(top.nixosConfigurations.small.config ? system);
          };
        expected = {
          type = "nixos";
          published = [ "small" ];
          minimal = true;
        };
      };

      # A module that defines `caisson.children.<integration>` with the
      # priority of an option default, as `lib.mkOptionDefault` gives
      # it, declares the configurations it holds as children: they are
      # children of the manifest and the top configuration publishes them.
      "test: children defined with mkOptionDefault are children and are published" = {
        expr =
          let
            nixosLib = caisson.mkLib {
              dependencies = dependenciesWithNixos;
              name = "publishing";
              defaultEcosystemSrc = nixosEcosystemSrc;
              systems = [ "x86_64-linux" ];
              pkgSets = stubPkgSets { default = { }; };
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              };
            };
            top = nixosLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos = lib.mkOptionDefault {
                    a = lib.caisson.nixos.mkConfiguration {
                      configModule = { ... }: { };
                    };
                  };
                };
            };
          in
          {
            children = builtins.attrNames top.caisson.manifest.children.system.x86_64-linux.children.nixos;
            published = builtins.attrNames top.nixosConfigurations;
          };
        expected = {
          children = [ "a" ];
          published = [ "a" ];
        };
      };

      # The registry of configurations is keyed by integration. A NixOS
      # configuration of the nixos integration takes the module
      # registered as `configs/nixos/<name>`, and a NixOS configuration
      # of the nixos-minimal integration takes the module registered as
      # `configs/nixos-minimal/<name>`, though both are of the class
      # `nixos`. The registry holds `shared` for both integrations,
      # `full-only` for nixos alone and `minimal-only` for nixos-minimal
      # alone, and each registered module declares and sets
      # `registeredAs`.
      "test: a configuration takes only the module registered for its integration" = {
        expr = {
          nixos = registeringTop (lib: {
            shared = lib.caisson.nixos.mkConfiguration { };
            full-only = lib.caisson.nixos.mkConfiguration { };
          });
          nixos-minimal = registeringTop (lib: {
            shared = lib.caisson.nixos-minimal.mkConfiguration { };
            minimal-only = lib.caisson.nixos-minimal.mkConfiguration { };
          });
          classes = builtins.mapAttrs (
            _: builtins.mapAttrs (_: entry: entry._class)
          ) registeringLib.caisson.configs;
        };
        expected = {
          nixos = {
            shared = "nixos";
            full-only = "nixos";
          };
          nixos-minimal = {
            shared = "nixos-minimal";
            minimal-only = "nixos-minimal";
          };
          # Each entry states the class of its integration, and the
          # class of nixos-minimal is the class of nixos.
          classes = {
            nixos = {
              shared = "nixos";
              full-only = "nixos";
            };
            nixos-minimal = {
              shared = "nixos";
              minimal-only = "nixos";
            };
          };
        };
      };

      # nixos-minimal finds its module under `configs/nixos-minimal/<name>`,
      # so its `mkConfigurations` declares a configuration for each
      # configuration registered there, with the module registered
      # under its name, as the `mkConfigurations` of nixos does for
      # `configs/nixos`.
      "test: mkConfigurations of nixos-minimal declares the configurations registered for nixos-minimal" =
        {
          expr = {
            nixos = registeringTop (lib: lib.caisson.nixos.mkConfigurations { });
            nixos-minimal = registeringTop (lib: lib.caisson.nixos-minimal.mkConfigurations { });
          };
          expected = {
            nixos = {
              shared = "nixos";
              full-only = "nixos";
            };
            nixos-minimal = {
              shared = "nixos-minimal";
              minimal-only = "nixos-minimal";
            };
          };
        };

      # `lib.caisson.integrations.findsModuleByName` holds for a
      # `mkConfiguration` that takes `configModule` as optional, and not
      # for one that requires it or does not take it.
      "test: findsModuleByName holds for a constructor that takes configModule as optional" = {
        expr = builtins.mapAttrs (_: registeringLib.caisson.integrations.findsModuleByName) {
          nixos = registeringLib.caisson.nixos.mkConfiguration;
          nixos-minimal = registeringLib.caisson.nixos-minimal.mkConfiguration;
          required = { configModule }: configModule;
          absent =
            {
              ecosystemSrc ? null,
            }:
            ecosystemSrc;
        };
        expected = {
          nixos = true;
          nixos-minimal = true;
          required = false;
          absent = false;
        };
      };

      # `lib.caisson.integrations.configurationsOf` builds the
      # `mkConfigurations` of an integration from its name and its
      # `mkConfiguration`: a configuration for each configuration
      # registered under that name, with the pattern of
      # `mkConfiguration` without `configModule`.
      "test: configurationsOf declares the configurations registered under the name it is given" = {
        expr =
          let
            build =
              lib:
              lib.caisson.integrations.configurationsOf "nixos-minimal" lib.caisson.nixos-minimal.mkConfiguration;
          in
          {
            declared = registeringTop (lib: build lib { });
            takesConfigModule = (lib.functionArgs (build registeringLib)) ? configModule;
          };
        expected = {
          declared = {
            shared = "nixos-minimal";
            minimal-only = "nixos-minimal";
          };
          takesConfigModule = false;
        };
      };

      "test: configurationsOf refuses configModule" = {
        expr =
          registeringLib.caisson.integrations.configurationsOf "nixos-minimal"
            registeringLib.caisson.nixos-minimal.mkConfiguration
            { configModule = { }; };
        expectedError = {
          type = "ThrownError";
          msg = "[^.]caisson\\.nixos-minimal: `mkConfigurations` gives every configuration the";
        };
      };

      # microvm finds its module under `configs/microvm/<name>`, so its
      # `mkConfigurations` declares a configuration for each
      # configuration registered there, and takes no `configModule`.
      "test: mkConfigurations of microvm declares the configurations registered for microvm" = {
        expr =
          let
            microvmLib = caisson.mkLib {
              dependencies = dependenciesWithNixos;
              name = "registering-microvm";
              defaultEcosystemSrc = nixosEcosystemSrc;
              systems = [ "x86_64-linux" ];
              pkgSets = stubPkgSets { default = { }; };
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                microvm = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/microvm");
              };
              configs = callbackLib: {
                nixos.host = callbackLib.caisson.nixos.mkModule (registeredAs "nixos");
                microvm.guest = callbackLib.caisson.nixos.mkModule (registeredAs "microvm");
              };
            };
          in
          {
            names = builtins.attrNames (microvmLib.caisson.microvm.mkConfigurations { });
            takesConfigModule = (lib.functionArgs microvmLib.caisson.microvm.mkConfigurations) ? configModule;
          };
        expected = {
          names = [ "guest" ];
          takesConfigModule = false;
        };
      };

      # A configuration given no module, with nothing registered under
      # its name for its integration, is refused, though a module is
      # registered under that name for another integration.
      "test: a configuration with nothing registered under its name for its integration is refused" = {
        expr = registeringTop (lib: {
          minimal-only = lib.caisson.nixos.mkConfiguration { };
        });
        expectedError = {
          type = "ThrownError";
          msg = "the nixos configuration `minimal-only` is given no `configModule`";
        };
      };

      # The error names the path the module is expected at, and lists
      # the configurations registered for the integration.
      "test: the refusal of a configuration with nothing registered under its name names the expected path" =
        {
          expr = registeringTop (lib: {
            full-only = lib.caisson.nixos-minimal.mkConfiguration { };
          });
          expectedError = {
            type = "ThrownError";
            msg = "no configuration is registered under its name, at configs/nixos-minimal/full-only";
          };
        };

      "test: the refusal of a configuration with nothing registered under its name lists the registered names" =
        {
          expr = registeringTop (lib: {
            full-only = lib.caisson.nixos-minimal.mkConfiguration { };
          });
          expectedError = {
            type = "ThrownError";
            msg = "The configurations registered for nixos-minimal are minimal-only, shared";
          };
        };

      # A configuration takes no file by its name that a configuration
      # it is nested in took by its name. The NixOS configuration `loop`
      # declares `loop`, which is refused with its path and the path of
      # the configuration whose file it is.
      "test: a NixOS configuration that declares itself by its name is refused" = {
        expr =
          let
            top = selfNestingTop (
              { lib, ... }:
              {
                caisson.children.nixos.loop = lib.caisson.nixos.mkConfiguration { };
              }
            );
          in
          builtins.deepSeq
            (nixosAt top [
              "loop"
              "loop"
            ]).value.config.caisson.exports
            true;
        expectedError = {
          type = "ThrownError";
          msg = "the nixos configuration `loop` at children\\.system\\.x86_64-linux\\.children\\.nixos\\.loop\\.children\\.system\\.x86_64-linux\\.children\\.nixos\\.loop\\s+is given no `configModule`, and the configuration registered under its name,\\s+at configs/nixos/loop, is the file of the nixos configuration `loop`\\s+it is nested in, at children\\.system\\.x86_64-linux\\.children\\.nixos\\.loop\\. The file of a configuration is not\\s+available to the configurations nested inside it";
        };
      };

      # The refusal is confined to the configuration refused: the
      # configuration that declares it evaluates, and the refused
      # configuration, evaluated without a config module, declares
      # nothing.
      "test: a NixOS configuration that declares itself by its name evaluates" = {
        expr =
          let
            top = selfNestingTop (
              { lib, ... }:
              {
                caisson.children.nixos.loop = lib.caisson.nixos.mkConfiguration { };
              }
            );
            loop = nixosAt top [ "loop" ];
            nested = nixosAt top [
              "loop"
              "loop"
            ];
          in
          {
            evaluates = builtins.deepSeq loop.value.config.caisson.forChildren true;
            nested = builtins.attrNames nested.children;
          };
        expected = {
          evaluates = true;
          nested = [ ];
        };
      };

      # Two NixOS configurations that declare each other by their names
      # are refused where the first is declared again.
      "test: two NixOS configurations that declare each other by their names are refused" = {
        expr =
          let
            top = selfNestingTop (
              { lib, ... }:
              {
                caisson.children.nixos.ping = lib.caisson.nixos.mkConfiguration { };
              }
            );
          in
          builtins.deepSeq
            (nixosAt top [
              "ping"
              "pong"
              "ping"
            ]).value.config.caisson.exports
            true;
        expectedError = {
          type = "ThrownError";
          msg = "the nixos configuration `ping` at children\\.system\\.x86_64-linux\\.children\\.nixos\\.ping\\.children\\.system\\.x86_64-linux\\.children\\.nixos\\.pong\\.children\\.system\\.x86_64-linux\\.children\\.nixos\\.ping\\s+is given no `configModule`, and the configuration registered under its name,\\s+at configs/nixos/ping, is the file of the nixos configuration `ping`\\s+it is nested in, at children\\.system\\.x86_64-linux\\.children\\.nixos\\.ping\\.";
        };
      };

      "test: a structural configuration that declares itself by its name is refused" = {
        expr =
          let
            top = selfNestingTop (
              { lib, ... }:
              {
                caisson.children.structural.loop = lib.caisson.structural.mkConfiguration { };
              }
            );
          in
          builtins.deepSeq
            (structuralAt top [
              "loop"
              "loop"
            ]).value.config.caisson.exports
            true;
        expectedError = {
          type = "ThrownError";
          msg = "the structural configuration `loop` at children\\.structural\\.loop\\.children\\.structural\\.loop\\s+is given no `configModule`, and the configuration registered under its name,\\s+at configs/structural/loop, is the file of the structural configuration `loop`\\s+it is nested in, at children\\.structural\\.loop\\.";
        };
      };

      "test: two structural configurations that declare each other by their names are refused" = {
        expr =
          let
            top = selfNestingTop (
              { lib, ... }:
              {
                caisson.children.structural.ping = lib.caisson.structural.mkConfiguration { };
              }
            );
          in
          builtins.deepSeq
            (structuralAt top [
              "ping"
              "pong"
              "ping"
            ]).value.config.caisson.exports
            true;
        expectedError = {
          type = "ThrownError";
          msg = "the structural configuration `ping` at children\\.structural\\.ping\\.children\\.structural\\.pong\\.children\\.structural\\.ping\\s+is given no `configModule`, and the configuration registered under its name,\\s+at configs/structural/ping, is the file of the structural configuration `ping`\\s+it is nested in, at children\\.structural\\.ping\\.";
        };
      };

      # A configuration given `configModule` takes no file by its name:
      # `host` declares `host` with a module given, which evaluates.
      # The configurations beside a configuration take its file by its
      # name: the structural configuration `side`, beside `host`,
      # declares the NixOS configuration `host`, which takes
      # configs/nixos/host.
      "test: a configuration given configModule under the name of a configuration it is nested in evaluates" =
        {
          expr =
            let
              top = selfNestingTop (
                { lib, ... }:
                {
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration { };
                  caisson.children.structural.side = lib.caisson.structural.mkConfiguration {
                    configModule = {
                      caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration { };
                    };
                  };
                }
              );
            in
            {
              nested =
                (nixosAt top [
                  "host"
                  "host"
                ]).value.config.registeredAs;
              beside =
                builtins.attrNames
                  (nixosAt (structuralAt top [ "side" ]) [ "host" ]).children.system.x86_64-linux.children.nixos;
            };
          expected = {
            nested = "given";
            beside = [ "host" ];
          };
        };

      # A structural top configuration whose name finds no registered
      # structural configuration is refused where configurations are
      # registered for the structural integration.
      "test: a structural top configuration whose name finds no registered structural configuration is refused" =
        {
          expr = builtins.attrNames (
            selfNestingLib.caisson.structural.mkTopConfiguration { moduleImports = _lib: [ ]; }
          );
          expectedError = {
            type = "ThrownError";
            msg = "the structural top configuration `self-nesting` is given no `configModule`, and[[:space:]]+no configuration is registered under its name, at configs/structural/self-nesting.[[:space:]]+The configurations registered for structural are host, loop, ping, pong.";
          };
        };

      # A nested structural configuration needs no registration: with
      # nothing registered under its name, it has no config module.
      "test: a nested structural configuration with nothing registered under its name has no config module" =
        {
          expr =
            let
              top = selfNestingTop (
                { lib, ... }:
                {
                  caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                    moduleImports = _lib: [ ];
                  };
                }
              );
            in
            builtins.deepSeq (structuralAt top [ "group" ]).value.config.caisson.exports true;
          expected = true;
        };

      # `configModule = { }` declares a configuration with no config
      # module, where nothing is registered under its name.
      "test: a configuration given an empty configModule has no config module" = {
        expr = registeringTop (lib: {
          unregistered = lib.caisson.nixos.mkConfiguration { configModule = { }; };
        });
        expected = {
          unregistered = null;
        };
      };

      # A configuration registered for the home-manager integration
      # states the class `homeManager`. Given as the module of a NixOS
      # configuration, it is refused by the module system, and given as
      # the definition of an option of the module type of the class
      # `nixos`, it is refused by that type.
      "test: a registered configuration states the class of its integration" = {
        expr = {
          class = otherClassEntry._class;
          takenByItsClass = builtins.isAttrs (
            moduleOption otherClassLib.caisson.home-manager.types.module otherClassEntry
          );
        };
        expected = {
          class = "homeManager";
          takenByItsClass = true;
        };
      };

      "test: a NixOS configuration refuses a registered configuration of another class as its module" = {
        expr =
          (otherClassLib.caisson.nixos-minimal.mkTopConfiguration { configModule = otherClassEntry; }).config;
        expectedError = {
          type = "ThrownError";
          msg = "\\(class: \"homeManager\"\\) cannot be imported into a module evaluation that expects class \"nixos\"";
        };
      };

      "test: the module type refuses a registered configuration of another class" = {
        expr = moduleOption otherClassLib.caisson.nixos.types.module otherClassEntry;
        expectedError = {
          type = "ThrownError";
          msg = "is a module of[[:space:]]+the class `homeManager`, and the option takes a module of the class `nixos`";
        };
      };

      # A NixOS configuration nested in a structural configuration is
      # finalized under its attribute name, `probe` for
      # `caisson.children.nixos.probe`. When it passes no module,
      # it takes the configuration registered under that name. In the
      # tree of manifests, its evaluation result is under `probe`, under
      # the system, under the structural configuration that declares it.
      "test: a nixos configuration is declared inside a configuration and found by name" = {
        expr =
          let
            top = publishingLib.caisson-core.finalizeTop (
              publishingLib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration { };
                  };
              }
            );
            system = top.children.system.x86_64-linux;
            probe = system.children.nixos.probe;
          in
          {
            children = builtins.attrNames top.children;
            systems = builtins.attrNames top.children.system;
            systemType = system.type;
            type = probe.type;
            name = probe.value.config.seenLib.name;
            seenSystem = probe.value.config.seenLib.system;
            ancestors = builtins.map (ancestor: ancestor.type) probe.ancestors;
            nearest = builtins.attrNames probe.nearest;
            outputs = builtins.attrNames probe.outputs;
          };
        expected = {
          children = [ "system" ];
          systems = [ "x86_64-linux" ];
          systemType = "system";
          type = "nixos";
          name = "probe";
          seenSystem = "x86_64-linux";
          ancestors = [
            "lib"
            "structural"
            "system"
          ];
          nearest = [
            "structural"
            "system"
          ];
          outputs = [
            "checks"
            "exports"
            "images"
            "toplevel"
            "vm"
            "vmWithBootLoader"
          ];
        };
      };

      # A configuration of any integration can declare child
      # configurations of any integration. The same module, declaring a
      # configuration of each integration, is the module of a parent of
      # each integration, and each parent holds each of them.
      "test: a configuration of any integration holds configurations of any integration" = {
        expr =
          let
            children =
              { lib, ... }:
              {
                caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                  moduleImports = _lib: [ ];
                };
                caisson.children.flake-parts.flake = lib.caisson.flake-parts.mkConfiguration {
                  moduleImports = _lib: [ ];
                };
                caisson.children.nixos.full = lib.caisson.nixos.mkConfiguration {
                  configModule = { ... }: { };
                };
                caisson.children.nixos.small = lib.caisson.nixos-minimal.mkConfiguration {
                  configModule = { ... }: { };
                };
              };
            everyLib = caisson.mkLib {
              dependencies = dependenciesWithNixos;
              name = "publishing";
              defaultEcosystemSrc = nixosEcosystemSrc;
              systems = [ "x86_64-linux" ];
              pkgSets = stubPkgSets { default = { }; };
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                nixos-minimal = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos-minimal");
              };
            };
            top = everyLib.caisson-core.finalizeTop (
              everyLib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.structural.parent = lib.caisson.structural.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule = children;
                    };
                    caisson.children.flake-parts.parent = lib.caisson.flake-parts.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule = children;
                    };
                    caisson.children.nixos.parent = lib.caisson.nixos.mkConfiguration {
                      configModule = children;
                    };
                    caisson.children.nixos.smallParent = lib.caisson.nixos-minimal.mkConfiguration {
                      configModule = children;
                    };
                  };
              }
            );
            held = parent: {
              direct = builtins.mapAttrs (_: builtins.attrNames) (
                builtins.removeAttrs parent.children [ "system" ]
              );
              atSystem = builtins.mapAttrs (_: builtins.attrNames) parent.children.system.x86_64-linux.children;
              # The child configurations of the parent have finished
              # evaluation results.
              fullIsNixos = parent.children.system.x86_64-linux.children.nixos.full.value ? config;
            };
            nixosConfigurations = top.children.system.x86_64-linux.children.nixos;
          in
          {
            structural = held top.children.structural.parent;
            flake-parts = held top.children.flake-parts.parent;
            nixos = held nixosConfigurations.parent;
            nixos-minimal = held nixosConfigurations.smallParent;
          };
        expected =
          let
            everything = {
              direct = {
                flake-parts = [ "flake" ];
                structural = [ "group" ];
              };
              atSystem = {
                nixos = [
                  "full"
                  "small"
                ];
              };
              fullIsNixos = true;
            };
          in
          {
            structural = everything;
            flake-parts = everything;
            nixos = everything;
            nixos-minimal = everything;
          };
      };

      # A configuration adds registered modules to the default selection
      # of a class for its child configurations. A configuration of that
      # class that passes no `moduleImports` gets the additions when it
      # is nested in the configuration that adds them, at any depth and
      # through levels of other integrations. The
      # configuration that adds them does not get them. A nested level
      # adds after the levels above it. The module registry is the
      # registry of the composition at each level.
      "test: a configuration adds to the default modules of the configurations inside it" = {
        expr =
          let
            # The option the test modules define into, keyed so that a
            # configuration importing several of them declares it
            # once.
            notesOption = {
              key = "test-notes-option";
              imports = [
                (
                  { lib, ... }:
                  {
                    options.notes = lib.mkOption {
                      type = lib.types.listOf lib.types.str;
                      default = [ ];
                    };
                  }
                )
              ];
            };
            noted = note: {
              imports = [ notesOption ];
              config.notes = [ note ];
            };
            # The modules are registered in the composition. A
            # configuration selects from that registry.
            registeringModulesLib = caisson.mkLib {
              dependencies = dependenciesWithNixos;
              name = "registering-modules";
              defaultEcosystemSrc = nixosEcosystemSrc;
              systems = [ "x86_64-linux" ];
              pkgSets = stubPkgSets { default = { }; };
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              };
              modules = lib: {
                nixos = {
                  site = lib.caisson.nixos.mkModule ({ ... }: noted "site");
                  spare = lib.caisson.nixos.mkModule ({ ... }: noted "spare");
                  rack-site = lib.caisson.nixos.mkModule ({ ... }: noted "rack site");
                };
                structural.site = lib.caisson.structural.mkModule ({ ... }: noted "structural site");
              };
            };
            top = registeringModulesLib.caisson-core.finalizeTop (
              registeringModulesLib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    imports = [ (noted "top") ];
                    caisson.forChildren.extraDefaultModuleImports.nixos = lib: [ lib.caisson.modules.nixos.site ];
                    caisson.forChildren.extraDefaultModuleImports.structural = lib: [
                      lib.caisson.modules.structural.site
                    ];
                    caisson.children.nixos.direct = lib.caisson.nixos.mkConfiguration {
                      configModule = { ... }: { };
                    };
                    caisson.children.nixos.chosen = lib.caisson.nixos.mkConfiguration {
                      configModule = { ... }: { };
                      moduleImports = lib: [ lib.caisson.modules.nixos.spare ];
                    };
                    # `extraModuleImports` adds to the default, which
                    # `moduleImports` replaces.
                    caisson.children.nixos.added = lib.caisson.nixos.mkConfiguration {
                      configModule = { ... }: { };
                      extraModuleImports = lib: [ lib.caisson.modules.nixos.spare ];
                    };
                    caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          caisson.forChildren.extraDefaultModuleImports.nixos = lib: [
                            lib.caisson.modules.nixos.rack-site
                          ];
                          caisson.children.nixos.deep = lib.caisson.nixos.mkConfiguration {
                            configModule = { ... }: { };
                          };
                        };
                    };
                  };
              }
            );
            nixosConfigurations = top.children.system.x86_64-linux.children.nixos;
            rack = top.children.structural.rack;
            deep = rack.children.system.x86_64-linux.children.nixos.deep;
          in
          {
            top = top.value.config.notes;
            direct = nixosConfigurations.direct.value.config.notes;
            chosen = nixosConfigurations.chosen.value.config.notes;
            added = builtins.sort builtins.lessThan nixosConfigurations.added.value.config.notes;
            rack = rack.value.config.notes;
            deep = builtins.sort builtins.lessThan deep.value.config.notes;
            sameRegistryInside =
              builtins.attrNames nixosConfigurations.direct.modules.nixos == builtins.attrNames top.modules.nixos;
          };
        expected = {
          top = [ "top" ];
          direct = [ "site" ];
          chosen = [ "spare" ];
          added = [
            "site"
            "spare"
          ];
          rack = [ "structural site" ];
          deep = [
            "rack site"
            "site"
          ];
          sameRegistryInside = true;
        };
      };

      # A default selection holds registry entries alone. A module with
      # no registry key, an inline module, added by a parent
      # configuration to the default of its child configurations is
      # refused when a
      # configuration that keeps its default is evaluated, and the
      # message names the class, the level, the container and the file
      # of the addition.
      "test: a default selection refuses an inline module" =
        let
          inlineLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "inline-default";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          top = inlineLib.caisson-core.finalizeTop (
            inlineLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forChildren.extraDefaultModuleImports.nixos = _lib: [ { } ];
                        caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                          configModule = { ... }: { };
                        };
                      };
                  };
                };
            }
          );
          host = top.children.structural.rack.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.moduleImports.selected true;
          expectedError = {
            type = "ThrownError";
            msg = "The default selection of the nixos class holds a module with no registry key,\\s+added by the configuration `structural rack` through `caisson\\.forChildren\\.extraDefaultModuleImports\\.nixos` in the inline module of the structural configuration `rack`, at children\\.structural\\.rack";
          };
        };

      # An addition to the default selection is a function of the lib
      # of the configuration it is added to. An addition given as a
      # list is refused with the level, the file, and the option that
      # gives it.
      "test: a default selection refuses an addition that is not a function" =
        let
          listLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "list-default";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          top = listLib.caisson-core.finalizeTop (
            listLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forChildren.extraDefaultModuleImports.nixos = [ ];
                        caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                          configModule = { ... }: { };
                        };
                      };
                  };
                };
            }
          );
          host = top.children.structural.rack.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.moduleImports.selected true;
          expectedError = {
            type = "ThrownError";
            msg = "the configuration `structural rack`, in the inline module of the structural configuration `rack`, at children\\.structural\\.rack: `caisson\\.forChildren\\.extraDefaultModuleImports\\.nixos` is a function that receives the lib of the\\s+configuration and returns a list of registered modules, `caisson\\.forChildren\\.extraDefaultModuleImports\\.nixos = lib: \\[ lib\\.caisson\\.modules\\.nixos\\.<name> \\];`,\\s+but got a list\\.";
          };
        };

      # `moduleImports` and `extraModuleImports` are functions of the
      # lib of the configuration. Either given as a list is refused
      # with the argument and where the configuration gives it.
      "test: a configuration refuses extraModuleImports given as a list" =
        let
          listLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "list-extra";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          top = listLib.caisson-core.finalizeTop (
            listLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    configModule = { ... }: { };
                    extraModuleImports = [ ];
                  };
                };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.moduleImports.selected true;
          expectedError = {
            type = "ThrownError";
            msg = "the nixos configuration `host`, in `[^`]*lib-overlays\\.nix` at line number [0-9]+: `extraModuleImports` is a function that receives the lib of the\\s+configuration and returns a list of registered modules, `extraModuleImports = lib: \\[ lib\\.caisson\\.modules\\.nixos\\.<name> \\];`,\\s+but got a list\\.";
          };
        };

      "test: a configuration refuses a moduleImports that returns no list" =
        let
          setLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "set-given";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          top = setLib.caisson-core.finalizeTop (
            setLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    configModule = { ... }: { };
                    moduleImports = _lib: { };
                  };
                };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.moduleImports.selected true;
          expectedError = {
            type = "ThrownError";
            msg = "the nixos configuration `host`, in `[^`]*` at line number [0-9]+: `moduleImports` is a function that receives the lib of the\\s+configuration and returns a list of registered modules, `moduleImports = lib: \\[ lib\\.caisson\\.modules\\.nixos\\.<name> \\];`,\\s+but it returned a set\\.";
          };
        };

      # The refusals of `moduleImports` and `excludedDefaultModuleImports`
      # name a top configuration as one, with the `name` given to `mkLib`.
      "test: a top configuration refuses a moduleImports that returns no list, naming it as the top configuration" =
        let
          top = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "top-given";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
          };
        in
        {
          expr =
            builtins.attrNames
              (top.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: 3;
              }).checks.x86_64-linux;
          expectedError = {
            type = "ThrownError";
            msg = "the structural top configuration `top-given`, in `[^`]*` at line number [0-9]+: `moduleImports` is a function that receives the lib of the\\s+configuration and returns a list of registered modules, `moduleImports = lib: \\[ lib\\.caisson\\.modules\\.structural\\.<name> \\];`,\\s+but it returned an int\\.";
          };
        };

      "test: a nested configuration refuses an excludedDefaultModuleImports that returns no list, naming the configuration" =
        let
          setLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "excluded-given";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          top = setLib.caisson-core.finalizeTop (
            setLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    configModule = { ... }: { };
                    excludedDefaultModuleImports = _lib: 2;
                  };
                };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.moduleImports.selected true;
          expectedError = {
            type = "ThrownError";
            msg = "the nixos configuration `host`, in `[^`]*` at line number [0-9]+: `excludedDefaultModuleImports` is a function that receives the lib of the\\s+configuration and returns a list of registered modules, `excludedDefaultModuleImports = lib: \\[ lib\\.caisson\\.modules\\.nixos\\.<name> \\];`,\\s+but it returned an int\\.";
          };
        };

      # A selection takes the modules of the registry of its class. A
      # module of the registry of another class is refused with its
      # registry key, its class, and the class of the selection.
      "test: moduleImports refuses a registered module of another class" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                configModule = { ... }: { };
                moduleImports = lib: [
                  lib.caisson.modules.nixos.notes
                  lib.caisson.modules.structural.site
                ];
              };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.moduleImports.selected true;
          expectedError = {
            type = "ThrownError";
            msg = "the nixos configuration `host`, in `[^`]*` at line number [0-9]+: `moduleImports` selects the registered module `modules\\.structural\\.site`,\\s+a module of the class `structural`, and the selection takes modules of the class `nixos`\\.";
          };
        };

      "test: extraModuleImports refuses a registered module of another class" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                configModule = { ... }: { };
                extraModuleImports = lib: [ lib.caisson.modules.structural.site ];
              };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.value.config.notes true;
          expectedError = {
            type = "ThrownError";
            msg = "the nixos configuration `host`, in `[^`]*` at line number [0-9]+: `extraModuleImports` selects the registered module `modules\\.structural\\.site`,\\s+a module of the class `structural`, and the selection takes modules of the class `nixos`\\.";
          };
        };

      "test: an addition to the default selection refuses a registered module of another class" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.forChildren.extraDefaultModuleImports.nixos = lib: [
                lib.caisson.modules.structural.site
              ];
              caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                configModule = { ... }: { };
              };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.value.config.notes true;
          expectedError = {
            type = "ThrownError";
            msg = "the top configuration, in the inline module of the structural top configuration `class-selection`: `caisson\\.forChildren\\.extraDefaultModuleImports\\.nixos` selects the registered module `modules\\.structural\\.site`,\\s+a module of the class `structural`, and the selection takes modules of the class `nixos`\\.";
          };
        };

      # A key of an option keyed by the class of a configuration is the
      # class of the configurations of an integration. The structural
      # configuration `rack` misspells `nixos`, and refuses the key with
      # the option, the closest class, and the classes there are.
      "test: an addition to the default selection refuses a key that is not a class" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                configModule =
                  { ... }:
                  {
                    caisson.forChildren.extraDefaultModuleImports.nixso = lib: [ lib.caisson.modules.nixos.notes ];
                  };
              };
            }
          );
        in
        {
          expr = builtins.deepSeq top.children.structural.rack.value.config.caisson.forChildren true;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.forChildren\\.extraDefaultModuleImports` has the key `nixso`, in the inline module of the structural configuration `rack`, at children\\.structural\\.rack, and no integration evaluates configurations of that class, and no module is registered for it\\. The closest class is `nixos`\\. The classes are: .*nixos.*structural";
          };
        };

      # No configuration is of the class generic, though modules of that
      # class are registered. A key `generic` is refused with that
      # reason, with no closest class, and with the configuration whose
      # inline module sets it.
      "test: an addition to the default selection refuses the key generic as the class of no configuration" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                configModule =
                  { ... }:
                  {
                    caisson.forChildren.extraDefaultModuleImports.generic = lib: [ lib.caisson.modules.generic.shared ];
                  };
              };
            }
          );
        in
        {
          expr = builtins.deepSeq top.children.structural.rack.value.config.caisson.forChildren true;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.forChildren\\.extraDefaultModuleImports` has the key `generic`, in the inline module of the structural configuration `rack`, at children\\.structural\\.rack, and no configuration is of the class `generic`\\. A module of the class `generic` is taken in a configuration of any class, so add it under the class of the configurations it is for\\. The classes are: [a-zA-Z0-9, -]*nixos[a-zA-Z0-9, -]*\\.";
          };
        };

      # The refusal of the key generic in an exclusion says to exclude
      # the module under the class of the configurations it is
      # excluded from.
      "test: excludedDefaultModuleImports refuses the key generic and says to exclude under the configurations' class" =
        let
          top = classSelectionTop {
            caisson.forChildren.excludedDefaultModuleImports.generic = _: [ ];
          };
        in
        {
          expr = builtins.attrNames top.value.config.caisson.forChildren;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.forChildren\\.excludedDefaultModuleImports` has the key `generic`, in the inline module of the structural top configuration `[^`]*`, and no configuration is of the class `generic`\\. A module of the class `generic` is taken in a configuration of any class, so exclude it under the class of the configurations it is excluded from\\. The classes are: ";
          };
        };

      # The refusal of the key generic in a tag option says to name
      # the class of the configurations the tags are for, with no
      # reason about modules.
      "test: a tag option refuses the key generic with advice about tags" =
        let
          top = classSelectionTop {
            caisson.forChildren.extraDefaultTags.generic = [ "x" ];
          };
        in
        {
          expr = builtins.attrNames top.value.config.caisson.forChildren;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.forChildren\\.extraDefaultTags` has the key `generic`, in the inline module of the structural top configuration `[^`]*`, and no configuration is of the class `generic`, so name the class of the configurations the tags are for\\. The classes are: ";
          };
        };

      # The refusal of the key generic in `unsafeCrossChildReferences`
      # says to name the class of the configurations the setting is
      # for.
      "test: unsafeCrossChildReferences refuses the key generic with advice about the setting" =
        let
          top = classSelectionTop {
            caisson.forChildren.unsafeCrossChildReferences.generic = true;
          };
        in
        {
          expr = builtins.attrNames top.value.config.caisson.forChildren;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.forChildren\\.unsafeCrossChildReferences` has the key `generic`, in the inline module of the structural top configuration `[^`]*`, and no configuration is of the class `generic`, so name the class of the configurations the setting is for\\. The classes are: ";
          };
        };

      # An error of the module system about a definition in the inline
      # module of a configuration names that module as the inline
      # module of the configuration, with its path, as the refusal of a
      # key that is not a class does, for a NixOS, a structural and a
      # flake-parts configuration alike.
      "test: an undeclared option in the inline module of a NixOS configuration names the module" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                configModule = {
                  notez = [ "misspelled" ];
                };
              };
            }
          );
        in
        {
          expr = builtins.deepSeq top.children.system.x86_64-linux.children.nixos.host.value.config.notes true;
          expectedError = {
            type = "ThrownError";
            msg = "The option `notez' does not exist\\.(.|\n)*In `the inline module of the nixos configuration `host`, at children\\.system\\.x86_64-linux\\.children\\.nixos\\.host'";
          };
        };

      "test: an undeclared option in the inline module of a structural configuration names the module" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                configModule = {
                  misspeled = 1;
                };
              };
            }
          );
        in
        {
          expr = builtins.seq top.children.structural.rack.value.config true;
          expectedError = {
            type = "ThrownError";
            msg = "The option `misspeled' does not exist\\.(.|\n)*In `the inline module of the structural configuration `rack`, at children\\.structural\\.rack'";
          };
        };

      "test: an undeclared option in the inline module of a flake-parts configuration names the module" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.flake-parts.site = lib.caisson.flake-parts.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { ... }:
                  {
                    misspeled = 1;
                  };
              };
            }
          );
        in
        {
          expr = builtins.seq top.children.flake-parts.site.value.config true;
          expectedError = {
            type = "ThrownError";
            msg = "The option `misspeled' does not exist\\.(.|\n)*In `the inline module of the flake-parts configuration `site`, at children\\.flake-parts\\.site'";
          };
        };

      # An inline module in the curried form of a configuration file,
      # a function that returns a module function, is refused by the
      # module system as a value that does not look like a module.
      "test: a curried inline module of a NixOS configuration is refused as no module" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                configModule = _: { ... }: { notes = [ "curried" ]; };
              };
            }
          );
        in
        {
          expr = builtins.deepSeq top.children.system.x86_64-linux.children.nixos.host.value.config.notes true;
          expectedError = {
            type = "ThrownError";
            msg = "does not look like a module";
          };
        };

      "test: a curried inline module of a structural configuration is refused as no module" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                configModule = _: { ... }: { };
              };
            }
          );
        in
        {
          expr = builtins.seq top.children.structural.rack.value.config true;
          expectedError = {
            type = "ThrownError";
            msg = "does not look like a module";
          };
        };

      # The refusal of a key that is not a class in the inline module of
      # a NixOS configuration names the module as the errors of the
      # module system do.
      "test: the refusal of a key that is not a class names the inline module of a NixOS configuration" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                configModule = {
                  caisson.forChildren.extraDefaultModuleImports.generic = _lib: [ ];
                };
              };
            }
          );
        in
        {
          expr = builtins.deepSeq top.children.system.x86_64-linux.children.nixos.host.value.config.notes true;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.forChildren\\.extraDefaultModuleImports` has the key `generic`, in the inline module of the nixos configuration `host`, at children\\.system\\.x86_64-linux\\.children\\.nixos\\.host, and no configuration is of the class `generic`";
          };
        };

      # A key set in a file is refused with the file.
      "test: the refusal of a key that is not a class names the file that sets it" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                configModule = {
                  _file = "configs/structural/rack/default.nix";
                  caisson.forChildren.extraDefaultModuleImports.nixso = _lib: [ ];
                };
              };
            }
          );
        in
        {
          expr = builtins.deepSeq top.children.structural.rack.value.config.caisson.forChildren true;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.forChildren\\.extraDefaultModuleImports` has the key `nixso`, in `configs/structural/rack/default\\.nix`, and no integration";
          };
        };

      # Every option keyed by class refuses a key that is not a class,
      # in the configuration that sets it alone: the value of that
      # configuration fails, and its child configurations and the
      # configurations beside it evaluate. A key of `caisson.modules`
      # is a class that has a registered module.
      "test: an option keyed by class refuses a key that is not a class in its configuration alone" = {
        expr =
          let
            settings = {
              forChildren-extraDefaultModuleImports.caisson.forChildren.extraDefaultModuleImports.nixso =
                _lib: [ ];
              forChildren-unsafeCrossChildReferences.caisson.forChildren.unsafeCrossChildReferences.nixso = true;
              forNearestChildren-extraDefaultModuleImports.caisson.forNearestChildren.extraDefaultModuleImports.nixso =
                _lib: [ ];
              forNearestChildren-unsafeCrossChildReferences.caisson.forNearestChildren.unsafeCrossChildReferences.nixso =
                true;
              forDirectChildren-extraDefaultModuleImports.caisson.forDirectChildren.extraDefaultModuleImports.nixso =
                _lib: [ ];
              forDirectChildren-unsafeCrossChildReferences.caisson.forDirectChildren.unsafeCrossChildReferences.nixso =
                true;
              modules.caisson.modules.nixso.export.enabled = false;
              # A key that is a class, under `mkIf`, for comparison.
              accepted = {
                caisson.forChildren.extraDefaultModuleImports = lib.mkIf true {
                  nixos = _lib: [ ];
                };
              };
            };
            top = classSelectionTop (
              { lib, ... }:
              {
                caisson.children.structural = builtins.mapAttrs (
                  _: setting:
                  lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        imports = [ setting ];
                        caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                          configModule = { ... }: { };
                        };
                      };
                  }
                ) settings;
              }
            );
          in
          builtins.mapAttrs (
            name: _:
            let
              rack = top.children.structural.${name};
            in
            {
              value = (builtins.tryEval (builtins.deepSeq rack.value.config.caisson.forChildren true)).success;
              host =
                (builtins.tryEval (
                  builtins.deepSeq rack.children.system.x86_64-linux.children.nixos.host.value.config.caisson.forChildren true
                )).success;
            }
          ) settings;
        expected =
          let
            refused = {
              value = false;
              host = true;
            };
          in
          {
            forChildren-extraDefaultModuleImports = refused;
            forChildren-unsafeCrossChildReferences = refused;
            forNearestChildren-extraDefaultModuleImports = refused;
            forNearestChildren-unsafeCrossChildReferences = refused;
            forDirectChildren-extraDefaultModuleImports = refused;
            forDirectChildren-unsafeCrossChildReferences = refused;
            modules = refused;
            accepted = {
              value = true;
              host = true;
            };
          };
      };

      # A module of the class generic states no class, so a selection of
      # any class takes it.
      "test: every selection takes a registered module of the class generic" = {
        expr =
          let
            top = classSelectionTop (
              { lib, ... }:
              {
                caisson.forChildren.extraDefaultModuleImports.nixos = lib: [
                  lib.caisson.modules.nixos.notes
                  lib.caisson.modules.generic.shared
                ];
                caisson.children.nixos.defaulted = lib.caisson.nixos.mkConfiguration {
                  configModule = { ... }: { };
                };
                caisson.children.nixos.given = lib.caisson.nixos.mkConfiguration {
                  configModule = { ... }: { };
                  moduleImports = lib: [
                    lib.caisson.modules.nixos.notes
                    lib.caisson.modules.generic.shared
                  ];
                };
                caisson.children.nixos.added = lib.caisson.nixos.mkConfiguration {
                  configModule = { ... }: { };
                  moduleImports = lib: [ lib.caisson.modules.nixos.notes ];
                  extraModuleImports = lib: [ lib.caisson.modules.generic.shared ];
                };
              }
            );
            notesOf =
              name:
              builtins.sort builtins.lessThan
                top.children.system.x86_64-linux.children.nixos.${name}.value.config.notes;
          in
          {
            defaulted = notesOf "defaulted";
            given = notesOf "given";
            added = notesOf "added";
          };
        expected = {
          defaulted = [
            "generic"
            "nixos"
          ];
          given = [
            "generic"
            "nixos"
          ];
          added = [
            "generic"
            "nixos"
          ];
        };
      };

      # The additions a configuration gives are those of the value of
      # its option: the definitions of the highest priority alone, in
      # the order `mkOrder` sorts them, and none where an `mkIf` is
      # false. A child configuration gets what `config` reports for the
      # configuration above it.
      "test: additions to the default selection follow definition priorities" =
        let
          priorityLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "priority-defaults";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
            modules = lib: {
              nixos = {
                a = lib.caisson.nixos.mkModule ({ ... }: { });
                b = lib.caisson.nixos.mkModule ({ ... }: { });
                c = lib.caisson.nixos.mkModule ({ ... }: { });
              };
            };
          };
          # The registry keys of the modules selected for a NixOS
          # configuration nested in a structural configuration that
          # imports the modules `modules` returns for its lib.
          selectedUnder =
            modules:
            let
              top = priorityLib.caisson-core.finalizeTop (
                priorityLib.caisson.structural.mkConfiguration {
                  moduleImports = _lib: [ ];
                  configModule =
                    { lib, ... }:
                    {
                      imports = modules lib;
                      caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                        configModule = { ... }: { };
                      };
                    };
                }
              );
            in
            top.children.system.x86_64-linux.children.nixos.host.moduleImports.selected;
          a = lib: [ lib.caisson.modules.nixos.a ];
          b = lib: [ lib.caisson.modules.nixos.b ];
          c = lib: [ lib.caisson.modules.nixos.c ];
        in
        {
          expr = {
            mkDefault = selectedUnder (lib: [
              { caisson.forChildren.extraDefaultModuleImports.nixos = lib.mkDefault a; }
              { caisson.forChildren.extraDefaultModuleImports.nixos = b; }
            ]);
            mkForce = selectedUnder (lib: [
              { caisson.forChildren.extraDefaultModuleImports.nixos = lib.mkForce a; }
              { caisson.forChildren.extraDefaultModuleImports.nixos = b; }
            ]);
            mkIf = selectedUnder (lib: [
              { caisson.forChildren.extraDefaultModuleImports.nixos = lib.mkIf false a; }
              { caisson.forChildren.extraDefaultModuleImports.nixos = b; }
            ]);
            mkOrder = selectedUnder (lib: [
              { caisson.forChildren.extraDefaultModuleImports.nixos = a; }
              { caisson.forChildren.extraDefaultModuleImports.nixos = lib.mkAfter b; }
              { caisson.forChildren.extraDefaultModuleImports.nixos = lib.mkBefore c; }
            ]);
            nearest = selectedUnder (lib: [
              { caisson.forNearestChildren.extraDefaultModuleImports.nixos = lib.mkForce a; }
              { caisson.forNearestChildren.extraDefaultModuleImports.nixos = b; }
            ]);
            direct = selectedUnder (lib: [
              { caisson.forDirectChildren.extraDefaultModuleImports.nixos = lib.mkDefault a; }
              { caisson.forDirectChildren.extraDefaultModuleImports.nixos = b; }
            ]);
          };
          expected = {
            mkDefault = [ "modules.nixos.b" ];
            mkForce = [ "modules.nixos.a" ];
            mkIf = [ "modules.nixos.b" ];
            mkOrder = [
              "modules.nixos.c"
              "modules.nixos.a"
              "modules.nixos.b"
            ];
            nearest = [ "modules.nixos.a" ];
            direct = [ "modules.nixos.b" ];
          };
        };

      # The account of the default selection lists the additions given
      # through `caisson.forChildren`, then those given through
      # `caisson.forNearestChildren`, marked `nearest = true`, then those
      # given through `caisson.forDirectChildren`, marked `direct = true`.
      "test: the default account marks nearest and direct additions" =
        let
          accountLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "account-markers";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
            modules = lib: {
              nixos = {
                every = lib.caisson.nixos.mkModule ({ ... }: { });
                nearest = lib.caisson.nixos.mkModule ({ ... }: { });
                direct = lib.caisson.nixos.mkModule ({ ... }: { });
              };
            };
          };
          top = accountLib.caisson-core.finalizeTop (
            accountLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.forDirectChildren.extraDefaultModuleImports.nixos = lib: [
                    lib.caisson.modules.nixos.direct
                  ];
                  caisson.forNearestChildren.extraDefaultModuleImports.nixos = lib: [
                    lib.caisson.modules.nixos.nearest
                  ];
                  caisson.forChildren.extraDefaultModuleImports.nixos = lib: [ lib.caisson.modules.nixos.every ];
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    configModule = { ... }: { };
                  };
                };
            }
          );
        in
        {
          expr = builtins.map (
            entry:
            builtins.removeAttrs entry [
              "file"
              "level"
              "project"
            ]
          ) top.children.system.x86_64-linux.children.nixos.host.moduleImports.default;
          expected = [
            { key = "modules.nixos.every"; }
            {
              key = "modules.nixos.nearest";
              nearest = true;
            }
            {
              key = "modules.nixos.direct";
              direct = true;
            }
          ];
        };

      # A structural configuration is no level for
      # `caisson.forDirectChildren`: what the top configuration gives its
      # direct NixOS children reaches a NixOS configuration declared in
      # a structural configuration that the top configuration declares, and
      # the additions of that structural configuration follow. The
      # structural configuration gets none of the additions for its
      # class. A NixOS configuration nested in that NixOS configuration
      # is no direct child.
      "test: direct additions pass through structural configurations" =
        let
          passLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "direct-through-structural";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
            modules = lib: {
              nixos = {
                site = lib.caisson.nixos.mkModule ({ ... }: { });
                rack = lib.caisson.nixos.mkModule ({ ... }: { });
              };
              structural.grouping = lib.caisson.structural.mkModule ({ ... }: { });
            };
          };
          top = passLib.caisson-core.finalizeTop (
            passLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.forDirectChildren.extraDefaultModuleImports.nixos = lib: [
                    lib.caisson.modules.nixos.site
                  ];
                  caisson.forDirectChildren.extraDefaultModuleImports.structural = lib: [
                    lib.caisson.modules.structural.grouping
                  ];
                  caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forDirectChildren.extraDefaultModuleImports.nixos = lib: [
                          lib.caisson.modules.nixos.rack
                        ];
                        caisson.children.nixos.node = lib.caisson.nixos.mkConfiguration {
                          configModule =
                            { lib, ... }:
                            {
                              caisson.children.nixos.guest = lib.caisson.nixos.mkConfiguration {
                                configModule = { ... }: { };
                              };
                            };
                        };
                      };
                  };
                };
            }
          );
          rack = top.children.structural.rack;
          node = rack.children.system.x86_64-linux.children.nixos.node;
          guest = node.children.system.x86_64-linux.children.nixos.guest;
        in
        {
          expr = {
            rack = rack.moduleImports.selected;
            node = node.moduleImports.selected;
            levels = builtins.map (entry: entry.level) node.moduleImports.default;
            guest = guest.moduleImports.selected;
          };
          expected = {
            rack = [ ];
            node = [
              "modules.nixos.site"
              "modules.nixos.rack"
            ];
            levels = [
              [ ]
              [
                {
                  type = "structural";
                  name = "rack";
                }
              ]
            ];
            guest = [ ];
          };
        };

      # Where the parent of a configuration is structural, the
      # configurations above it add for its direct children too, up to
      # and including the first that is not structural, or up to the
      # top configuration. Their entries come before the parent's entries,
      # with the entries of the configuration furthest up first.
      "test: forDirectChildren additions through a structural parent list the levels furthest up first" =
        let
          orderLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "direct-order";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
            modules = lib: {
              nixos.default = lib.caisson.nixos.mkModule ({ ... }: { });
              nixos.fromTop = lib.caisson.nixos.mkModule ({ ... }: { });
              nixos.fromG = lib.caisson.nixos.mkModule ({ ... }: { });
            };
          };
          top = orderLib.caisson-core.finalizeTop (
            orderLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.forDirectChildren.extraDefaultModuleImports.nixos = lib: [
                    lib.caisson.modules.nixos.fromTop
                  ];
                  caisson.children.structural.g = lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forDirectChildren.extraDefaultModuleImports.nixos = lib: [
                          lib.caisson.modules.nixos.fromG
                        ];
                        caisson.children.nixos.b = lib.caisson.nixos.mkConfiguration {
                          configModule = { ... }: { };
                        };
                      };
                  };
                };
            }
          );
          b = top.children.structural.g.children.system.x86_64-linux.children.nixos.b;
        in
        {
          expr = {
            keys = builtins.map (entry: entry.key) b.moduleImports.default;
            levels = builtins.map (entry: entry.level) b.moduleImports.default;
            direct = builtins.map (entry: entry.direct or null) b.moduleImports.default;
          };
          expected = {
            keys = [
              "modules.nixos.default"
              "modules.nixos.fromTop"
              "modules.nixos.fromG"
            ];
            levels = [
              null
              [ ]
              [
                {
                  name = "g";
                  type = "structural";
                }
              ]
            ];
            direct = [
              null
              true
              true
            ];
          };
        };

      # `excludedDefaultModuleImports` removes registered modules from
      # the default selection, matched by registry key, so they never
      # enter the evaluation. On `mkConfiguration` it applies to that
      # configuration alone: a module its parent forwards is excluded
      # there and kept in its siblings. Through `caisson.forChildren` it
      # applies to the whole subtree of the configuration that sets it,
      # through `caisson.forNearestChildren` to the nearest
      # configurations of the class, and through
      # `caisson.forDirectChildren` to the direct children. Excluding a
      # module the default does not hold is no error, and
      # `extraModuleImports` adds an excluded module back. A
      # configuration that passes `moduleImports` gets what it selects,
      # and no exclusion applies to it. The account lists the entries
      # that an exclusion removed from the default, each once, whatever
      # the act.
      "test: excludedDefaultModuleImports removes modules from the default selection" =
        let
          notesOption = {
            key = "test-notes-option";
            imports = [
              (
                { lib, ... }:
                {
                  options.notes = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [ ];
                  };
                }
              )
            ];
          };
          noted = note: {
            imports = [ notesOption ];
            config.notes = [ note ];
          };
          excludingLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "excluding-defaults";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
            modules = lib: {
              nixos = {
                site = lib.caisson.nixos.mkModule ({ ... }: noted "site");
                spare = lib.caisson.nixos.mkModule ({ ... }: noted "spare");
                near = lib.caisson.nixos.mkModule ({ ... }: noted "near");
                direct = lib.caisson.nixos.mkModule ({ ... }: noted "direct");
                unused = lib.caisson.nixos.mkModule ({ ... }: noted "unused");
              };
            };
          };
          host =
            lib: extra:
            lib.caisson.nixos.mkConfiguration (
              {
                configModule = {
                  imports = [ notesOption ];
                };
              }
              // extra
            );
          top = excludingLib.caisson-core.finalizeTop (
            excludingLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.forChildren.extraDefaultModuleImports.nixos = lib: [
                    lib.caisson.modules.nixos.site
                    lib.caisson.modules.nixos.spare
                  ];
                  caisson.children.nixos.kept = host lib { };
                  caisson.children.nixos.dropped = host lib {
                    excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixos.site ];
                  };
                  caisson.children.nixos.absent = host lib {
                    excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixos.unused ];
                  };
                  caisson.children.nixos.back = host lib {
                    excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixos.site ];
                    extraModuleImports = lib: [ lib.caisson.modules.nixos.site ];
                  };
                  caisson.children.nixos.reset = host lib {
                    moduleImports = lib: [ lib.caisson.modules.nixos.site ];
                    excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixos.site ];
                  };
                  caisson.children.nixos.twice = host lib {
                    excludedDefaultModuleImports = lib: [
                      lib.caisson.modules.nixos.site
                      lib.caisson.modules.nixos.site
                    ];
                  };
                  caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forChildren.excludedDefaultModuleImports.nixos = lib: [
                          lib.caisson.modules.nixos.spare
                        ];
                        caisson.forNearestChildren.extraDefaultModuleImports.nixos = lib: [
                          lib.caisson.modules.nixos.near
                          lib.caisson.modules.nixos.direct
                        ];
                        caisson.forDirectChildren.excludedDefaultModuleImports.nixos = lib: [
                          lib.caisson.modules.nixos.direct
                        ];
                        caisson.children.nixos.inner = lib.caisson.nixos.mkConfiguration {
                          configModule =
                            { lib, ... }:
                            {
                              caisson.forNearestChildren.excludedDefaultModuleImports.nixos = lib: [
                                lib.caisson.modules.nixos.site
                              ];
                              caisson.children.nixos.deeper = host lib { };
                            };
                        };
                      };
                  };
                };
            }
          );
          nixos = top.children.system.x86_64-linux.children.nixos;
          inner = top.children.structural.group.children.system.x86_64-linux.children.nixos.inner;
          deeper = inner.children.system.x86_64-linux.children.nixos.deeper;
          notesOf = manifest: builtins.sort builtins.lessThan manifest.value.config.notes;
        in
        {
          expr = {
            kept = notesOf nixos.kept;
            dropped = notesOf nixos.dropped;
            absent = notesOf nixos.absent;
            back = notesOf nixos.back;
            reset = notesOf nixos.reset;
            inner = notesOf inner;
            deeper = notesOf deeper;
            droppedAccount = {
              default = builtins.map (entry: entry.key) nixos.dropped.moduleImports.default;
              excluded = nixos.dropped.moduleImports.excluded;
            };
            absentAccount = nixos.absent.moduleImports.excluded;
            resetAccount = {
              default = builtins.map (entry: entry.key) nixos.reset.moduleImports.default;
              excluded = nixos.reset.moduleImports.excluded;
            };
            twiceAccount = nixos.twice.moduleImports.excluded;
          };
          expected = {
            kept = [
              "site"
              "spare"
            ];
            dropped = [ "spare" ];
            absent = [
              "site"
              "spare"
            ];
            back = [
              "site"
              "spare"
            ];
            reset = [ "site" ];
            inner = [
              "near"
              "site"
            ];
            deeper = [ ];
            droppedAccount = {
              default = [ "modules.nixos.spare" ];
              excluded = [
                {
                  key = "modules.nixos.site";
                  level = null;
                  file = null;
                  project = null;
                }
              ];
            };
            # An exclusion that matches no entry of the default is not
            # listed.
            absentAccount = [ ];
            # The account is recorded whatever the act.
            resetAccount = {
              default = [ "modules.nixos.spare" ];
              excluded = [
                {
                  key = "modules.nixos.site";
                  level = null;
                  file = null;
                  project = null;
                }
              ];
            };
            # An entry excluded twice is listed once.
            twiceAccount = [
              {
                key = "modules.nixos.site";
                level = null;
                file = null;
                project = null;
              }
            ];
          };
        };

      # An exclusion is matched by registry key, so it holds registry
      # entries alone. A module with no registry key, an inline module,
      # given in the `excludedDefaultModuleImports` argument is refused,
      # and the message names the class, the argument, and the file and
      # line number of the argument.
      "test: an exclusion refuses an inline module" =
        let
          inlineLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "inline-exclusion";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          top = inlineLib.caisson-core.finalizeTop (
            inlineLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    excludedDefaultModuleImports = _lib: [ { } ];
                    configModule = { ... }: { };
                  };
                };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.moduleImports.selected true;
          expectedError = {
            type = "ThrownError";
            msg = "The exclusions from the default selection of the nixos class hold a module with no\\s+registry key, given in `excludedDefaultModuleImports`, in `[^`]*` at line number [0-9]+\\.";
          };
        };

      # In the `excluded` account of a configuration with a keyless
      # exclusion and a keyed one, the keyed entry reads its key.
      "test: a keyed entry of the excluded account beside a refused exclusion reads its key" = {
        expr = (builtins.elemAt keylessAndKeyedExclusions 1).key;
        expected = "modules.nixos.notes";
      };

      # In the same account, the entry of the keyless exclusion fails
      # with its refusal where it is read.
      "test: the entry of a refused exclusion in the excluded account fails with its refusal" = {
        expr = (builtins.elemAt keylessAndKeyedExclusions 0).key;
        expectedError = {
          type = "ThrownError";
          msg = "The exclusions from the default selection of the nixos class hold a module with no\\s+registry key, given in `excludedDefaultModuleImports`, in `[^`]*` at line number [0-9]+\\.";
        };
      };

      # A refused exclusion fails the outputs of a configuration that
      # passes `moduleImports` too, as its account does, whatever the
      # act.
      "test: an exclusion beside moduleImports refuses an inline module in the outputs" =
        let
          inlineLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "inline-exclusion-reset";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          top = inlineLib.caisson-core.finalizeTop (
            inlineLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    moduleImports = _lib: [ ];
                    excludedDefaultModuleImports = _lib: [ { } ];
                    configModule = { ... }: { };
                  };
                };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq (builtins.attrNames host.value.config.caisson) true;
          expectedError = {
            type = "ThrownError";
            msg = "with no\\s+registry key";
          };
        };

      # A module with no registry key that a parent adds to the
      # default selection fails the outputs of a child that passes
      # `moduleImports` too, as its account does, whatever the act.
      "test: an addition beside moduleImports refuses an inline module in the outputs" =
        let
          inlineLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "inline-addition-reset";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          top = inlineLib.caisson-core.finalizeTop (
            inlineLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.forChildren.extraDefaultModuleImports.nixos = _lib: [ { } ];
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    moduleImports = _lib: [ ];
                    configModule = { ... }: { };
                  };
                };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq (builtins.attrNames host.value.config.caisson) true;
          expectedError = {
            type = "ThrownError";
            msg = "The default selection of the nixos class holds a module with no registry key";
          };
        };

      # An exclusion names a registry entry by attribute, so an
      # exclusion that names no entry fails where the attribute is
      # read, as any missing attribute does.
      "test: an exclusion that names no registry entry fails on the attribute" =
        let
          typoLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "typo-exclusion";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
            modules = lib: {
              nixos.site = lib.caisson.nixos.mkModule ({ ... }: { });
            };
          };
          top = typoLib.caisson-core.finalizeTop (
            typoLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixos.sitee ];
                    configModule = { ... }: { };
                  };
                };
            }
          );
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = builtins.deepSeq host.moduleImports.selected true;
          expectedError = {
            type = "EvalError";
            msg = "attribute '[^']*sitee[^']*' missing";
          };
        };

      # An exclusion is matched by registry key, and the key of a
      # module registered in another class matches no entry of the
      # default. Such an exclusion, given in the argument or in a
      # container of the configuration above, excludes nothing.
      "test: an exclusion of a module registered in another class excludes nothing" =
        let
          crossLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "cross-class-exclusion";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
            modules = lib: {
              nixos.gaming = lib.caisson.nixos.mkModule ({ ... }: { });
              structural.spare = lib.caisson.structural.mkModule ({ ... }: { });
            };
          };
          top = crossLib.caisson-core.finalizeTop (
            crossLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.forChildren.excludedDefaultModuleImports.nixos = lib: [
                    lib.caisson.modules.structural.spare
                  ];
                  caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                    excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixos.gaming ];
                  };
                  caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                    configModule = { ... }: { };
                  };
                };
            }
          );
          rack = top.children.structural.rack;
          host = top.children.system.x86_64-linux.children.nixos.host;
        in
        {
          expr = {
            rack = builtins.map (entry: entry.key) rack.moduleImports.excluded;
            host = builtins.map (entry: entry.key) host.moduleImports.excluded;
            rackValue = builtins.isList (builtins.attrNames rack.value.config.caisson);
            hostSelected = builtins.deepSeq host.moduleImports.selected true;
          };
          expected = {
            rack = [ ];
            host = [ ];
            rackValue = true;
            hostSelected = true;
          };
        };

      # The tags of a configuration are managed as its module
      # selection is. `extraDefaultTags` of `caisson.forChildren`
      # applies to every configuration of the class nested in the
      # configuration that sets it, that of `caisson.forNearestChildren`
      # to the nearest of the class, and that of
      # `caisson.forDirectChildren` to the direct children, through
      # structural configurations. `excludedDefaultTags` of each
      # applies to the same configurations. On `mkConfiguration`, `tags`
      # replaces the default tags, `extraTags` adds to them, and
      # `excludedDefaultTags` removes an inherited tag. Excluding a tag
      # that the defaults do not hold is no error, and a tag that
      # `extraTags` adds is kept where an exclusion names it. Each
      # configuration records its tags in its `declaration`.
      "test: the tag options of a parent and the tag arguments of a constructor set the tags of a configuration" =
        let
          taggingLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "tagging";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          host =
            lib: extra:
            lib.caisson.nixos.mkConfiguration (
              {
                configModule = { ... }: { };
              }
              // extra
            );
          top = taggingLib.caisson-core.finalizeTop (
            taggingLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.forChildren.extraDefaultTags.nixos = [ "every" ];
                  caisson.forNearestChildren.extraDefaultTags.nixos = [ "nearest" ];
                  caisson.forDirectChildren.extraDefaultTags.nixos = [ "direct" ];
                  caisson.children.nixos.plain = host lib {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.children.nixos.inner = host lib { };
                      };
                  };
                  caisson.children.nixos.chosen = host lib { tags = [ "chosen" ]; };
                  caisson.children.nixos.extended = host lib { extraTags = [ "more" ]; };
                  caisson.children.nixos.excluding = host lib {
                    excludedDefaultTags = [
                      "every"
                      "absent"
                    ];
                  };
                  # A subtree exclusion, which applies to the whole subtree.
                  caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forChildren.excludedDefaultTags.nixos = [ "every" ];
                        caisson.children.nixos.grouped = host lib {
                          configModule =
                            { lib, ... }:
                            {
                              caisson.children.nixos.below = host lib { };
                            };
                        };
                        # `extraTags` keeps a tag that an exclusion names.
                        caisson.children.nixos.readded = host lib { extraTags = [ "every" ]; };
                      };
                  };
                  # A direct exclusion, which applies to the direct
                  # children alone.
                  caisson.children.structural.shelf = lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forDirectChildren.excludedDefaultTags.nixos = [ "every" ];
                        caisson.children.nixos.shelved = host lib {
                          configModule =
                            { lib, ... }:
                            {
                              caisson.children.nixos.below = host lib { };
                            };
                        };
                      };
                  };
                  # A nearest exclusion, which applies to the nearest
                  # configurations of the class alone.
                  caisson.children.nixos.outer = host lib {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forNearestChildren.excludedDefaultTags.nixos = [ "every" ];
                        caisson.children.nixos.middle = host lib {
                          configModule =
                            { lib, ... }:
                            {
                              caisson.children.nixos.below = host lib { };
                            };
                        };
                      };
                  };
                };
            }
          );
          nixosOf = manifest: manifest.children.system.x86_64-linux.children.nixos;
          tagsOf = manifest: manifest.declaration.tags;
          nixos = nixosOf top;
          grouped = (nixosOf top.children.structural.group).grouped;
          shelved = (nixosOf top.children.structural.shelf).shelved;
          middle = (nixosOf nixos.outer).middle;
        in
        {
          expr = {
            plain = tagsOf nixos.plain;
            inner = tagsOf (nixosOf nixos.plain).inner;
            chosen = tagsOf nixos.chosen;
            extended = tagsOf nixos.extended;
            excluding = tagsOf nixos.excluding;
            grouped = tagsOf grouped;
            groupedBelow = tagsOf (nixosOf grouped).below;
            readded = tagsOf (nixosOf top.children.structural.group).readded;
            shelved = tagsOf shelved;
            shelvedBelow = tagsOf (nixosOf shelved).below;
            outer = tagsOf nixos.outer;
            middle = tagsOf middle;
            middleBelow = tagsOf (nixosOf middle).below;
          };
          expected = {
            plain = [
              "direct"
              "every"
              "nearest"
            ];
            inner = [ "every" ];
            chosen = [ "chosen" ];
            extended = [
              "direct"
              "every"
              "more"
              "nearest"
            ];
            excluding = [
              "direct"
              "nearest"
            ];
            grouped = [
              "direct"
              "nearest"
            ];
            groupedBelow = [ ];
            readded = [
              "direct"
              "every"
              "nearest"
            ];
            shelved = [
              "direct"
              "nearest"
            ];
            shelvedBelow = [ "every" ];
            outer = [
              "direct"
              "every"
              "nearest"
            ];
            middle = [ ];
            middleBelow = [ "every" ];
          };
        };

      # A tag argument that is a list with an element that is not a
      # string is refused, and the message names the position and the
      # type of the first such element.
      "test: the tags argument refuses an element that is not a string" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                tags = [
                  "web"
                  1
                ];
              };
            }
          );
        in
        {
          expr = top.children.structural.rack.declaration.tags;
          expectedError = {
            type = "ThrownError";
            msg = "The `tags` argument of a structural configuration, in `[^`]*` at line number [0-9]+, is a list of strings, but\\s+its element number 2 is of type `int`\\.";
          };
        };

      "test: the extraTags argument refuses an element that is not a string" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                extraTags = [
                  "web"
                  1
                ];
              };
            }
          );
        in
        {
          expr = top.children.structural.rack.declaration.tags;
          expectedError = {
            type = "ThrownError";
            msg = "The `extraTags` argument of a structural configuration, in `[^`]*` at line number [0-9]+, is a list of strings, but\\s+its element number 2 is of type `int`\\.";
          };
        };

      "test: the excludedDefaultTags argument refuses an element that is not a string" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                excludedDefaultTags = [
                  "web"
                  1
                ];
              };
            }
          );
        in
        {
          expr = top.children.structural.rack.declaration.tags;
          expectedError = {
            type = "ThrownError";
            msg = "The `excludedDefaultTags` argument of a structural configuration, in `[^`]*` at line number [0-9]+, is a list of strings, but\\s+its element number 2 is of type `int`\\.";
          };
        };

      # A tag argument that is not a list is refused with its type.
      "test: the tags argument refuses a value that is not a list" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                tags = "web";
              };
            }
          );
        in
        {
          expr = top.children.structural.rack.declaration.tags;
          expectedError = {
            type = "ThrownError";
            msg = "The `tags` argument of a structural configuration, in `[^`]*` at line number [0-9]+, is a list of strings, but\\s+it is of type `string`\\.";
          };
        };

      # Beside `tags`, the `excludedDefaultTags` argument removes
      # nothing and is checked.
      "test: the excludedDefaultTags argument is checked beside tags" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                tags = [ "web" ];
                excludedDefaultTags = "base";
              };
            }
          );
        in
        {
          expr = top.children.structural.rack.declaration.tags;
          expectedError = {
            type = "ThrownError";
            msg = "The `excludedDefaultTags` argument of a structural configuration, in `[^`]*` at line number [0-9]+, is a list of strings";
          };
        };

      # A tag argument is needed neither to find the configurations
      # nor to evaluate one, so a refused tag argument is confined as
      # a refused module selection is: each value read from the
      # outputs of the configuration fails with the refusal, which
      # names the argument, the class, and the file and line number of
      # the argument.
      "test: a tags argument that is not a list of strings fails the configuration's outputs" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                tags = [
                  "web"
                  1
                ];
              };
            }
          );
        in
        {
          expr = builtins.attrNames top.children.structural.rack.value.config.caisson;
          expectedError = {
            type = "ThrownError";
            msg = "The `tags` argument of a structural configuration, in `[^`]*` at line number [0-9]+, is a list of strings, but\\s+its element number 2 is of type `int`";
          };
        };

      "test: an extraTags argument that is not a list of strings fails the configuration's outputs" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                extraTags = [ 1 ];
              };
            }
          );
        in
        {
          expr = builtins.attrNames top.children.structural.rack.value.config.caisson;
          expectedError = {
            type = "ThrownError";
            msg = "The `extraTags` argument of a structural configuration, in `[^`]*` at line number [0-9]+, is a list of strings, but\\s+its element number 1 is of type `int`";
          };
        };

      "test: an excludedDefaultTags argument that is not a list of strings fails the configuration's outputs" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                excludedDefaultTags = "web";
              };
            }
          );
        in
        {
          expr = builtins.attrNames top.children.structural.rack.value.config.caisson;
          expectedError = {
            type = "ThrownError";
            msg = "The `excludedDefaultTags` argument of a structural configuration, in `[^`]*` at line number [0-9]+, is a list of strings, but\\s+it is of type `string`";
          };
        };

      # A NixOS configuration gets its modules through the module
      # list the nixos integration composes, which holds the refusal
      # of a tag argument too.
      "test: a tags argument of a NixOS configuration that is not a list of strings fails its outputs" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                tags = [ 1 ];
              };
            }
          );
        in
        {
          expr = builtins.attrNames top.children.system.x86_64-linux.children.nixos.host.value.config.caisson;
          expectedError = {
            type = "ThrownError";
            msg = "The `tags` argument of a nixos configuration, in `[^`]*` at line number [0-9]+, is a list of strings, but\\s+its element number 1 is of type `int`";
          };
        };

      # The refusal of a tag argument fails only the outputs of the
      # configuration that passes it: the outputs of its parent and of
      # its siblings evaluate.
      "test: a refused tags argument does not fail the outputs of the parent or a sibling" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                tags = [
                  "web"
                  1
                ];
              };
              caisson.children.structural.shelf = lib.caisson.structural.mkConfiguration { };
            }
          );
        in
        {
          expr = {
            top = builtins.isList (builtins.attrNames top.value.config.caisson);
            sibling = builtins.isList (builtins.attrNames top.children.structural.shelf.value.config.caisson);
          };
          expected = {
            top = true;
            sibling = true;
          };
        };

      # The `moduleImports` account is the account of the module
      # selection, which a refused tag argument does not fail.
      "test: a refused tags argument does not fail the moduleImports account" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                tags = [
                  "web"
                  1
                ];
              };
            }
          );
        in
        {
          expr = builtins.deepSeq top.children.structural.rack.moduleImports.selected true;
          expected = true;
        };

      # Each declared child has a declaration, the inputs of its
      # evaluation, apart from its evaluation. The parent reads the
      # declarations of its children in its full evaluation, as
      # `childDeclarations` of its manifest, without evaluating them,
      # so a child whose evaluation throws does not stop it. A child
      # reads its declaration and the declarations of its siblings,
      # from its parent, the childless manifest. A child evaluated per
      # system reads them from the parent of its system,
      # `directParent`.
      "test: a parent gathers its children by tag from their declarations" =
        let
          declaringLib = caisson.mkLib {
            dependencies = dependenciesWithNixos;
            name = "declaring";
            defaultEcosystemSrc = nixosEcosystemSrc;
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
            };
          };
          readOption =
            { lib, ... }:
            {
              options.read = lib.mkOption {
                type = lib.types.raw;
                default = null;
              };
            };
          top = declaringLib.caisson-core.finalizeTop (
            declaringLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  imports = [ readOption ];
                  read = builtins.attrNames (
                    lib.filterAttrs (
                      _: declaration: builtins.elem "web" declaration.tags
                    ) lib.caisson-core.evalManifest.childDeclarations.structural
                  );
                  caisson.children.structural = {
                    front = lib.caisson.structural.mkConfiguration {
                      tags = [ "web" ];
                      configModule = { ... }: { };
                    };
                    broken = lib.caisson.structural.mkConfiguration {
                      extraTags = [ "web" ];
                      configModule = _: throw "the evaluation of broken";
                    };
                    store = lib.caisson.structural.mkConfiguration {
                      tags = [ "db" ];
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ readOption ];
                          read = {
                            self = lib.caisson-core.evalManifest.declaration.tags;
                            siblings = builtins.mapAttrs (
                              _: declaration: declaration.tags
                            ) lib.caisson-core.evalManifest.parent.childDeclarations.structural;
                          };
                        };
                    };
                  };
                  # A child evaluated per system, whose parent is a
                  # system, reads the declarations of its siblings
                  # through `directParent`, by system.
                  caisson.children.nixos.peer = lib.caisson.nixos.mkConfiguration {
                    tags = [ "peer" ];
                    configModule =
                      { lib, ... }:
                      {
                        imports = [ readOption ];
                        read =
                          let
                            declarations = lib.caisson-core.evalManifest.parent.directParent.childDeclarations;
                          in
                          {
                            nixos = builtins.mapAttrs (_: bySystem: bySystem.x86_64-linux.tags) declarations.nixos;
                            structural = builtins.mapAttrs (_: declaration: declaration.tags) declarations.structural;
                          };
                      };
                  };
                };
            }
          );
          broken = top.children.structural.broken;
        in
        {
          expr = {
            gathered = top.value.config.read;
            store = top.children.structural.store.value.config.read;
            peer = top.children.system.x86_64-linux.children.nixos.peer.value.config.read;
            brokenEvaluates = (builtins.tryEval (builtins.deepSeq broken.value.config null)).success;
            brokenDeclaration = {
              inherit (broken.declaration) name type tags;
              args = builtins.attrNames broken.declaration.args;
              childDeclarations = top.childDeclarations.structural.broken.tags;
            };
          };
          expected = {
            gathered = [
              "broken"
              "front"
            ];
            store = {
              self = [ "db" ];
              siblings = {
                broken = [ "web" ];
                front = [ "web" ];
                store = [ "db" ];
              };
            };
            peer = {
              nixos.peer = [ "peer" ];
              structural = {
                broken = [ "web" ];
                front = [ "web" ];
                store = [ "db" ];
              };
            };
            brokenEvaluates = false;
            brokenDeclaration = {
              name = "broken";
              type = "structural";
              tags = [ "web" ];
              args = [
                "configModule"
                "extraTags"
              ];
              childDeclarations = [ "web" ];
            };
          };
        };

      # A child entry under `mkIf` whose condition is false is left
      # out, as in any `attrsOf` option: it is neither a child nor a
      # declaration. Its sibling under `mkIf true` is both.
      "test: a child entry under mkIf false is left out" =
        let
          top = classSelectionTop (
            { lib, ... }:
            {
              caisson.children.structural.on = lib.mkIf true (lib.caisson.structural.mkConfiguration { });
              caisson.children.structural.off = lib.mkIf false (lib.caisson.structural.mkConfiguration { });
            }
          );
        in
        {
          expr = {
            names = builtins.attrNames top.children.structural;
            on = top.children.structural.on.name;
            declarations = builtins.attrNames top.childDeclarations.structural;
          };
          expected = {
            names = [ "on" ];
            on = "on";
            declarations = [ "on" ];
          };
        };

      # The names of the child entries depend on their conditions, so
      # the condition of an entry that reads `caisson.children` of the
      # same integration recurses infinitely, as in any `attrsOf`
      # option.
      "test: a child entry whose condition reads its siblings recurses infinitely" =
        let
          top = classSelectionTop (
            { lib, config, ... }:
            {
              caisson.children.structural.a = lib.caisson.structural.mkConfiguration { };
              caisson.children.structural.b = lib.mkIf (
                !lib.caisson-core.evalManifest.childless && config.caisson.children.structural ? a
              ) (lib.caisson.structural.mkConfiguration { });
            }
          );
        in
        {
          expr = builtins.attrNames top.children.structural;
          expectedError = {
            type = "EvalError";
            msg = "infinite recursion encountered";
          };
        };

      # A condition that reads the children of another integration
      # recurses infinitely too when a condition of one of those
      # children reads the children of the first integration.
      "test: child entry conditions that read each other's integration recurse infinitely" =
        let
          top = classSelectionTop (
            { lib, config, ... }:
            {
              caisson.children.structural.a = lib.caisson.structural.mkConfiguration { };
              caisson.children.structural.b = lib.mkIf (
                !lib.caisson-core.evalManifest.childless && config.caisson.children.nixos ? x
              ) (lib.caisson.structural.mkConfiguration { });
              caisson.children.nixos.x = lib.mkIf (
                !lib.caisson-core.evalManifest.childless && config.caisson.children.structural ? a
              ) (lib.caisson.nixos.mkConfiguration { });
            }
          );
        in
        {
          expr = builtins.attrNames top.children.structural;
          expectedError = {
            type = "EvalError";
            msg = "infinite recursion encountered";
          };
        };

      # A configuration is exported to the top configuration through each level
      # above it, whatever their integrations: each level exports the
      # configurations that it declares. Here a flake-parts configuration
      # declares a structural configuration, the structural configuration
      # declares a NixOS configuration, and that NixOS configuration
      # declares another NixOS configuration. The modules of those
      # levels declare configurations and nothing else.
      "test: a configuration is published through levels of any integration" = {
        expr =
          let
            top = publishingLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.flake-parts.site = lib.caisson.flake-parts.mkConfiguration {
                    moduleImports = _lib: [ ];
                    configModule =
                      { lib, ... }:
                      {
                        caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                          moduleImports = _lib: [ ];
                          configModule =
                            { lib, ... }:
                            {
                              caisson.children.nixos.server = lib.caisson.nixos.mkConfiguration {
                                configModule =
                                  { lib, ... }:
                                  {
                                    caisson.children.nixos.image = lib.caisson.nixos.mkConfiguration {
                                      configModule = { ... }: { };
                                    };
                                  };
                              };
                            };
                        };
                      };
                  };
                };
            };
            image =
              top.caisson.manifest.children.flake-parts.site.children.structural.rack.children.system.x86_64-linux.children.nixos.server.children.system.x86_64-linux.children.nixos.image;
          in
          {
            published = builtins.attrNames top.nixosConfigurations;
            # What is published is the evaluation result in the tree of
            # manifests.
            same = top.nixosConfigurations.image == image.value;
            above = builtins.map (ancestor: ancestor.type) image.ancestors;
          };
        expected = {
          published = [
            "image"
            "server"
          ];
          same = true;
          above = [
            "lib"
            "structural"
            "flake-parts"
            "structural"
            "system"
            "nixos"
            "system"
          ];
        };
      };

      # The child configurations of a NixOS configuration, in the tree of
      # manifests and in what a top configuration publishes. They are in the
      # manifest of the NixOS configuration, under their system where
      # they are evaluated per system. They see the NixOS configuration
      # as the nearest NixOS configuration. A top configuration publishes them
      # with the others.
      "test: a nixos configuration holds configurations declared inside it" = {
        expr =
          let
            top = publishingLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.server = lib.caisson.nixos.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        imports = [ probeModule ];
                        caisson.children.nixos.image = lib.caisson.nixos.mkConfiguration {
                          configModule =
                            { ... }:
                            {
                              imports = [ probeModule ];
                            };
                        };
                        caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                          moduleImports = _lib: [ ];
                        };
                      };
                  };
                };
            };
            server = top.caisson.manifest.children.system.x86_64-linux.children.nixos.server;
            image = server.children.system.x86_64-linux.children.nixos.image;
          in
          {
            children = builtins.attrNames server.children;
            group = server.children.structural.group.type;
            imageName = image.name;
            imageEvaluates = image.value.config.seenLib ? marker;
            imageNearest = image.nearest.nixos.name;
            imageAncestors = builtins.map (ancestor: ancestor.type) image.ancestors;
            published = builtins.attrNames top.nixosConfigurations;
          };
        expected = {
          children = [
            "structural"
            "system"
          ];
          group = "structural";
          imageName = "image";
          imageEvaluates = true;
          imageNearest = "server";
          imageAncestors = [
            "lib"
            "structural"
            "system"
            "nixos"
            "system"
          ];
          published = [
            "image"
            "server"
          ];
        };
      };

      # What a top configuration publishes: the NixOS configurations nested in
      # the top configuration, at any depth, as `nixosConfigurations.<name>`, each
      # the evaluated configuration. The names come from the paths: a
      # name that is alone stays bare, with the system above it and the
      # structural configuration that declares it left out, and the same
      # name in several structural configurations gains their names.
      "test: a top configuration publishes its nested nixos configurations by their paths" = {
        expr =
          let
            nixosConfigurationNamed =
              lib: name:
              lib.caisson.nixos.mkConfiguration {
                configModule = {
                  imports = [ probeModule ];
                  seenLib.name = name;
                };
              };
            group =
              lib: names:
              lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos = lib.genAttrs names (nixosConfigurationNamed lib);
                  };
              };
            declarations =
              { lib, ... }:
              {
                caisson.children.nixos.direct = nixosConfigurationNamed lib "direct";
                caisson.children.structural.a = group lib [
                  "host-1"
                  "host-2"
                ];
                caisson.children.structural.b = group lib [ "host-1" ];
              };
            structuralTop = publishingLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = declarations;
            };
            flakeTop = publishingLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                imports = [ declarations ];
              };
            };
          in
          {
            structural = builtins.attrNames structuralTop.nixosConfigurations;
            flake = builtins.attrNames flakeTop.nixosConfigurations;
            evaluated = structuralTop.nixosConfigurations."a/host-1".config.stub.system;
            keepsTheRegistries =
              structuralTop ? libOverlays && builtins.attrNames structuralTop.configurations == [ "nixos" ];
          };
        expected = {
          structural = [
            "a/host-1"
            "b/host-1"
            "direct"
            "host-2"
          ];
          flake = [
            "a/host-1"
            "b/host-1"
            "direct"
            "host-2"
          ];
          evaluated = "x86_64-linux";
          keepsTheRegistries = true;
        };
      };

      # Both kinds of top configuration publish the output `configurations`:
      # each exported configuration under
      # `configurations.<integration>.<name>`, with the names the paths
      # give. `nixosConfigurations` is derived from it and holds the same
      # values, and the export record names the path in
      # `configurations` that each name of `nixosConfigurations` is
      # derived from. A configuration that `caisson.exported.nixos`
      # leaves out is in neither output.
      "test: a top configuration publishes its configurations by integration and derives nixosConfigurations from them" =
        {
          expr =
            let
              nixosConfigurationNamed =
                lib: name:
                lib.caisson.nixos.mkConfiguration {
                  configModule = {
                    imports = [ probeModule ];
                    seenLib.name = name;
                  };
                };
              declarations =
                { lib, ... }:
                {
                  caisson.children.nixos = {
                    direct = nixosConfigurationNamed lib "direct";
                    left-out = nixosConfigurationNamed lib "left-out";
                  };
                  caisson.exported.nixos = configurations: { inherit (configurations) direct; };
                  caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                    moduleImports = _lib: [ ];
                    configModule =
                      { lib, ... }:
                      {
                        caisson.children.nixos.host = nixosConfigurationNamed lib "host";
                      };
                  };
                };
              structuralTop = publishingLib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule = declarations;
              };
              flakeTop = publishingLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule = {
                  imports = [ declarations ];
                };
              };
              shapeOf = top: {
                integrations = builtins.attrNames top.configurations;
                names = builtins.attrNames top.configurations.nixos;
                same = builtins.all (name: top.configurations.nixos.${name} == top.nixosConfigurations.${name}) (
                  builtins.attrNames top.nixosConfigurations
                );
                compatibilityNames = builtins.attrNames top.nixosConfigurations;
                derivedFrom = top.caisson.manifest.exportRecord.nixosConfigurations.host.derivedFrom;
                recorded = builtins.attrNames top.caisson.manifest.exportRecord.configurations.nixos;
              };
            in
            {
              structural = shapeOf structuralTop;
              flake = shapeOf flakeTop;
            };
          expected =
            let
              shape = {
                integrations = [ "nixos" ];
                names = [
                  "direct"
                  "host"
                ];
                same = true;
                compatibilityNames = [
                  "direct"
                  "host"
                ];
                derivedFrom = [
                  "configurations"
                  "nixos"
                  "host"
                ];
                recorded = [
                  "direct"
                  "host"
                ];
              };
            in
            {
              structural = shape;
              flake = shape;
            };
        };

      # An integration may give no upstream mapping. Its configurations
      # are published in `configurations` alone, and no compatibility
      # output holds them.
      "test: a configuration whose integration gives no upstream mapping is published in configurations alone" =
        {
          expr = myLib.caisson.integrations.publish [
            {
              integration = "greeter";
              upstream = null;
              value = "hello";
              manifest = { };
              path = [
                {
                  type = "greeter";
                  name = "hello";
                }
              ];
            }
            {
              integration = "nixos";
              upstream.attrset = "nixosConfigurations";
              value = "laptop";
              manifest = { };
              path = [
                {
                  type = "nixos";
                  name = "laptop";
                }
              ];
            }
          ];
          expected = {
            configurations = {
              greeter.hello = "hello";
              nixos.laptop = "laptop";
            };
            nixosConfigurations.laptop = "laptop";
          };
        };

      # Where the composition declares several systems, a name is
      # published for each evaluation result, told apart by the system.
      # `exported` selects what is exported, and what it leaves out is
      # not published.
      "test: a top configuration publishes an evaluation result per system, and only what is selected" = {
        expr =
          let
            severalLib = caisson.mkLib {
              dependencies = dependenciesWithNixos;
              name = "several";
              defaultEcosystemSrc = nixosEcosystemSrc;
              systems = [
                "x86_64-linux"
                "aarch64-linux"
              ];
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              };
            };
            top =
              exported:
              severalLib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                      configModule = probeModule;
                    };
                    caisson.exported.nixos = exported;
                  };
              };
          in
          {
            all = builtins.attrNames (top (configurations: configurations)).nixosConfigurations;
            allInConfigurations =
              builtins.attrNames
                (top (configurations: configurations)).configurations.nixos;
            none = (top (_configurations: { })) ? nixosConfigurations;
            noneInConfigurations = (top (_configurations: { })).configurations;
          };
        expected = {
          all = [
            "aarch64-linux/probe"
            "x86_64-linux/probe"
          ];
          allInConfigurations = [
            "aarch64-linux/probe"
            "x86_64-linux/probe"
          ];
          none = false;
          noneInConfigurations = { };
        };
      };

      # `exported` returns the configurations to export to the parent,
      # by the name each is exported under. A selector that returns a
      # configuration under another name publishes it under that name.
      "test: a selector that renames a configuration publishes it under the new name" = {
        expr =
          let
            oneSystemLib = caisson.mkLib {
              dependencies = dependenciesWithNixos;
              name = "one-system";
              defaultEcosystemSrc = nixosEcosystemSrc;
              systems = [ "x86_64-linux" ];
              libOverlays = _lib: {
                nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              };
            };
            top = oneSystemLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos.original = lib.caisson.nixos.mkConfiguration {
                    configModule = probeModule;
                  };
                  caisson.exported.nixos = configurations: { renamed = configurations.original; };
                };
            };
          in
          builtins.attrNames top.nixosConfigurations;
        expected = [ "renamed" ];
      };

      # Each value `exported` returns is one of the configurations it
      # receives. A value that is not a configuration is refused, with
      # the option, the configuration that defines it, the name, and
      # what the selector returned under it. The names of the exported
      # configurations are output names, so every output fails.
      "test: a selector that returns a value that is not a configuration is refused" = {
        expr =
          (selectorTop (configurations: {
            inherit (configurations) original;
            extra = 1;
          })).nixosConfigurations;
        expectedError = {
          type = "ThrownError";
          msg = "returns `extra` as an integer \\(1\\), where one of the";
        };
      };

      "test: a selector refusal names the option and the configuration that defines it" = {
        expr =
          (selectorTop (configurations: {
            inherit (configurations) original;
            extra = 1;
          })).nixosConfigurations;
        expectedError = {
          type = "ThrownError";
          msg = "`caisson.exported.nixos` of the structural top configuration `selector`, defined in";
        };
      };

      # A selector returns an attribute set of configurations, and
      # anything else is refused with what it returned.
      "test: a selector that returns no attribute set is refused" = {
        expr = (selectorTop (configurations: [ configurations.original ])).nixosConfigurations;
        expectedError = {
          type = "ThrownError";
          msg = "returns a list, where an attribute set of configurations";
        };
      };

      # A configuration of another integration is refused, though a
      # configuration of the same name is declared in the option: the
      # selector returns the configuration it receives, not one that
      # shares its name.
      "test: a selector that returns a configuration of another integration with a declared name is refused" =
        {
          expr =
            (sameNameTop (
              { config, ... }:
              {
                caisson.exported.nixos = _: { original = config.caisson.children.structural.original; };
              }
            )).nixosConfigurations;
          expectedError = {
            type = "ThrownError";
            msg = "returns `original` as the structural configuration `original`, which is not declared in `caisson\\.children\\.nixos`";
          };
        };

      # The evaluation results by system of a configuration of another
      # integration are refused the same way, and named as the
      # configuration they are the results of.
      "test: a selector that returns the evaluation results of another integration with a declared name is refused" =
        {
          expr =
            (sameNameTop (
              { config, ... }:
              {
                caisson.exported.structural = _: { original = config.caisson.children.nixos.original; };
              }
            )).nixosConfigurations;
          expectedError = {
            type = "ThrownError";
            msg = "returns `original` as the evaluation results by system of the nixos configuration `original`, which is not declared in `caisson\\.children\\.structural`";
          };
        };

      "test: a selector that returns evaluation results by system under another name names their configuration" =
        {
          expr =
            (sameNameTop (
              { config, ... }:
              {
                caisson.exported.structural = _: { other = config.caisson.children.nixos.original; };
              }
            )).nixosConfigurations;
          expectedError = {
            type = "ThrownError";
            msg = "returns `other` as the evaluation results by system of the nixos configuration `original`, which is not declared in `caisson\\.children\\.structural`";
          };
        };

      # The NixOS selector and the structural selector each return the
      # configuration `original` they receive.
      "test: selectors that return the configurations they receive under a shared name are accepted" = {
        expr =
          builtins.attrNames
            (sameNameTop {
              caisson.exported.nixos = configurations: { inherit (configurations) original; };
              caisson.exported.structural = configurations: { inherit (configurations) original; };
            }).nixosConfigurations;
        expected = [ "original" ];
      };

      # An empty attribute set is the evaluation results by system of a
      # configuration with no system in force, and is refused where no
      # such configuration is declared.
      "test: a selector that returns an empty attribute set is refused" = {
        expr =
          (selectorTop (configurations: {
            inherit (configurations) original;
            extra = { };
          })).nixosConfigurations;
        expectedError = {
          type = "ThrownError";
          msg = "returns `extra` as an empty attribute set, which is not one of the configurations declared in `caisson\\.children\\.nixos`";
        };
      };

      # The empty evaluation results by system of a configuration with
      # no system in force are among the configurations the selector
      # receives, under any name.
      "test: a selector that returns the empty evaluation results of a configuration with no system in force is accepted" =
        {
          expr =
            let
              top =
                (caisson.mkLib {
                  dependencies = dependenciesWithNixos;
                  name = "no-system";
                  defaultEcosystemSrc = nixosEcosystemSrc;
                  systems = [ "x86_64-linux" ];
                  libOverlays = _lib: {
                    nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                  };
                }).caisson.structural.mkTopConfiguration
                  {
                    moduleImports = _lib: [ ];
                    configModule =
                      { lib, ... }:
                      {
                        caisson.forChildren.systems = [ ];
                        caisson.children.nixos.original = lib.caisson.nixos.mkConfiguration {
                          configModule = probeModule;
                        };
                        caisson.exported.nixos = configurations: { renamed = configurations.original; };
                      };
                  };
            in
            top.nixosConfigurations or { };
          expected = { };
        };

      # A configuration name may not be empty, so a configuration of
      # another integration declared under the name `""` is refused
      # where it is declared. The outputs of a selector that returns it
      # fail with that refusal.
      "test: a configuration of another integration named with the empty name is refused before a selector returns it" =
        {
          expr =
            (sameNameTop (
              { config, lib, ... }:
              {
                caisson.children.structural."" = lib.caisson.structural.mkConfiguration {
                  moduleImports = _lib: [ ];
                  configModule = { };
                };
                caisson.exported.nixos =
                  configurations:
                  if lib.caisson-core.evalManifest.childless then
                    configurations
                  else
                    configurations // { other = config.caisson.children.structural.""; };
              }
            )).nixosConfigurations;
          expectedError = {
            type = "ThrownError";
            msg = "configurations\\.structural: the configuration declared as `caisson\\.children\\.structural\\.\"\"`\\s+is named ``, and a configuration name may not be empty";
          };
        };

      # The evaluation results of some of the systems of a declared
      # configuration are refused as a part of that configuration.
      "test: a selector that returns a declared configuration for some of its systems is refused as a part of it" =
        {
          expr =
            (
              (caisson.mkLib {
                dependencies = dependenciesWithNixos;
                name = "part";
                defaultEcosystemSrc = nixosEcosystemSrc;
                systems = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                libOverlays = _lib: {
                  nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                };
              }).caisson.structural.mkTopConfiguration
                {
                  moduleImports = _lib: [ ];
                  configModule =
                    { lib, ... }:
                    {
                      caisson.children.nixos.original = lib.caisson.nixos.mkConfiguration {
                        configModule = probeModule;
                      };
                      caisson.exported.nixos = configurations: {
                        original = { inherit (configurations.original) x86_64-linux; };
                      };
                    };
                }
            ).nixosConfigurations;
          expectedError = {
            type = "ThrownError";
            msg = "returns `original` as a part of the nixos configuration declared as `original` in `caisson\\.children\\.nixos`, its evaluation results for x86_64-linux of its systems aarch64-linux, x86_64-linux, where one of the";
          };
        };

      # A configuration of the same integration and name nested
      # elsewhere is refused with the path it is nested at.
      "test: a selector that returns a configuration of a declared name nested elsewhere is refused with its path" =
        {
          expr =
            (sameNameTop (
              { config, lib, ... }:
              {
                caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                  moduleImports = _lib: [ ];
                  configModule =
                    { lib, ... }:
                    {
                      caisson.children.nixos.original = lib.caisson.nixos.mkConfiguration {
                        configModule = probeModule;
                      };
                    };
                };
                caisson.exported.nixos =
                  configurations:
                  if lib.caisson-core.evalManifest.childless then
                    configurations
                  else
                    {
                      original = config.caisson.children.structural.group.value.config.caisson.children.nixos.original;
                    };
              }
            )).nixosConfigurations;
          expectedError = {
            type = "ThrownError";
            msg = "returns `original` as the evaluation results by system of the nixos configuration `original` whose result for x86_64-linux is nested at children\\.structural\\.group\\.children\\.system\\.x86_64-linux\\.children\\.nixos\\.original, not the configuration declared as `original` in `caisson\\.children\\.nixos`";
          };
        };

      # `publish` names the entries of an output attribute set from
      # their paths. Entries with the same path cannot be told apart,
      # and `publish` refuses them. The message names the output
      # attribute set and the path.
      "test: configurations with the same path are refused" = {
        expr =
          let
            entry = {
              integration = "nixos";
              upstream.attrset = "nixosConfigurations";
              value = "a NixOS configuration";
              manifest = { };
              path = [
                {
                  type = "nixos";
                  name = "probe";
                }
              ];
            };
            publishing =
              entries:
              (builtins.tryEval (builtins.deepSeq (myLib.caisson.integrations.publish entries) true)).success;
          in
          {
            once = publishing [ entry ];
            twice = publishing [
              entry
              entry
            ];
          };
        expected = {
          once = true;
          twice = false;
        };
      };

      # An output whose entries are keyed by system is published under
      # the system of each entry first, and named within it from the
      # path without its systems; with `single`, it holds the one entry
      # for each system, whatever its name. An entry with no system is
      # refused there. `configurations` holds each evaluation result
      # under a separate name, with the system in the name where names
      # collide.
      "test: an output keyed by system publishes each entry under its system" = {
        expr =
          let
            entryFor =
              system: name: extra:
              {
                integration = "treefmt-nix";
                upstream = {
                  attrset = "packages";
                  bySystem = true;
                }
                // (extra.upstream or { });
                value = "${name} for ${system}";
                manifest = { };
                inherit system;
                path = [
                  {
                    type = "system";
                    name = system;
                  }
                  {
                    type = "treefmt-nix";
                    inherit name;
                  }
                ];
              }
              // builtins.removeAttrs extra [ "upstream" ];
            publish = myLib.caisson.integrations.publish;
            refused = entries: !(builtins.tryEval (builtins.deepSeq (publish entries) true)).success;
            asFormatter.upstream = {
              attrset = "formatter";
              single = true;
            };
          in
          {
            named = publish [
              (entryFor "x86_64-linux" "a" { })
              (entryFor "x86_64-linux" "b" { })
              (entryFor "aarch64-linux" "a" { })
            ];
            single = publish [
              (entryFor "x86_64-linux" "default" asFormatter)
              (entryFor "aarch64-linux" "default" asFormatter)
            ];
            withoutSystem = refused [
              (entryFor "x86_64-linux" "a" { })
              (entryFor "x86_64-linux" "b" { system = null; })
            ];
          };
        expected = {
          named.configurations.treefmt-nix = {
            "x86_64-linux/a" = "a for x86_64-linux";
            b = "b for x86_64-linux";
            "aarch64-linux/a" = "a for aarch64-linux";
          };
          single.configurations.treefmt-nix = {
            "x86_64-linux/default" = "default for x86_64-linux";
            "aarch64-linux/default" = "default for aarch64-linux";
          };
          named.packages = {
            x86_64-linux = {
              a = "a for x86_64-linux";
              b = "b for x86_64-linux";
            };
            aarch64-linux.a = "a for aarch64-linux";
          };
          single.formatter = {
            x86_64-linux = "default for x86_64-linux";
            aarch64-linux = "default for aarch64-linux";
          };
          withoutSystem = true;
        };
      };

      # The entries of an output keyed by system are named from the
      # paths of every system together, so an entry has the same name
      # under each system. The treefmt-nix configuration `a` inside the
      # structural configuration `lab`, evaluated for both systems,
      # collides under x86_64-linux with the treefmt-nix configuration `a`
      # declared in the top configuration, and is `lab/a` under both.
      "test: an output keyed by system names an entry the same under every system" = {
        expr =
          let
            entryFor = system: segments: {
              integration = "treefmt-nix";
              upstream = {
                attrset = "packages";
                bySystem = true;
              };
              value = "${
                builtins.concatStringsSep "." (builtins.map (segment: segment.name) segments)
              } for ${system}";
              manifest = { };
              inherit system;
              path = [
                {
                  type = "system";
                  name = system;
                }
              ]
              ++ segments;
            };
            lab = {
              type = "structural";
              name = "lab";
            };
            a = {
              type = "treefmt-nix";
              name = "a";
            };
          in
          (myLib.caisson.integrations.publish [
            (entryFor "x86_64-linux" [ a ])
            (entryFor "x86_64-linux" [
              lab
              a
            ])
            (entryFor "aarch64-linux" [
              lab
              a
            ])
          ]).packages;
        expected = {
          x86_64-linux = {
            a = "a for x86_64-linux";
            "lab/a" = "lab.a for x86_64-linux";
          };
          aarch64-linux."lab/a" = "lab.a for aarch64-linux";
        };
      };

      # The NixOS configuration `host`, evaluated for both systems,
      # evaluates its treefmt-nix configuration for x86_64-linux alone,
      # so `x86_64-linux` of an output keyed by system receives one entry
      # from each evaluation of `host`. Their paths differ in the system
      # of `host` alone, and the refusal prints them with their systems.
      "test: an output keyed by system refuses entries that differ in a system, with their systems" =
        let
          entryFor = hostSystem: {
            integration = "treefmt-nix";
            upstream = {
              attrset = "packages";
              bySystem = true;
            };
            value = "a from ${hostSystem}";
            manifest = { };
            system = "x86_64-linux";
            path = [
              {
                type = "system";
                name = hostSystem;
              }
              {
                type = "nixos";
                name = "host";
              }
              {
                type = "system";
                name = "x86_64-linux";
              }
              {
                type = "treefmt-nix";
                name = "a";
              }
            ];
          };
          paths = "system x86_64-linux / nixos host / system x86_64-linux / treefmt-nix a\\s+system aarch64-linux / nixos host / system x86_64-linux / treefmt-nix a";
        in
        {
          expr =
            (myLib.caisson.integrations.publish [
              (entryFor "x86_64-linux")
              (entryFor "aarch64-linux")
            ]).packages.x86_64-linux;
          expectedError = {
            type = "ThrownError";
            msg = "packages\\.x86_64-linux: these configurations would be published under the same\\s+name, `a`:\\s+${paths}";
          };
        };

      "test: an output keyed by system with a single value refuses entries that differ in a system, with their systems" =
        let
          entryFor = hostSystem: {
            integration = "treefmt-nix";
            upstream = {
              attrset = "formatter";
              single = true;
              bySystem = true;
            };
            value = "formatter from ${hostSystem}";
            manifest = { };
            system = "x86_64-linux";
            path = [
              {
                type = "system";
                name = hostSystem;
              }
              {
                type = "nixos";
                name = "host";
              }
              {
                type = "system";
                name = "x86_64-linux";
              }
              {
                type = "treefmt-nix";
                name = "formatter";
              }
            ];
          };
        in
        {
          expr =
            (myLib.caisson.integrations.publish [
              (entryFor "x86_64-linux")
              (entryFor "aarch64-linux")
            ]).formatter.x86_64-linux;
          expectedError = {
            type = "ThrownError";
            msg = "formatter\\.x86_64-linux: this output holds a single value, but these configurations\\s+would be published there:\\s+system x86_64-linux / nixos host / system x86_64-linux / treefmt-nix formatter\\s+system aarch64-linux / nixos host / system x86_64-linux / treefmt-nix formatter";
          };
        };

      "test: the checks over the root come from the configuration a single output takes, whatever its name" =
        let
          entryFor = name: {
            integration = "treefmt-nix";
            upstream = {
              attrset = "formatter";
              single = true;
              bySystem = true;
              rootChecks =
                { value, root, ... }:
                {
                  treefmt = {
                    derivation = "${value} over ${root}";
                    category = "format";
                    description = "formatted";
                  };
                };
            };
            value = "formatter ${name}";
            manifest = { };
            system = "x86_64-linux";
            code = [ ];
            path = [
              {
                type = "system";
                name = "x86_64-linux";
              }
              {
                type = "treefmt-nix";
                inherit name;
              }
            ];
          };
          checksFor =
            entries: root:
            myLib.caisson.integrations.rootChecksOf {
              inherit entries root;
              system = "x86_64-linux";
            };
        in
        {
          expr = {
            one = (checksFor [ (entryFor "docs") ] "/src").treefmt.derivation;
            none = checksFor [ ] "/src";
            otherSystem = myLib.caisson.integrations.rootChecksOf {
              entries = [ (entryFor "docs") ];
              root = "/src";
              system = "aarch64-linux";
            };
            noRoot = checksFor [ (entryFor "docs") ] null;
            names = builtins.attrNames (
              checksFor [
                (entryFor "formatter")
                (entryFor "docs")
              ] "/src"
            );
          };
          expected = {
            one = "formatter docs over /src";
            none = { };
            otherSystem = { };
            noRoot = { };
            names = [ "treefmt" ];
          };
        };

      "test: the check over the root fails with the refusal of a single output that takes two configurations" =
        let
          entryFor = name: {
            integration = "treefmt-nix";
            upstream = {
              attrset = "formatter";
              single = true;
              bySystem = true;
              rootChecks =
                { value, ... }:
                {
                  treefmt = {
                    derivation = value;
                    category = "format";
                    description = "formatted";
                  };
                };
            };
            value = "formatter ${name}";
            manifest = { };
            system = "x86_64-linux";
            code = [ ];
            path = [
              {
                type = "system";
                name = "x86_64-linux";
              }
              {
                type = "treefmt-nix";
                inherit name;
              }
            ];
          };
        in
        {
          expr =
            (myLib.caisson.integrations.rootChecksOf {
              entries = [
                (entryFor "formatter")
                (entryFor "docs")
              ];
              root = "/src";
              system = "x86_64-linux";
            }).treefmt.derivation;
          expectedError = {
            type = "ThrownError";
            msg = "formatter\\.x86_64-linux: this output holds a single value, but these configurations\\s+would be published there:\\s+system x86_64-linux / treefmt-nix formatter\\s+system x86_64-linux / treefmt-nix docs\\s+Export one of them, with `caisson\\.exported\\.treefmt-nix`\\.";
          };
        };

      # Two single outputs whose mappings give a check over the root of
      # the same name are refused where the names are read, with the
      # check and both outputs.
      "test: two outputs that give a check over the root of the same name are refused, naming the check and both outputs" =
        let
          entryFor = integration: attrset: {
            inherit integration;
            upstream = {
              inherit attrset;
              single = true;
              rootChecks =
                { value, ... }:
                {
                  treefmt = {
                    derivation = value;
                    category = "format";
                    description = "formatted";
                  };
                };
            };
            value = "${attrset} value";
            manifest = { };
            system = "x86_64-linux";
            code = [ ];
            path = [
              {
                type = integration;
                name = "default";
              }
            ];
          };
        in
        {
          expr = builtins.attrNames (
            myLib.caisson.integrations.rootChecksOf {
              entries = [
                (entryFor "treefmt-nix" "formatter")
                (entryFor "linter" "lint")
              ];
              root = "/src";
              system = "x86_64-linux";
            }
          );
          expectedError = {
            type = "ThrownError";
            msg = "checks\\.x86_64-linux: the check `treefmt` over the root is given by the upstream\\s+mappings of both `formatter` and `lint`";
          };
        };

      "test: two exported treefmt-nix configurations are both in configurations, and formatter refuses them, naming both and the selector" =
        let
          entryFor = name: {
            integration = "treefmt-nix";
            upstream = {
              attrset = "formatter";
              single = true;
              bySystem = true;
            };
            value = "formatter ${name}";
            manifest = { };
            system = "x86_64-linux";
            path = [
              {
                type = "system";
                name = "x86_64-linux";
              }
              {
                type = "treefmt-nix";
                inherit name;
              }
            ];
          };
          published = myLib.caisson.integrations.publish [
            (entryFor "formatter")
            (entryFor "docs")
          ];
        in
        {
          expr =
            assert
              published.configurations == {
                treefmt-nix = {
                  docs = "formatter docs";
                  formatter = "formatter formatter";
                };
              };
            published.formatter.x86_64-linux;
          expectedError = {
            type = "ThrownError";
            msg = "formatter\\.x86_64-linux: this output holds a single value, but these configurations\\s+would be published there:\\s+system x86_64-linux / treefmt-nix formatter\\s+system x86_64-linux / treefmt-nix docs\\s+Export one of them, with `caisson\\.exported\\.treefmt-nix`\\.";
          };
        };

      # The fork keeps `nixos/a` and `structural/a` for the name `a`
      # that two types hold. The branch `structural nixos` holds two
      # paths, which fork again at `a` and `b`. Kept as its name, it
      # would let its path through `a` read `nixos/a/h`, as the path
      # `nixos a`, `nixos h` does. So it is kept as `structural/nixos`
      # in both of its paths, and the branch `c`, which clashes with
      # nothing, keeps its name.
      "test: published names that would read the same are told apart" = {
        expr =
          let
            segment = type: name: { inherit type name; };
            entryFor = segments: {
              integration = "nixos";
              upstream.attrset = "nixosConfigurations";
              value = builtins.concatStringsSep "." (builtins.map (s: "${s.type}:${s.name}") segments);
              manifest = { };
              path = segments;
            };
          in
          myLib.caisson.integrations.publish [
            (entryFor [
              (segment "nixos" "a")
              (segment "nixos" "h")
            ])
            (entryFor [
              (segment "structural" "a")
              (segment "nixos" "h")
            ])
            (entryFor [
              (segment "structural" "nixos")
              (segment "structural" "a")
              (segment "nixos" "h")
            ])
            (entryFor [
              (segment "structural" "nixos")
              (segment "structural" "b")
              (segment "nixos" "h")
            ])
            (entryFor [
              (segment "structural" "c")
              (segment "nixos" "h")
            ])
          ];
        expected =
          let
            named = {
              "nixos/a/h" = "nixos:a.nixos:h";
              "structural/a/h" = "structural:a.nixos:h";
              "structural/nixos/a/h" = "structural:nixos.structural:a.nixos:h";
              "structural/nixos/b/h" = "structural:nixos.structural:b.nixos:h";
              "c/h" = "structural:c.nixos:h";
            };
          in
          {
            configurations.nixos = named;
            nixosConfigurations = named;
          };
      };

      # `mkIntegration` generates `mkTopConfiguration` from the `top`
      # function an integration declares. The generated function
      # takes the arguments of `mkConfiguration`, and its argument
      # pattern is the pattern of `mkConfiguration`.
      "test: the generated mkTopConfiguration takes the arguments of mkConfiguration" = {
        expr =
          let
            inherit (myLib.caisson-core.functions) functionArgs;
          in
          functionArgs myLib.caisson.nixos.mkTopConfiguration
          == functionArgs myLib.caisson.nixos.mkConfiguration
          && functionArgs myLib.caisson.nixos.mkConfiguration ? configModule;
        expected = true;
      };

      # caisson supplies the special argument `lib`, the composed
      # library, so a `lib` in `ecosystemArgs.specialArgs` is refused,
      # and the refusal names the nixos integration.
      "test: the caller's specialArgs may not name lib" = {
        expr =
          (myLib.caisson-core.finalizeTop (
            myLib.caisson.nixos.mkConfigurationWithEcosystemArgs {
              configModule = probeModule;
              ecosystemArgs.specialArgs.lib = myLib // {
                caissonMarker = "from-specialArgs";
              };
            }
          )).x86_64-linux.value.config.seenLib.marker;
        expectedError = {
          type = "ThrownError";
          msg = "[^.]caisson\\.nixos: `ecosystemArgs\\.specialArgs` names `lib`, which caisson supplies";
        };
      };
    };

  # The checks of configurations: what a configuration declares in
  # `caisson.checks`, what a top configuration gathers under `checks.<system>` of its
  # outputs, and the check record. The NixOS configurations evaluate
  # the stand-in nixos tree, and a check is a stand-in derivation: an
  # attribute set of type `derivation` with a store path.
  checks =
    let
      nixosStub = ./nixos-stub;
      checksLib = caisson.mkLib {
        dependencies = mockDependencies // {
          inherit nixosStub;
        };
        defaultEcosystemSrc = dependencies: {
          nixpkgs = dependencies.nixosStub;
          nixos = dependencies.nixosStub;
        };
        systems = [ "x86_64-linux" ];
        pkgSets = stubPkgSets { default = { }; };
        libOverlays = _lib: {
          nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
        };
      };
      check = name: {
        type = "derivation";
        inherit name;
        outPath = "/nix/store/00000000000000000000000000000000-${name}";
        drvPath = "/nix/store/00000000000000000000000000000000-${name}.drv";
      };
      nixosConfiguration =
        lib: module:
        lib.caisson.nixos.mkConfiguration {
          configModule = module;
        };
      topWith =
        module:
        checksLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule = module;
        };
      # A structural top configuration with the NixOS configurations `nas-1`
      # and `pi`, each declaring the check `smoke`. `nas-1` declares the
      # stage `inner`.
      stagedTop = topWith (
        { lib, ... }:
        {
          caisson.children.nixos.nas-1 = nixosConfiguration lib {
            caisson.checks.smoke = {
              derivation = check "nas-1-smoke";
              category = "eval";
            };
            caisson.checkStages.inner = {
              description = "a stage inside the top configuration";
              select = _: true;
            };
          };
          caisson.children.nixos.pi = nixosConfiguration lib {
            caisson.checks.smoke = {
              derivation = check "pi-smoke";
              category = "eval";
            };
          };
        }
      );
      # A structural top configuration with the NixOS configuration `nas-1`, which
      # declares the checks `smoke` and `off`, and turns `off` off, and
      # the structural configuration `lab`. `lab` declares the NixOS
      # configuration `arm`, which declares the check `smoke`. `lab`
      # declares no check, so it declares the check `evaluation`.
      gathering = topWith (
        { lib, ... }:
        {
          caisson.children.nixos.nas-1 = nixosConfiguration lib {
            caisson.checks.smoke = {
              derivation = check "nas-1-smoke";
              category = "eval";
            };
            caisson.checks.off = {
              derivation = check "nas-1-off";
              category = "eval";
              enable = false;
            };
          };
          caisson.children.structural.lab = lib.caisson.structural.mkConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.arm = nixosConfiguration lib {
                  caisson.checks.smoke = {
                    derivation = check "arm-smoke";
                    category = "eval";
                  };
                };
              };
          };
        }
      );
      names = top: builtins.mapAttrs (_: builtins.attrNames) top.checks;
      # The check `smoke` of the configuration `name`.
      smokeOf = name: {
        caisson.checks.smoke = {
          derivation = check "${name}-smoke";
          category = "eval";
        };
      };
      # A structural top configuration with the NixOS configurations `nas-1`
      # and `pi`, each declaring the check `smoke`, and `module`, a
      # function of the library of the top configuration, beside them.
      failingTopWith =
        module:
        topWith (
          { lib, ... }:
          {
            imports = [ (module lib) ];
            caisson.children.nixos.nas-1 = nixosConfiguration lib {
              imports = [ (smokeOf "nas-1") ];
            };
            caisson.children.nixos.pi = nixosConfiguration lib (smokeOf "pi");
          }
        );
      # The same, with `module` added to the NixOS configuration
      # `nas-1`.
      failingTop =
        module:
        topWith (
          { lib, ... }:
          {
            caisson.children.nixos.nas-1 = nixosConfiguration lib {
              imports = [
                (smokeOf "nas-1")
                module
              ];
            };
            caisson.children.nixos.pi = nixosConfiguration lib (smokeOf "pi");
          }
        );
      nas1Checks = [
        "nas-1/smoke"
        "nas-1/toplevel"
      ];
      # A structural configuration and a flake-parts configuration
      # whose `perSystem` declares the check `smoke` and holds `module`.
      structuralWith =
        lib: module:
        lib.caisson.structural.mkConfiguration {
          moduleImports = _lib: [ ];
          configModule.perSystem.imports = [
            (smokeOf "lab")
            module
          ];
        };
      flakePartsWith =
        lib: module:
        lib.caisson.flake-parts.mkConfiguration {
          moduleImports = _lib: [ ];
          configModule.perSystem.imports = [
            (smokeOf "sub")
            module
          ];
        };
      # The names of the checks of `top` for x86_64-linux, and the names
      # of those whose derivation fails.
      confinement =
        top:
        let
          checks = top.checks.x86_64-linux;
        in
        {
          names = builtins.attrNames checks;
          failing = builtins.filter (name: !(builtins.tryEval checks.${name}.outPath).success) (
            builtins.attrNames checks
          );
        };
      # What `confinement` returns for a `failingTop` or a
      # `failingTopWith` whose checks `failing` fail, and whose other
      # checks evaluate.
      confined = failing: {
        names = builtins.sort builtins.lessThan (
          lib.unique (
            failing
            ++ nas1Checks
            ++ [
              "pi/smoke"
              "pi/toplevel"
              "registries"
            ]
          )
        );
        inherit failing;
      };
      # A test top configuration with the check `a`, of the category `lab`,
      # which it declares volatile. A check of a volatile category is a
      # fixed-output derivation.
      suiteTop = {
        checks.x86_64-linux.a = check "a" // {
          drvAttrs.outputHash = builtins.hashString "sha256" "pass\n";
        };
        caisson.manifest = {
          checkRecord.x86_64-linux.a = {
            category = "lab";
            description = "the suite passes";
          };
          checkCategories.lab = {
            description = "the suite passes the lab tests";
            volatile = true;
            code = [ ];
          };
        };
      };
      # A library for x86_64-linux and aarch64-linux.
      twoSystemsLib = caisson.mkLib {
        dependencies = mockDependencies // {
          inherit nixosStub;
        };
        defaultEcosystemSrc = dependencies: {
          nixpkgs = dependencies.nixosStub;
          nixos = dependencies.nixosStub;
        };
        systems = [
          "x86_64-linux"
          "aarch64-linux"
        ];
        pkgSets = stubPkgSetsBySystem {
          default = {
            x86_64-linux = { };
            aarch64-linux = { };
          };
        };
      };
      # A structural top configuration on `twoSystemsLib` with the
      # configuration `module` makes, and what `confinement` returns for
      # it on each system.
      twoSystemsConfinement =
        module:
        twoSystemsTopConfinement (
          twoSystemsLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule = module;
          }
        );
      # What `confinement` returns for the top configuration `top` on each
      # system of `twoSystemsLib`.
      twoSystemsTopConfinement =
        top:
        let
          on =
            system:
            let
              checks = top.checks.${system};
            in
            {
              names = builtins.attrNames checks;
              failing = builtins.filter (name: !(builtins.tryEval checks.${name}.outPath).success) (
                builtins.attrNames checks
              );
            };
        in
        {
          x86_64-linux = on "x86_64-linux";
          aarch64-linux = on "aarch64-linux";
        };
      # What `twoSystemsConfinement` returns where the configuration
      # has the check `evaluation` on both systems, and it fails.
      evaluationOnBoth =
        let
          each = {
            names = [
              "evaluation"
              "registries"
            ];
            failing = [ "evaluation" ];
          };
        in
        {
          x86_64-linux = each;
          aarch64-linux = each;
        };
      # What `twoSystemsTopConfinement` returns where the top configuration
      # has the check `registries` alone on both systems, and it
      # passes.
      registriesOnBoth =
        let
          each = {
            names = [ "registries" ];
            failing = [ ];
          };
        in
        {
          x86_64-linux = each;
          aarch64-linux = each;
        };
    in
    {
      "test: a top configuration names the checks inside it by the segments that tell them apart" = {
        expr = {
          published = names gathering;
          inManifest = builtins.mapAttrs (_: builtins.attrNames) gathering.caisson.manifest.outputs.checks;
          record = builtins.mapAttrs (_: builtins.attrNames) gathering.caisson.manifest.checkRecord;
          smoke = gathering.checks.x86_64-linux."lab/smoke".name;
        };
        expected = {
          published.x86_64-linux = [
            "evaluation"
            "lab/smoke"
            "lab/toplevel"
            "nas-1/smoke"
            "nas-1/toplevel"
            "registries"
          ];
          inManifest.x86_64-linux = [
            "evaluation"
            "lab/smoke"
            "lab/toplevel"
            "nas-1/smoke"
            "nas-1/toplevel"
            "registries"
          ];
          record.x86_64-linux = [
            "evaluation"
            "lab/smoke"
            "lab/toplevel"
            "nas-1/smoke"
            "nas-1/toplevel"
            "registries"
          ];
          smoke = "arm-smoke";
        };
      };

      # A disko configuration is evaluated once, with no system, and
      # declares its default check `format` for each system through
      # `checkDeclarations`. A disko configuration whose disko source
      # caisson refuses, here the stand-in nixos tree, is read from the
      # stand-in. Its check keeps the name `format` and fails with the
      # refusal.
      "test: a disko configuration whose source caisson refuses publishes its check format, which fails" =
        {
          expr =
            let
              diskoLib = caisson.mkLib {
                dependencies = mockDependencies // {
                  inherit nixosStub;
                };
                systems = [ "x86_64-linux" ];
                pkgSets = stubPkgSets { default = { }; };
                libOverlays = _lib: {
                  disko = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/disko");
                };
              };
              top = diskoLib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.disko.refused = lib.caisson.disko.mkConfiguration {
                      configModule = { };
                      ecosystemSrc = dependencies: dependencies.nixosStub;
                    };
                  };
              };
            in
            builtins.mapAttrs (_: check: !(builtins.tryEval check.drvPath).success) top.checks.x86_64-linux;
          expected = {
            format = true;
            registries = false;
          };
        };

      # The paths of the checks `toplevel` of the NixOS configuration
      # `laptop` and of the NixOS configuration `installer` nested in it
      # fork beneath `laptop`, where the path of the check of `laptop`
      # ends, so that check keeps its name.
      "test: a check whose path ends where the paths fork keeps its name" = {
        expr = names (
          topWith (
            { lib, ... }:
            {
              caisson.children.nixos.laptop = nixosConfiguration lib (
                { lib, ... }:
                {
                  caisson.children.nixos.installer = nixosConfiguration lib { };
                }
              );
            }
          )
        );
        expected.x86_64-linux = [
          "installer/toplevel"
          "registries"
          "toplevel"
        ];
      };

      "test: a check turned off stays in the manifest and is not gathered" = {
        expr =
          let
            recorded =
              gathering.caisson.manifest.children.system.x86_64-linux.children.nixos.nas-1.checks.x86_64-linux;
          in
          {
            names = builtins.attrNames recorded;
            enable = recorded.off.enable;
            gathered = gathering.checks.x86_64-linux ? off;
          };
        expected = {
          names = [
            "off"
            "smoke"
            "toplevel"
          ];
          enable = false;
          gathered = false;
        };
      };

      "test: a check record entry says where the check is declared" = {
        expr = builtins.removeAttrs gathering.caisson.manifest.checkRecord.x86_64-linux."lab/smoke" [
          "code"
        ];
        expected = {
          name = "lab/smoke";
          system = "x86_64-linux";
          from.check = "smoke";
          from.namePath = [
            {
              type = "structural";
              name = "lab";
            }
            {
              type = "system";
              name = "x86_64-linux";
            }
            {
              type = "nixos";
              name = "arm";
            }
          ];
          category = "eval";
          description = null;
          volatile = false;
          requiredFeatures = [ ];
          top = null;
        };
      };

      "test: a category a configuration declares applies to every check the top configuration gathers" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.checkCategories.hardware = {
                  description = "the machine boots on its hardware";
                  volatile = true;
                };
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  # A check of a volatile category is a fixed-output
                  # derivation.
                  caisson.checks.boots = {
                    derivation = check "boots" // {
                      drvAttrs.outputHash = builtins.hashString "sha256" "pass\n";
                    };
                    category = "hardware";
                  };
                };
              }
            );
          in
          {
            inherit (top.caisson.manifest.checkRecord.x86_64-linux.boots) category volatile;
            declared = builtins.attrNames top.caisson.manifest.checkCategories;
          };
        expected = {
          category = "hardware";
          volatile = true;
          declared = [
            "build"
            "eval"
            "format"
            "hardware"
            "qemu"
            "unit"
            "vm"
          ];
        };
      };

      # The category `lab`, which the NixOS configuration `nas-1`
      # declares, is declared for every check the top configuration gathers.
      # The top configuration's manifest publishes it in `checkCategoryRecord`,
      # with its description and its volatility. The `checkCategories`
      # of that manifest hold the categories the top configuration declares,
      # without `lab`. A category declared with different properties,
      # here `rack`, is refused where its entry is read, and the other
      # entries can still be read.
      "test: the check category record of a top configuration holds nested categories" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.checkCategories.rack.description = "the rack powers on";
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checkCategories.lab = {
                    description = "the machine passes the lab tests";
                    volatile = false;
                  };
                  caisson.checkCategories.rack.description = "the rack is cabled";
                };
              }
            );
            record = top.caisson.manifest.checkCategoryRecord;
          in
          {
            names = builtins.attrNames record;
            inherit (record) lab build;
            rackRefused = !(builtins.tryEval record.rack.description).success;
            inTopRecord = top.caisson.manifest.checkCategories ? lab;
          };
        expected = {
          names = [
            "build"
            "eval"
            "format"
            "lab"
            "qemu"
            "rack"
            "unit"
            "vm"
          ];
          lab = {
            description = "the machine passes the lab tests";
            volatile = false;
          };
          build = {
            description = "The artifact itself builds: a system closure, an activation package, a package.";
            volatile = false;
          };
          rackRefused = true;
          inTopRecord = false;
        };
      };

      # A flake-parts top configuration publishes the same record in the
      # flake's manifest.
      "test: a flake publishes the check category record of the categories its nested configurations declare" =
        {
          expr =
            let
              flake = checksLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    systems = [ "x86_64-linux" ];
                    caisson.children.nixos.nas-1 = nixosConfiguration lib {
                      caisson.checkCategories.lab.description = "the machine passes the lab tests";
                    };
                  };
              };
            in
            flake.caisson.manifest.checkCategoryRecord.lab;
          expected = {
            description = "the machine passes the lab tests";
            volatile = false;
          };
        };

      # The test top configuration of a check of the NixOS configuration
      # `nas-1` declares the category `lab`, and the top configuration's check
      # category record holds it. The categories that the test top
      # configuration of a check in `perSystem` of a flake-parts top configuration
      # declares are in the `checkCategories` of the top configuration's
      # manifest.
      "test: the check category record holds the categories of test top configurations" = {
        expr =
          let
            nested = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.suite.top = suiteTop;
                };
              }
            );
            atTop = checksLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                systems = [ "x86_64-linux" ];
                perSystem.caisson.checks.suite.top = suiteTop;
              };
            };
          in
          {
            record = nested.caisson.manifest.checkCategoryRecord.lab;
            inTopRecord = atTop.caisson.manifest.checkCategories ? lab;
          };
        expected = {
          record = {
            description = "the suite passes the lab tests";
            volatile = true;
          };
          inTopRecord = true;
        };
      };

      "test: a check whose category nothing declares is refused with the check and its file" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.smoke = {
                    derivation = check "smoke";
                    category = "undeclared";
                  };
                };
              }
            );
          in
          top.checks.x86_64-linux.smoke.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "the check `smoke` of the configuration at children\\.system\\.x86_64-linux\\.children\\.nixos\\.nas-1,\\s+declared at [^ ]*lib-overlays\\.nix:[0-9]+, names the category `undeclared`, which no";
        };
      };

      # The refusal says which configurations' categories count. A
      # top configuration that nests no deferred configuration gets no
      # sentence about deferred configurations.
      "test: an undeclared category is refused as declared by no configuration the top configuration gathers checks from" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.smoke = {
                      derivation = check "smoke";
                      category = "undeclared";
                    };
                  };
                }
              );
            in
            top.checks.x86_64-linux.smoke.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "^(?![\\s\\S]*deferred)[\\s\\S]*names the category `undeclared`, which no\\s+configuration the top configuration gathers checks from declares\\.\\s+Declare it in";
          };
        };

      "test: checks that still share a name are refused with their paths" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                perSystem.caisson.checks."nas-1/smoke" = {
                  derivation = check "top-smoke";
                  category = "eval";
                };
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.smoke = {
                    derivation = check "smoke";
                    category = "eval";
                  };
                };
                caisson.children.nixos.nas-2 = nixosConfiguration lib {
                  caisson.checks.smoke = {
                    derivation = check "other-smoke";
                    category = "eval";
                  };
                };
              }
            );
          in
          builtins.attrNames top.checks.x86_64-linux;
        expectedError = {
          type = "ThrownError";
          msg = "checks\\.x86_64-linux: these checks would be published under the same\\s+name, `nas-1/smoke`:\\s+check nas-1/smoke\\s+system x86_64-linux / nixos nas-1 / check smoke";
        };
      };

      # The NixOS configuration `host`, evaluated for both systems,
      # evaluates its NixOS configuration `inner` for x86_64-linux
      # alone, so `checks.x86_64-linux` receives the check `smoke` of
      # `inner` from each evaluation of `host`. Their paths differ in
      # the system of `host` alone, and the refusal prints them with
      # their systems.
      "test: checks that differ in a system are refused with their systems" = {
        expr =
          let
            top =
              (caisson.mkLib {
                dependencies = mockDependencies // {
                  inherit nixosStub;
                };
                defaultEcosystemSrc = dependencies: {
                  nixpkgs = dependencies.nixosStub;
                  nixos = dependencies.nixosStub;
                };
                systems = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                pkgSets = stubPkgSetsBySystem {
                  default = {
                    x86_64-linux = { };
                    aarch64-linux = { };
                  };
                };
                libOverlays = _lib: {
                  nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
                };
              }).caisson.structural.mkTopConfiguration
                {
                  moduleImports = _lib: [ ];
                  configModule =
                    { lib, ... }:
                    {
                      caisson.children.nixos.host = nixosConfiguration lib {
                        caisson.forChildren.systems = [ "x86_64-linux" ];
                        caisson.children.nixos.inner = nixosConfiguration lib {
                          caisson.checks.smoke = {
                            derivation = check "smoke";
                            category = "eval";
                          };
                        };
                      };
                    };
                };
          in
          builtins.attrNames top.checks.x86_64-linux;
        expectedError = {
          type = "ThrownError";
          msg = "checks\\.x86_64-linux: these checks would be published under the same\\s+name, `smoke`:\\s+system aarch64-linux / nixos host / system x86_64-linux / nixos inner / check smoke\\s+system x86_64-linux / nixos host / system x86_64-linux / nixos inner / check smoke";
        };
      };

      "test: listing the checks evaluates none of their derivations" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.smoke = {
                    derivation = throw "the derivation of `smoke` is evaluated";
                    category = "eval";
                  };
                };
              }
            );
          in
          {
            checks = names top;
            record = builtins.mapAttrs (_: builtins.attrNames) top.caisson.manifest.checkRecord;
          };
        expected = {
          checks.x86_64-linux = [
            "registries"
            "smoke"
            "toplevel"
          ];
          record.x86_64-linux = [
            "registries"
            "smoke"
            "toplevel"
          ];
        };
      };

      "test: a check that names no category is listed and refused when its derivation or category is read" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.smoke.derivation = check "smoke";
                  };
                }
              );
            in
            {
              names = builtins.attrNames top.checks.x86_64-linux;
              derivation = (builtins.tryEval top.checks.x86_64-linux.smoke.drvPath).success;
              category = (builtins.tryEval top.caisson.manifest.checkRecord.x86_64-linux.smoke.category).success;
            };
          expected = {
            names = [
              "registries"
              "smoke"
              "toplevel"
            ];
            derivation = false;
            category = false;
          };
        };

      "test: a check that names no category is refused with its file" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.smoke.derivation = check "smoke";
                };
              }
            );
          in
          top.checks.x86_64-linux.smoke.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "`caisson\\.checks\\.smoke` of the nixos configuration `nas-1`, defined at [^ ]*lib-overlays\\.nix:[0-9]+, declares a check and names no `category`";
        };
      };

      "test: an annotation with no check to annotate is listed and refused when its derivation or category is read" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.missing.description = "a check nothing declares";
                  };
                }
              );
            in
            {
              names = builtins.attrNames top.checks.x86_64-linux;
              derivation = (builtins.tryEval top.checks.x86_64-linux.missing.drvPath).success;
              category =
                (builtins.tryEval top.caisson.manifest.checkRecord.x86_64-linux.missing.category).success;
            };
          expected = {
            names = [
              "missing"
              "registries"
              "toplevel"
            ];
            derivation = false;
            category = false;
          };
        };

      "test: an annotation with no check to annotate is refused" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.missing.description = "a check nothing declares";
                };
              }
            );
          in
          top.checks.x86_64-linux.missing.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "annotates the check `missing`, and the configuration\\s+has no check of that name";
        };
      };

      # A configuration has the check `evaluation` only where none of
      # its other checks is enabled. The refusal of an annotation of
      # `evaluation` beside an enabled check names that check.
      "test: an annotation of the check evaluation beside an enabled check is refused with the enabled check" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.evaluation.enable = false;
                  };
                }
              );
            in
            top.checks.x86_64-linux.toplevel.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "annotates the check `evaluation`, and the configuration\\s+has no check of that name: it has the check `evaluation` only where none of\\s+its other checks is enabled, and its check `toplevel` is enabled\\.";
          };
        };

      "test: an annotation of the check evaluation beside enabled checks is refused with each of them" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.evaluation.description = "the configuration evaluates";
                  caisson.checks.smoke = {
                    derivation = check "smoke";
                    category = "eval";
                  };
                  caisson.checks.unit = {
                    derivation = check "unit";
                    category = "eval";
                  };
                };
              }
            );
          in
          top.checks.x86_64-linux.evaluation.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "its checks `smoke`, `toplevel`, and `unit` are enabled\\. Remove the entry, or turn\\s+off those checks\\.";
        };
      };

      "test: an annotation with `enable = false` and no check to annotate is not listed and fails the checks of its configuration alone" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.missing.enable = false;
                  };
                  caisson.children.nixos.pi = nixosConfiguration lib { };
                }
              );
            in
            confinement top;
          expected = {
            names = [
              "nas-1/toplevel"
              "pi/toplevel"
              "registries"
            ];
            failing = [ "nas-1/toplevel" ];
          };
        };

      "test: an annotation with `enable = false` and no check to annotate is refused" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.missing.enable = false;
                };
              }
            );
          in
          top.checks.x86_64-linux.toplevel.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "annotates the check `missing`, and the configuration\\s+has no check of that name";
        };
      };

      # A configuration whose entry of `caisson.checks`, entry of
      # `caisson.checkCategories` or `perSystem` the module system
      # refuses fails the checks it declares, and the names of every
      # check are read. The checks of the configurations beside it and
      # of the top configuration evaluate.
      "test: a misspelled field of an entry of caisson.checks fails the checks of its configuration alone" =
        {
          expr = confinement (failingTop {
            caisson.checks.toplevel.enabel = false;
          });
          expected = confined nas1Checks;
        };

      "test: a misspelled field of an entry of caisson.checks fails with the error of the module system" =
        {
          expr =
            (failingTop { caisson.checks.toplevel.enabel = false; }).checks.x86_64-linux."nas-1/smoke".drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "The option `caisson\\.checks\\.toplevel\\.enabel' does not exist";
          };
        };

      "test: an entry of caisson.checks whose enable is not a boolean fails the checks of its configuration alone" =
        {
          expr = confinement (failingTop {
            caisson.checks.smoke.enable = "no";
          });
          expected = confined nas1Checks;
        };

      "test: an entry of caisson.checks whose enable is not a boolean fails with the error of the module system" =
        {
          expr =
            (failingTop { caisson.checks.smoke.enable = "no"; }).checks.x86_64-linux."nas-1/toplevel".outPath;
          expectedError = {
            type = "ThrownError";
            msg = "A definition for option `caisson\\.checks\\.smoke\\.enable' is not of type `boolean'";
          };
        };

      "test: an entry of caisson.checks whose description is not a string fails the checks of its configuration alone" =
        {
          expr = confinement (failingTop {
            caisson.checks.smoke.description = 5;
          });
          expected = confined nas1Checks;
        };

      "test: an entry of caisson.checks whose description is not a string fails with the error of the module system" =
        {
          expr =
            (failingTop { caisson.checks.smoke.description = 5; }).checks.x86_64-linux."nas-1/toplevel".outPath;
          expectedError = {
            type = "ThrownError";
            msg = "A definition for option `caisson\\.checks\\.smoke\\.description' is not of type `null or string'";
          };
        };

      "test: an entry of caisson.checks whose category is not a string fails the checks of its configuration alone" =
        {
          expr = confinement (failingTop {
            caisson.checks.smoke.category = 5;
          });
          expected = confined nas1Checks;
        };

      # Nix catches a throw and no other error of evaluation, so these
      # tests read the names of the checks and the checks of the other
      # configurations, and the error of one check of the
      # configuration, without `tryEval`.
      "test: an entry of caisson.checks whose description refers to a missing attribute leaves the checks listed" =
        {
          expr =
            let
              host.hostName = "nas-1";
              checks =
                (failingTop {
                  caisson.checks.toplevel.description = "the system of ${host.hostNam} builds";
                }).checks.x86_64-linux;
            in
            {
              names = builtins.attrNames checks;
              others = builtins.all (name: builtins.isString checks.${name}.outPath) [
                "pi/smoke"
                "pi/toplevel"
                "registries"
              ];
            };
          expected = {
            inherit (confined nas1Checks) names;
            others = true;
          };
        };

      "test: an entry of caisson.checks whose description refers to a missing attribute fails each check of its configuration" =
        {
          expr =
            let
              host.hostName = "nas-1";
            in
            (failingTop {
              caisson.checks.toplevel.description = "the system of ${host.hostNam} builds";
            }).checks.x86_64-linux."nas-1/smoke".drvPath;
          expectedError = {
            type = "EvalError";
            msg = "attribute '[^']*hostNam[^']*' missing";
          };
        };

      "test: an entry of caisson.checks under perSystem of a flake-parts configuration whose derivation is a missing attribute leaves the checks listed" =
        {
          expr =
            let
              packages.hello = check "hello";
              checks =
                (failingTopWith (lib: {
                  caisson.children.flake-parts.sub = flakePartsWith lib {
                    caisson.checks.typo = {
                      derivation = packages.hellp;
                      category = "build";
                    };
                  };
                })).checks.x86_64-linux;
            in
            {
              names = builtins.attrNames checks;
              others = builtins.all (name: builtins.isString checks.${name}.outPath) (
                nas1Checks
                ++ [
                  "pi/smoke"
                  "pi/toplevel"
                  "registries"
                ]
              );
            };
          expected = {
            names =
              (confined [
                "sub/smoke"
                "typo"
              ]).names;
            others = true;
          };
        };

      "test: an entry of caisson.checks under perSystem of a flake-parts configuration whose derivation is a missing attribute fails each check of its configuration" =
        {
          expr =
            let
              packages.hello = check "hello";
            in
            (failingTopWith (lib: {
              caisson.children.flake-parts.sub = flakePartsWith lib {
                caisson.checks.typo = {
                  derivation = packages.hellp;
                  category = "build";
                };
              };
            })).checks.x86_64-linux."sub/smoke".drvPath;
          expectedError = {
            type = "EvalError";
            msg = "attribute '[^']*hellp[^']*' missing";
          };
        };

      # The names of the checks of a test top configuration are read to list
      # the checks, so an error other than a throw there fails the
      # listing.
      "test: an entry of caisson.checks whose test top configuration has checks that refer to a missing attribute fails the listing" =
        {
          expr =
            let
              tests.checks = { };
            in
            builtins.attrNames
              (failingTop {
                caisson.checks.suite.top.checks = tests.testChecks;
              }).checks.x86_64-linux;
          expectedError = {
            type = "EvalError";
            msg = "attribute '[^']*testChecks[^']*' missing";
          };
        };

      # A configuration whose checks are all turned off has the check
      # `evaluation`, which fails where the configuration does.
      "test: a configuration that turns off every check fails its check evaluation alone" = {
        expr = confinement (failingTop {
          caisson.checks.smoke.enable = false;
          caisson.checks.toplevel.enable = false;
          servicez.ssh = true;
        });
        expected = {
          names = [
            "evaluation"
            "registries"
            "smoke"
            "toplevel"
          ];
          failing = [ "evaluation" ];
        };
      };

      "test: a configuration that turns off every check fails its check evaluation with the error of the module system" =
        {
          expr =
            (failingTop {
              caisson.checks.smoke.enable = false;
              caisson.checks.toplevel.enable = false;
              servicez.ssh = true;
            }).checks.x86_64-linux.evaluation.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "The option `servicez' does not exist";
          };
        };

      "test: a misspelled field of an entry of caisson.checkCategories fails the checks of its configuration alone" =
        {
          expr = confinement (failingTop {
            caisson.checkCategories.eval.volatil = true;
          });
          expected = confined nas1Checks;
        };

      "test: a misspelled field of an entry of caisson.checkCategories fails with the error of the module system" =
        {
          expr =
            (failingTop { caisson.checkCategories.eval.volatil = true; })
            .checks.x86_64-linux."nas-1/smoke".drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "The option `caisson\\.checkCategories\\.eval\\.volatil' does not exist";
          };
        };

      # A test top configuration whose checks throw when they are read gives
      # the entry a single check, named after the entry, which fails
      # with that error.
      "test: an entry of caisson.checks whose test top configuration throws fails its check alone" = {
        expr = confinement (failingTop {
          caisson.checks.suite.top.checks = throw "the suite fails";
        });
        expected = confined [ "suite" ];
      };

      "test: an entry of caisson.checks whose test top configuration throws fails with that error" = {
        expr =
          (failingTop { caisson.checks.suite.top.checks = throw "the suite fails"; })
          .checks.x86_64-linux.suite.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "the suite fails";
        };
      };

      "test: an entry of caisson.checks whose test top configuration has no attribute set of checks for the system is refused" =
        {
          expr =
            (failingTop { caisson.checks.suite.top.checks.x86_64-linux = "none"; })
            .checks.x86_64-linux.suite.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.checks\\.suite` of the nixos configuration `nas-1`, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+declares the checks of a test top configuration, and\\s+`checks\\.x86_64-linux` of the test top configuration is not an attribute set of checks,\\s+but a string\\.";
          };
        };

      "test: an entry of caisson.checks whose test top configuration has checks that are not an attribute set fails its check alone" =
        {
          expr = confinement (failingTop {
            caisson.checks.suite.top.checks = 5;
          });
          expected = confined [ "suite" ];
        };

      "test: an entry of caisson.checks whose test top configuration has checks that are not an attribute set is refused" =
        {
          expr = (failingTop { caisson.checks.suite.top.checks = 5; }).checks.x86_64-linux.suite.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.checks\\.suite` of the nixos configuration `nas-1`, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+declares the checks of a test top configuration, and\\s+`checks` of the test top configuration is not an attribute set of checks by system,\\s+but an int\\.";
          };
        };

      "test: an entry of caisson.checks whose test top configuration has no checks is refused" = {
        expr = (failingTop { caisson.checks.suite.top = { }; }).checks.x86_64-linux.suite.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "`caisson\\.checks\\.suite` of the nixos configuration `nas-1`, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+declares the checks of a test top configuration, and\\s+the test top configuration has no `checks`\\.";
        };
      };

      # A check of a test top configuration under the name of another check
      # of the configuration is listed once, and refused where it is
      # read. The other checks evaluate.
      "test: a check of a test top configuration under the name of another check of a NixOS configuration fails alone" =
        {
          expr = confinement (failingTop {
            caisson.checks.suite-a = {
              derivation = check "suite-a";
              category = "eval";
            };
            caisson.checks.suite.top.checks.x86_64-linux.a = check "a";
          });
          expected = confined [ "suite-a" ];
        };

      "test: a check of a test top configuration under the name of another check of a NixOS configuration is refused" =
        {
          expr =
            (failingTop {
              caisson.checks.suite-a = {
                derivation = check "suite-a";
                category = "eval";
              };
              caisson.checks.suite.top.checks.x86_64-linux.a = check "a";
            }).checks.x86_64-linux.suite-a.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.checks\\.suite` of the nixos configuration `nas-1`, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+declares the check `suite-a` of its test top configuration, and the\\s+configuration declares another check of that name\\.";
          };
        };

      "test: a check of a test top configuration under the name of the check of a package of a flake-parts configuration fails alone" =
        {
          expr = confinement (
            failingTopWith (lib: {
              caisson.children.flake-parts.sub = flakePartsWith lib {
                packages.hello = check "hello";
                caisson.checks.hello.top.checks.x86_64-linux.package = check "package";
              };
            })
          );
          expected = {
            inherit
              (confined [
                "hello-package"
                "sub/smoke"
              ])
              names
              ;
            failing = [ "hello-package" ];
          };
        };

      "test: a check of a test top configuration under the name of the check of a package of a flake-parts configuration is refused" =
        {
          expr =
            (failingTopWith (lib: {
              caisson.children.flake-parts.sub = flakePartsWith lib {
                packages.hello = check "hello";
                caisson.checks.hello.top.checks.x86_64-linux.package = check "package";
              };
            })).checks.x86_64-linux.hello-package.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "`caisson\\.checks\\.hello` of the flake-parts configuration `sub`, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+declares the check `hello-package` of its test top configuration, and the\\s+configuration declares another check of that name\\.";
          };
        };

      # The categories a test top configuration declares are declared for the
      # checks of the top configuration that gathers its checks.
      "test: a category a test top configuration declares applies to its checks" = {
        expr =
          let
            top = failingTop {
              caisson.checks.suite.top = suiteTop;
            };
          in
          {
            inherit (confinement top) failing;
            inherit (top.caisson.manifest.checkRecord.x86_64-linux.suite-a) category volatile;
          };
        expected = {
          failing = [ ];
          category = "lab";
          volatile = true;
        };
      };

      "test: a category a test top configuration declares with other properties than its configuration fails its checks alone" =
        {
          expr = confinement (failingTop {
            caisson.checkCategories.lab.description = "the machine passes the lab tests";
            caisson.checks.suite.top = suiteTop;
          });
          expected = confined [ "suite-a" ];
        };

      "test: a category a test top configuration declares with other properties than its configuration fails with the conflict" =
        {
          expr =
            (failingTop {
              caisson.checkCategories.lab.description = "the machine passes the lab tests";
              caisson.checks.suite.top = suiteTop;
            }).checks.x86_64-linux.suite-a.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "the check category `lab` is declared with different properties";
          };
        };

      # A configuration that declares its checks under `perSystem` has
      # the check `evaluation` for each system in force where it is
      # declared that its children are not evaluated for.
      "test: a structural configuration whose children are evaluated for no system has the check evaluation on each system" =
        {
          expr = twoSystemsConfinement (
            { lib, ... }:
            {
              caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule = {
                  caisson.forChildren.systems = [ ];
                  misspeled = true;
                };
              };
            }
          );
          expected = evaluationOnBoth;
        };

      "test: a structural configuration whose children are evaluated for some systems has the check evaluation on each system" =
        {
          expr = twoSystemsConfinement (
            { lib, ... }:
            {
              caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule = {
                  caisson.forChildren.systems = [ "aarch64-linux" ];
                  misspeled = true;
                };
              };
            }
          );
          expected = evaluationOnBoth;
        };

      "test: a flake-parts configuration with no systems has the check evaluation on each system" = {
        expr = twoSystemsConfinement (
          { lib, ... }:
          {
            caisson.children.flake-parts.sub = lib.caisson.flake-parts.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                systems = [ ];
                misspeled = true;
              };
            };
          }
        );
        expected = evaluationOnBoth;
      };

      "test: a flake-parts configuration with some of the systems has the check evaluation on each system" =
        {
          expr = twoSystemsConfinement (
            { lib, ... }:
            {
              caisson.children.flake-parts.sub = lib.caisson.flake-parts.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule = {
                  systems = [ "aarch64-linux" ];
                  misspeled = true;
                };
              };
            }
          );
          expected = evaluationOnBoth;
        };

      # A top configuration has the check `registries` on each system in
      # force, including the systems its children, or its `systems`,
      # leave out.
      "test: a structural top configuration whose children are evaluated for no system has the check registries on each system" =
        {
          expr = twoSystemsConfinement { caisson.forChildren.systems = [ ]; };
          expected = registriesOnBoth;
        };

      "test: a flake-parts top configuration with no systems has the check registries on each system" = {
        expr = twoSystemsTopConfinement (
          twoSystemsLib.caisson.flake-parts.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule.systems = [ ];
          }
        );
        expected = registriesOnBoth;
      };

      "test: a flake-parts top configuration with some of the systems has the check registries on each system" =
        {
          expr = twoSystemsTopConfinement (
            twoSystemsLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule.systems = [ "aarch64-linux" ];
            }
          );
          expected = registriesOnBoth;
        };

      # A structural configuration that lists a system not in force
      # where it is declared in `caisson.forChildren.systems` is refused,
      # and the refusal fails every output of the top configuration, whether
      # or not a configuration nested in it is evaluated per system. No
      # check is published for that system.
      "test: a structural configuration that lists a system not in force fails the outputs of the top configuration" =
        {
          expr = builtins.attrNames (
            twoSystemsLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                    moduleImports = _lib: [ ];
                    configModule.caisson.forChildren.systems = [ "riscv64-linux" ];
                  };
                };
            }
          );
          expectedError = {
            type = "ThrownError";
            msg = "riscv64-linux[[:space:]]+is not among the systems in force where it is declared \\(x86_64-linux, aarch64-linux\\)";
          };
        };

      "test: a structural configuration that lists a system not in force fails the check names with a nix-unit configuration nested in it" =
        {
          expr =
            builtins.mapAttrs (_: builtins.attrNames)
              (twoSystemsLib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule =
                        { lib, ... }:
                        {
                          caisson.forChildren.systems = [ "riscv64-linux" ];
                          caisson.children.nix-unit.inner = lib.caisson.nix-unit.mkConfiguration {
                            configModule = { };
                          };
                        };
                    };
                  };
              }).checks;
          expectedError = {
            type = "ThrownError";
            msg = "riscv64-linux[[:space:]]+is not among the systems in force where it is declared \\(x86_64-linux, aarch64-linux\\)";
          };
        };

      # `caisson.checks.evaluation.enable = false` under `perSystem`
      # turns the check off on the systems of the children.
      "test: a structural configuration turns its check evaluation off on the systems of its children" = {
        expr = twoSystemsConfinement (
          { lib, ... }:
          {
            caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                caisson.forChildren.systems = [ "aarch64-linux" ];
                perSystem.caisson.checks.evaluation.enable = false;
              };
            };
          }
        );
        expected = {
          x86_64-linux = {
            names = [
              "evaluation"
              "registries"
            ];
            failing = [ ];
          };
          aarch64-linux = {
            names = [ "registries" ];
            failing = [ ];
          };
        };
      };

      # `perSystem` of a structural configuration and of a flake-parts
      # configuration is checked as the configuration is.
      "test: a misspelled option under perSystem of a structural configuration fails its checks alone" = {
        expr = confinement (
          failingTopWith (lib: {
            caisson.children.structural.lab = structuralWith lib { checkz = { }; };
          })
        );
        expected = confined [ "lab/smoke" ];
      };

      "test: a misspelled option under perSystem of a structural configuration fails with the error of the module system" =
        {
          expr =
            (failingTopWith (lib: {
              caisson.children.structural.lab = structuralWith lib { checkz = { }; };
            })).checks.x86_64-linux."lab/smoke".drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "The option `perSystem\\.x86_64-linux\\.checkz' does not exist";
          };
        };

      "test: a misspelled field of an entry of caisson.checks under perSystem of a structural configuration fails its checks alone" =
        {
          expr = confinement (
            failingTopWith (lib: {
              caisson.children.structural.lab = structuralWith lib { caisson.checks.smoke.enabel = false; };
            })
          );
          expected = confined [ "lab/smoke" ];
        };

      "test: a misspelled option under perSystem of a flake-parts configuration fails its checks alone" =
        {
          expr = confinement (
            failingTopWith (lib: {
              caisson.children.flake-parts.sub = flakePartsWith lib { packagez.hello = check "hello"; };
            })
          );
          expected = confined [ "sub/smoke" ];
        };

      "test: a misspelled option under perSystem of a flake-parts configuration fails with the error of the module system" =
        {
          expr =
            (failingTopWith (lib: {
              caisson.children.flake-parts.sub = flakePartsWith lib { packagez.hello = check "hello"; };
            })).checks.x86_64-linux."sub/smoke".drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "The option `perSystem\\.x86_64-linux\\.packagez' does not exist";
          };
        };

      "test: a misspelled field of an entry of caisson.checks under perSystem of a flake-parts configuration fails its checks alone" =
        {
          expr = confinement (
            failingTopWith (lib: {
              caisson.children.flake-parts.sub = flakePartsWith lib {
                caisson.checks.smoke.enabel = false;
              };
            })
          );
          expected = confined [ "sub/smoke" ];
        };

      # The configuration whose `perSystem` defines an option that does
      # not exist still fails where its value is read.
      "test: a configuration with a misspelled option under perSystem fails where its value is read" = {
        expr =
          let
            children =
              (failingTopWith (lib: {
                caisson.children.structural.lab = structuralWith lib { checkz = { }; };
                caisson.children.flake-parts.sub = flakePartsWith lib { packagez.hello = check "hello"; };
              })).caisson.manifest.children;
            fails = value: !(builtins.tryEval (builtins.deepSeq value value)).success;
          in
          {
            lab = fails (builtins.attrNames children.structural.lab.value.config.allSystems.x86_64-linux);
            sub = fails (builtins.attrNames children.flake-parts.sub.value.config.flake.packages.x86_64-linux);
          };
        expected = {
          lab = true;
          sub = true;
        };
      };

      "test: a check with no category and `enable = false` is not listed and fails the other checks of its configuration" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.smoke = {
                      derivation = check "smoke";
                      enable = false;
                    };
                  };
                }
              );
            in
            {
              names = builtins.attrNames top.checks.x86_64-linux;
              derivation = (builtins.tryEval top.checks.x86_64-linux.toplevel.drvPath).success;
            };
          expected = {
            names = [
              "registries"
              "toplevel"
            ];
            derivation = false;
          };
        };

      # The configuration has no check that is enabled, so it has the
      # check `evaluation`, which fails with the refusal.
      "test: a check under the name of a default check with `enable = false` is not listed and fails the check evaluation" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.toplevel = {
                      derivation = check "toplevel";
                      category = "eval";
                      enable = false;
                    };
                  };
                }
              );
            in
            {
              names = builtins.attrNames top.checks.x86_64-linux;
              derivation = (builtins.tryEval top.checks.x86_64-linux.evaluation.drvPath).success;
            };
          expected = {
            names = [
              "evaluation"
              "registries"
            ];
            derivation = false;
          };
        };

      "test: a check under the name of a default check is listed and refused when its derivation or category is read" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.toplevel = {
                      derivation = check "toplevel";
                      category = "eval";
                    };
                  };
                }
              );
            in
            {
              names = builtins.attrNames top.checks.x86_64-linux;
              derivation = (builtins.tryEval top.checks.x86_64-linux.toplevel.drvPath).success;
              category =
                (builtins.tryEval top.caisson.manifest.checkRecord.x86_64-linux.toplevel.category).success;
            };
          expected = {
            names = [
              "registries"
              "toplevel"
            ];
            derivation = false;
            category = false;
          };
        };

      "test: a check under the name of a default check is refused" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checks.toplevel = {
                    derivation = check "toplevel";
                    category = "eval";
                  };
                };
              }
            );
          in
          top.checks.x86_64-linux.toplevel.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "`caisson\\.checks\\.toplevel` of the nixos configuration `nas-1`, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+sets a `derivation`, and the nixos integration declares a\\s+default check named `toplevel`, which checks this:\\s+the system closure of the NixOS configuration builds";
        };
      };

      # The flake-parts integration adds the check `<package>-package`
      # for each package of the flake. An entry of flake-parts' `checks`
      # under that name is refused with the option the flake defines,
      # its position, and the check the integration adds, and the
      # message names the fixes that apply to an entry of `checks`.
      "test: a flake-parts check under the name of the check of a package is refused with its option" = {
        expr =
          let
            flake = checksLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                perSystem = {
                  packages.hello = check "hello";
                  checks.hello-package = check "cowsay";
                };
              };
            };
          in
          flake.checks.x86_64-linux.hello-package.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "`checks\\.hello-package` of the flake-parts top configuration, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+defines a check under the name of a default check: the flake-parts integration\\s+adds the check `hello-package` itself, which checks this:\\s+the package `hello` of the flake builds\\s+Rename `checks\\.hello-package`\\. To give the default check a category or a\\s+description, or to turn it off, define `caisson\\.checks\\.hello-package` without a\\s+`derivation` in place of `checks\\.hello-package`\\.";
        };
      };

      # An entry of `checks` that `caisson.checks` annotates is still
      # the entry the flake defines, and the refusal names it.
      "test: an annotated flake-parts check under the name of the check of a package is refused with its option" =
        {
          expr =
            let
              flake = checksLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule = {
                  perSystem = {
                    packages.hello = check "hello";
                    checks.hello-package = check "cowsay";
                    caisson.checks.hello-package.category = "eval";
                  };
                };
              };
            in
            flake.checks.x86_64-linux.hello-package.drvPath;
          expectedError = {
            type = "ThrownError";
            msg = "`checks\\.hello-package` of the flake-parts top configuration, defined at [^ ]*lib-overlays\\.nix:[0-9]+, [^ ]*lib-overlays\\.nix:[0-9]+,\\s+defines a check under the name of a default check";
          };
        };

      # An entry of `caisson.checks` with a `derivation` under the name
      # of the check of a package is refused with its option, and the
      # message says what the default check checks.
      "test: a flake-parts caisson.checks entry under the name of the check of a package is refused" = {
        expr =
          let
            flake = checksLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                perSystem = {
                  packages.hello = check "hello";
                  caisson.checks.hello-package = {
                    derivation = check "cowsay";
                    category = "eval";
                  };
                };
              };
            };
          in
          flake.checks.x86_64-linux.hello-package.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "`caisson\\.checks\\.hello-package` of the flake-parts top configuration, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+sets a `derivation`, and the flake-parts integration declares a\\s+default check named `hello-package`, which checks this:\\s+the package `hello` of the flake builds\\s+Declare the check under another name, or leave `derivation` out to\\s+annotate the default check\\.";
        };
      };

      "test: the top configuration records its stages" = {
        expr =
          let
            top = topWith {
              caisson.checkStages.quick = {
                description = "the checks that evaluate";
                select = entry: entry.category == "eval";
              };
            };
          in
          {
            inherit (top.caisson.manifest.checkStages.quick) description;
            selects = top.caisson.manifest.checkStages.quick.select { category = "eval"; };
          };
        expected = {
          description = "the checks that evaluate";
          selects = true;
        };
      };

      # A stage declared in the NixOS configuration `nas-1` fails the
      # checks of `nas-1` with the refusal. The names of the checks are
      # read, and the check of `pi` evaluates.
      "test: a stage declared inside the top configuration is refused in its checks" = {
        expr =
          let
            top = stagedTop;
          in
          top.checks.x86_64-linux."nas-1/smoke".drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "the check `smoke` belongs to the configuration at\\s+children\\.system\\.x86_64-linux\\.children\\.nixos\\.nas-1, which declares stages of checks\\s+\\(`caisson\\.checkStages`\\)";
        };
      };

      "test: a stage declared inside the top configuration leaves the other checks" = {
        expr = {
          names = builtins.attrNames stagedTop.checks.x86_64-linux;
          pi = stagedTop.checks.x86_64-linux."pi/smoke".drvPath;
        };
        expected = {
          names = [
            "nas-1/smoke"
            "nas-1/toplevel"
            "pi/smoke"
            "pi/toplevel"
            "registries"
          ];
          pi = (check "pi-smoke").drvPath;
        };
      };

      # A category that the NixOS configurations `nas-1` and `pi`
      # declare with different descriptions fails each check of the
      # category with the refusal, in `checks`.
      "test: a check category declared with different properties fails its checks" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib {
                  caisson.checkCategories.lab.description = "the machine passes the lab tests";
                  caisson.checks.lab = {
                    derivation = check "nas-1-lab";
                    category = "lab";
                  };
                };
                caisson.children.nixos.pi = nixosConfiguration lib {
                  caisson.checkCategories.lab.description = "the board passes the lab tests";
                };
              }
            );
          in
          top.checks.x86_64-linux.lab.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "the check category `lab` is declared with different properties";
        };
      };

      "test: a flake annotates the entries of checks under perSystem" = {
        expr =
          let
            flake = checksLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  perSystem = {
                    checks.treefmt = check "treefmt";
                    checks.bare = check "bare";
                    caisson.checks.treefmt.category = "format";
                    caisson.checks.declared = {
                      derivation = check "declared";
                      category = "unit";
                      description = "the unit tests pass";
                    };
                  };
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.smoke = {
                      derivation = check "smoke";
                      category = "eval";
                    };
                  };
                };
            };
            record = flake.caisson.manifest.checkRecord.x86_64-linux;
          in
          {
            published = names flake;
            categories = builtins.mapAttrs (_: entry: entry.category) record;
            treefmtPositions = builtins.length record.treefmt.code;
            description = record.declared.description;
          };
        expected = {
          published.x86_64-linux = [
            "bare"
            "declared"
            "registries"
            "smoke"
            "toplevel"
            "treefmt"
          ];
          categories = {
            bare = "build";
            declared = "unit";
            smoke = "eval";
            toplevel = "build";
            registries = "eval";
            treefmt = "format";
          };
          treefmtPositions = 2;
          description = "the unit tests pass";
        };
      };

      "test: a top configuration with no declared checks gathers the default checks alone" = {
        expr =
          let
            top = topWith (
              { lib, ... }:
              {
                caisson.children.nixos.nas-1 = nixosConfiguration lib { };
              }
            );
          in
          {
            checks = names top;
            record = builtins.mapAttrs (_: builtins.attrNames) top.caisson.manifest.checkRecord;
          };
        expected = {
          checks.x86_64-linux = [
            "registries"
            "toplevel"
          ];
          record.x86_64-linux = [
            "registries"
            "toplevel"
          ];
        };
      };

      "test: a check with `top` publishes the checks of the test top configuration under its name" = {
        expr =
          let
            flake = checksLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                perSystem = {
                  # A test top configuration that publishes a check record.
                  caisson.checks.basic.top = {
                    checks.x86_64-linux = {
                      smoke = check "smoke";
                      plain = check "plain";
                    };
                    caisson.manifest.checkRecord.x86_64-linux.smoke = {
                      category = "eval";
                      description = "the smoke test passes";
                    };
                  };
                  # A flake that is no top configuration, with a category for
                  # its checks.
                  caisson.checks.other = {
                    top.checks.x86_64-linux.a = check "a";
                    category = "unit";
                  };
                };
              };
            };
            # The record entries of the checks of the test top configurations,
            # beside which the top configuration records its default check
            # `registries`.
            record = builtins.removeAttrs flake.caisson.manifest.checkRecord.x86_64-linux [ "registries" ];
          in
          {
            published = builtins.attrNames record;
            smoke = flake.checks.x86_64-linux.basic-smoke.name;
            categories = builtins.mapAttrs (_: entry: entry.category) record;
            descriptions = builtins.mapAttrs (_: entry: entry.description) record;
            tops = builtins.mapAttrs (_: entry: entry.top) record;
          };
        expected = {
          published = [
            "basic-plain"
            "basic-smoke"
            "other-a"
          ];
          smoke = "smoke";
          categories = {
            basic-plain = "build";
            basic-smoke = "eval";
            other-a = "unit";
          };
          descriptions = {
            basic-plain = null;
            basic-smoke = "the smoke test passes";
            other-a = null;
          };
          tops = {
            basic-plain = {
              name = "basic";
              check = "plain";
              record = null;
            };
            basic-smoke = {
              name = "basic";
              check = "smoke";
              record = {
                category = "eval";
                description = "the smoke test passes";
              };
            };
            other-a = {
              name = "other";
              check = "a";
              record = null;
            };
          };
        };
      };

      "test: a check with both `top` and `derivation` is refused" = {
        expr =
          let
            flake = checksLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                perSystem.caisson.checks.basic = {
                  top.checks.x86_64-linux.smoke = check "smoke";
                  derivation = check "basic";
                  category = "eval";
                };
              };
            };
          in
          flake.checks.x86_64-linux.basic-smoke.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "`caisson\\.checks\\.basic` of the flake-parts top configuration, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+sets both a `derivation` and a `top`";
        };
      };

      "test: a refused check with `top` and `enable = false` lists none of the checks of its test top configuration and fails the other checks of its configuration" =
        {
          expr =
            let
              flake = checksLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule = {
                  perSystem = {
                    checks.plain = check "plain";
                    caisson.checks.basic = {
                      top.checks.x86_64-linux.smoke = check "smoke";
                      derivation = check "basic";
                      category = "eval";
                      enable = false;
                    };
                  };
                };
              };
            in
            confinement flake;
          expected = {
            names = [
              "plain"
              "registries"
            ];
            failing = [
              "plain"
              "registries"
            ];
          };
        };

      "test: a check with `top` beside an entry of `checks` of the same name lists the checks of its test top configuration and refuses each" =
        {
          expr =
            let
              flake = checksLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule = {
                  perSystem = {
                    checks.basic = check "basic";
                    checks.plain = check "plain";
                    caisson.checks.basic.top.checks.x86_64-linux.smoke = check "smoke";
                  };
                };
              };
            in
            {
              names = builtins.attrNames flake.checks.x86_64-linux;
              derivation = (builtins.tryEval flake.checks.x86_64-linux.basic-smoke.drvPath).success;
              plain = flake.checks.x86_64-linux.plain.name;
            };
          expected = {
            names = [
              "basic-smoke"
              "plain"
              "registries"
            ];
            derivation = false;
            plain = "plain";
          };
        };

      "test: a check with `top` beside an entry of `checks` of the same name is refused" = {
        expr =
          let
            flake = checksLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                perSystem = {
                  checks.basic = check "basic";
                  caisson.checks.basic.top.checks.x86_64-linux.smoke = check "smoke";
                };
              };
            };
          in
          flake.checks.x86_64-linux.basic-smoke.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "`perSystem\\.caisson\\.checks\\.basic`, defined at [^ ]*lib-overlays\\.nix:[0-9]+,\\s+sets a `top`, and `checks\\.basic` is defined as well";
        };
      };

      "test: a check with `top` under the name of a default check lists the checks of its test top configuration and refuses each" =
        {
          expr =
            let
              top = topWith (
                { lib, ... }:
                {
                  caisson.children.nixos.nas-1 = nixosConfiguration lib {
                    caisson.checks.toplevel.top.checks.x86_64-linux.smoke = check "smoke";
                  };
                }
              );
            in
            {
              names = builtins.attrNames top.checks.x86_64-linux;
              derivation = (builtins.tryEval top.checks.x86_64-linux.toplevel-smoke.drvPath).success;
              toplevel = builtins.isString top.checks.x86_64-linux.toplevel.outPath;
            };
          expected = {
            names = [
              "registries"
              "toplevel"
              "toplevel-smoke"
            ];
            derivation = false;
            toplevel = true;
          };
        };

      "test: a flake-parts annotation with `enable = false` and no check to annotate is not listed and fails the checks of its configuration alone" =
        {
          expr =
            let
              flake = checksLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    perSystem = {
                      checks.mine = check "mine";
                      caisson.checks.mien.enable = false;
                    };
                    caisson.children.flake-parts.other = lib.caisson.flake-parts.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule.perSystem.checks.theirs = check "theirs";
                    };
                  };
              };
            in
            confinement flake;
          expected = {
            names = [
              "mine"
              "registries"
              "theirs"
            ];
            failing = [
              "mine"
              "registries"
            ];
          };
        };

      "test: a flake-parts annotation with `enable = false` and no check to annotate is refused" = {
        expr =
          let
            flake = checksLib.caisson.flake-parts.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule.perSystem = {
                checks.mine = check "mine";
                caisson.checks.mien.enable = false;
              };
            };
          in
          flake.checks.x86_64-linux.mine.drvPath;
        expectedError = {
          type = "ThrownError";
          msg = "annotates the check `mien`, and the configuration\\s+has no check of that name: the flake-parts integration declares no default\\s+check `mien`, and no module defines `checks\\.mien` for the system";
        };
      };
    };

  # `upgrades` on `lib.caisson.mkLib`: the default updater of each
  # dependency, recorded on the dependency in the lib manifest at
  # `upgrade`, with the native default for a dependency it does not
  # name, and refused when it names no dependency or carries anything
  # but data.
  upgrades =
    let
      tree = {
        outPath = "/probe";
        pin.system = "flake";
      };
      dependencies = {
        caisson = tree;
        colmena = tree;
        nixpkgs = tree;
      };
      manifestOf =
        upgrades:
        (lib.caisson.mkLib {
          inherit dependencies upgrades;
          projects = _dependencies: { };
        }).caisson-core.libManifest;
      recorded =
        (manifestOf {
          caisson.updater = "release";
          colmena = {
            updater = "tag";
            args = {
              pattern = "^v[0-9]+\\.[0-9]+\\.[0-9]+$";
              upperBound = 2;
              prerelease = false;
            };
          };
        }).dependencies;
      refusal = upgrades: builtins.attrNames (manifestOf upgrades).dependencies;
    in
    {
      "test: upgrades on lib.caisson.mkLib records each entry on its dependency with the file and line number that declared it" =
        {
          expr = {
            caisson = builtins.removeAttrs recorded.caisson.upgrade [ "position" ];
            colmena = builtins.removeAttrs recorded.colmena.upgrade [ "position" ];
            positionFields = builtins.attrNames recorded.colmena.upgrade.position;
            file = builtins.match ".*lib-overlays\\.nix" recorded.colmena.upgrade.position.file != null;
            inStore = builtins.substring 0 1 recorded.colmena.upgrade.position.file == "/";
            ordered = recorded.caisson.upgrade.position.line < recorded.colmena.upgrade.position.line;
            identity = recorded.colmena.pin.system;
          };
          expected = {
            caisson = {
              updater = "release";
              args = { };
            };
            colmena = {
              updater = "tag";
              args = {
                pattern = "^v[0-9]+\\.[0-9]+\\.[0-9]+$";
                upperBound = 2;
                prerelease = false;
              };
            };
            positionFields = [
              "file"
              "line"
              "project"
            ];
            file = true;
            inStore = false;
            ordered = true;
            identity = "flake";
          };
        };

      "test: a dependency upgrades does not name carries the native default with no position" = {
        expr = {
          named = recorded.nixpkgs.upgrade;
          none = (manifestOf null).dependencies.caisson.upgrade;
        };
        expected =
          let
            native = {
              updater = "native";
              args = { };
              position = null;
            };
          in
          {
            named = native;
            none = native;
          };
      };

      # A dependency declared as a `follows` has no lock entry to move:
      # an `upgrades` entry for it is refused with the input it follows,
      # and with no entry it carries the native default.
      "test: an upgrades entry for a dependency that follows another input is refused with the input it follows" =
        {
          expr =
            (lib.caisson.mkLib {
              dependencies = dependencies // {
                nixpkgs-lib = tree // {
                  pin = tree.pin // {
                    follows = [ "nixpkgs" ];
                  };
                };
              };
              projects = _dependencies: { };
              upgrades.nixpkgs-lib = {
                updater = "tag";
                args.pattern = "^v";
              };
            }).caisson-core.libManifest.dependencies;
          expectedError = {
            type = "ThrownError";
            msg = "mkLib: `upgrades` names `nixpkgs-lib`, which follows `nixpkgs`\\.";
          };
        };

      "test: a dependency that follows another input and that upgrades does not name carries the native default" =
        {
          expr =
            (lib.caisson.mkLib {
              dependencies = dependencies // {
                nixpkgs-lib = tree // {
                  pin = tree.pin // {
                    follows = [ "nixpkgs" ];
                  };
                };
              };
              projects = _dependencies: { };
            }).caisson-core.libManifest.dependencies.nixpkgs-lib.upgrade;
          expected = {
            updater = "native";
            args = { };
            position = null;
          };
        };

      "test: an upgrades entry naming no dependency is refused with the dependencies there are" = {
        expr = refusal { missing.updater = "tag"; };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades` names `missing`, which is not a dependency of this composition\\. The dependencies passed to mkLib are `caisson`, `colmena`, `nixpkgs`\\.";
        };
      };

      "test: an updater argument that could carry code is refused" = {
        expr = refusal {
          colmena = {
            updater = "tag";
            args = {
              pattern = "^v";
              program = ./lib-overlays.nix;
              run = _: "code";
            };
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades\\.colmena\\.args` holds `program` \\(a path\\), `run` \\(a function\\)\\. An updater argument is data";
        };
      };

      "test: an updater argument holding a store path is refused" = {
        expr = refusal {
          colmena = {
            updater = "tag";
            args.program = "${./lib-overlays.nix}";
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades\\.colmena\\.args` holds `program` \\(a string with a store path in it\\)";
        };
      };

      "test: an updater argument that is a derivation or a list is refused" = {
        expr = refusal {
          colmena = {
            updater = "tag";
            args = {
              package = {
                type = "derivation";
                outPath = "/drv";
              };
              patterns = [ "^v" ];
            };
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades\\.colmena\\.args` holds `package` \\(a derivation\\), `patterns` \\(a list\\)";
        };
      };

      "test: an upgrades entry with a field other than updater and args is refused" = {
        expr = refusal {
          colmena = {
            updater = "tag";
            arg.pattern = "^v";
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades\\.colmena` has `arg`\\. An entry of `upgrades` holds `updater` and";
        };
      };

      "test: an upgrades entry naming no updater is refused" = {
        expr = refusal { colmena.args.pattern = "^v"; };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades\\.colmena` names no `updater`";
        };
      };

      "test: an updater named by anything but a non-empty string is refused" = {
        expr = refusal { colmena.updater = ""; };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades\\.colmena\\.updater` is an empty string";
        };
      };

      "test: an upgrades entry given as a string is described by its value" = {
        expr = refusal { colmena = "tag"; };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades\\.colmena` is a string \\(\"tag\"\\)\\. An entry of `upgrades` names a";
        };
      };

      "test: upgrades arguments given as a string are described by their value" = {
        expr = refusal {
          colmena = {
            updater = "tag";
            args = "^v";
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib: `upgrades\\.colmena\\.args` is a string \\(\"\\^v\"\\)\\. `args` is an attribute set of";
        };
      };

      "test: upgrades that is not an attribute set is refused" = {
        expr = refusal [ "colmena" ];
        expectedError = {
          type = "ThrownError";
          msg = "mkLib expects `upgrades` to be an attribute set of default updaters keyed by";
        };
      };
    };

  # The nemacs integration takes the core module of the class from the
  # registry, where the nemacs project registers it. This composition
  # lists no nemacs project, so no module declares `build.package`. Its
  # top configuration declares the nemacs configuration `ed`, which leaves it
  # at that, and `stand-in`, whose module declares `build.package` in
  # place of the core module of nemacs.
  nemacs =
    let
      nemacsLib = caisson.mkLib {
        dependencies = mockDependencies;
        name = "nemacs-probe";
        systems = [ "x86_64-linux" ];
        pkgSets = stubPkgSets { default = { }; };
        libOverlays = _lib: {
          nemacs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nemacs");
        };
      };
      top = nemacsLib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.nemacs = {
              ed = lib.caisson.nemacs.mkConfiguration { configModule = { }; };
              stand-in = lib.caisson.nemacs.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    options.build.package = lib.mkOption { default = "the editor"; };
                  };
              };
            };
          };
      };
      children = top.caisson.manifest.children.system.x86_64-linux.children.nemacs;
    in
    {
      "test: a nemacs configuration with no core module is refused with the project to list" = {
        expr = children.ed.outputs.package;
        expectedError = {
          type = "ThrownError";
          msg = "the nemacs configuration `ed` for x86_64-linux has no option `build\\.package`: no core module of nemacs is\\s+registered for the class nemacs\\.[\\s\\S]*List the nemacs project in the `projects` of mkLib";
        };
      };

      "test: the refusal of a nemacs configuration with no core module fails its value" = {
        expr = children.ed.value.config;
        expectedError = {
          type = "ThrownError";
          msg = "no core module of nemacs is\\s+registered for the class nemacs";
        };
      };

      "test: a nemacs configuration with no core module leaves those beside it" = {
        expr = {
          package = children.stand-in.outputs.package;
          published = builtins.attrNames top.configurations.nemacs;
        };
        expected = {
          package = "the editor";
          published = [
            "ed"
            "stand-in"
          ];
        };
      };
    };

  # `systems` on `lib.caisson.mkLib`: a list of system strings. An
  # element that is not a string is named by its index and its type.
  mkLibSystems = {
    "test: systems with an element that is not a string name it by index and type" = {
      expr =
        (lib.caisson.mkLib {
          dependencies = { };
          projects = _dependencies: { };
          systems = [
            "x86_64-linux"
            null
          ];
        }).caisson-core.libManifest.systems;
      expectedError = {
        type = "ThrownError";
        msg = "mkLib expects `systems` to be a list of system strings \\(e\\.g\\.\n *`\\[ \"x86_64-linux\" \\]`\\), but it holds elements that are not strings:\n *index 1 has type null\\.";
      };
    };
  };

  # `projects` on `lib.caisson.mkLib`: a function of the dependencies
  # returning the consumed projects by name, refused in any other
  # shape with a message that shows the function.
  projects =
    let
      refusal =
        projects:
        builtins.attrNames
          (lib.caisson.mkLib {
            dependencies = { };
            inherit projects;
          }).caisson-core.libManifest.projects;
    in
    {
      "test: projects given as an attribute set is refused with the function form" = {
        expr = refusal { caisson = { }; };
        expectedError = {
          type = "ThrownError";
          msg = "mkLib expects `projects` to be a function of `dependencies` returning\n *the consumed projects keyed by project name,\n *`dependencies: \\{ inherit \\(dependencies\\) my-dep; \\}`, but got\n *a set";
        };
      };

      "test: projects returning anything but an attribute set is refused" = {
        expr = refusal (_dependencies: [ ]);
        expectedError = {
          type = "ThrownError";
          msg = "mkLib expects `projects` to return an attribute set of the consumed\n *projects keyed by project name, but it returned a list";
        };
      };
    };

  # A project whose registries hold, beside the entries it uses, an
  # entry directory with no default.nix (`notes`) and an entry whose
  # file throws (`wip`), in its modules, its lib overlays, and its
  # package overlays (tests/unit/fixtures/unselected-entries). Nothing
  # selects those entries. They fail what reads them alone: the project
  # exports them under their names, and a flake that lists the project
  # registers them under `producer/<name>` and composes the entries
  # beside them.
  unselectedEntries =
    let
      fixture = ./fixtures/unselected-entries;
      # The integrations the test compositions register, and the entry
      # `default`, which a selection of every registered entry would
      # not leave alone.
      selecting =
        default: lib:
        builtins.map (name: lib.caisson-core.libManifest.libOverlays.${name}) [
          "flake-parts"
          "structural"
          default
        ];
      producerLib = caisson.mkLib {
        dependencies = mockDependencies;
        name = "producer";
        systems = [ "x86_64-linux" ];
        libOverlayImports = selecting "default";
        modules = lib: lib.caisson-core.mkModules (fixture + "/modules");
        libOverlays = lib: lib.caisson-core.mkLibOverlays (fixture + "/lib-overlays");
        pkgOverlays = lib: lib.caisson-core.mkPkgOverlays (fixture + "/pkg-overlays");
      };
      producer = producerLib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule = { };
      };
      exports = producer.caisson.manifest.outputs.exports;
      consumer = caisson.mkLib {
        dependencies = mockDependencies;
        projects = _dependencies: { inherit producer; };
        libOverlayImports = selecting "producer/default";
      };
      registered = consumer.caisson-core.libManifest;
      fromProducer = registry: builtins.filter (lib.hasPrefix "producer/") (builtins.attrNames registry);
      reads = value: (builtins.tryEval (builtins.seq value true)).success;
    in
    {
      "test: an unselected stray or throwing module of a project fails only what reads it" = {
        expr = {
          exported = builtins.attrNames exports.modules.nixos;
          registered = fromProducer registered.modules.nixos;
          service = reads consumer.caisson.modules.nixos."producer/service".key;
          notes = reads consumer.caisson.modules.nixos."producer/notes".key;
          wip = reads (builtins.head consumer.caisson.modules.nixos."producer/wip".imports).key;
        };
        expected = {
          exported = [
            "notes"
            "service"
            "wip"
          ];
          registered = [
            "producer/notes"
            "producer/service"
            "producer/wip"
          ];
          service = true;
          notes = false;
          wip = true;
        };
      };

      "test: an unselected stray or throwing lib overlay of a project fails only what reads it" = {
        expr = {
          exported = builtins.attrNames exports.libOverlays;
          registered = fromProducer registered.libOverlays;
          composed = consumer.producerGreeting;
          default = reads registered.libOverlays."producer/default".overlay;
          notes = reads registered.libOverlays."producer/notes";
          wip = reads registered.libOverlays."producer/wip";
        };
        # The project registers the integrations flake-parts and
        # structural, as every test composition does, and exports them.
        expected = {
          exported = [
            "default"
            "flake-parts"
            "notes"
            "structural"
            "wip"
          ];
          registered = [
            "producer/default"
            "producer/flake-parts"
            "producer/notes"
            "producer/structural"
            "producer/wip"
          ];
          composed = "hello";
          default = true;
          notes = false;
          wip = false;
        };
      };

      "test: an unselected stray or throwing package overlay of a project fails only what reads it" = {
        expr = {
          exported = builtins.attrNames exports.pkgOverlays;
          registered = fromProducer registered.pkgOverlays;
          projects = lib.filterAttrs (name: _: lib.hasPrefix "producer/" name) registered.pkgOverlayProjects;
          applied =
            let
              overlay = lib.composeManyExtensions (
                consumer.caisson-core.pkgOverlaysFor [ registered.pkgOverlays."producer/default" ]
              );
            in
            (lib.fix (final: overlay final { })).producerPackage;
          notes = reads registered.pkgOverlays."producer/notes";
          wip = reads registered.pkgOverlays."producer/wip";
        };
        expected = {
          exported = [
            "default"
            "notes"
            "wip"
          ];
          registered = [
            "producer/default"
            "producer/notes"
            "producer/wip"
          ];
          projects = {
            "producer/default" = "producer";
            "producer/notes" = "producer";
            "producer/wip" = "producer";
          };
          applied = "a package";
          notes = false;
          wip = false;
        };
      };
    };

  # The dependencies that a flake-parts configuration nested in a
  # top configuration adds to those of the top configuration. The `inputs` of the
  # nested flake have the dependencies of the top configuration and the added
  # dependencies. A name the top configuration pins keeps the dependency of
  # the top configuration. The manifest records the added dependencies with
  # their pin files relative to the root.
  nestedDependencies =
    let
      pin = dir: {
        system = "flake";
        files = {
          refs = "flake.nix";
          revisions = "flake.lock";
        };
        inherit dir;
        url = null;
        follows = null;
      };
      added = {
        extra = {
          outPath = "/extra";
          pin = pin "/src/eval-data-dirs/flake-pins/dev-dependencies";
        };
        nixpkgs-lib = {
          outPath = "/shadowed-nixpkgs-lib";
          pin = pin "/src/eval-data-dirs/flake-pins/dev-dependencies";
        };
      };
      dependenciesLib = caisson.mkLib {
        dependencies = mockDependencies;
        root.outPath = "/src";
        systems = [ "x86_64-linux" ];
      };
      topWith =
        child:
        dependenciesLib.caisson.flake-parts.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.flake-parts.checks = child lib;
            };
        };
      flake = topWith (
        lib:
        lib.caisson.flake-parts.mkConfiguration {
          dependencies = added;
          moduleImports = _lib: [ ];
          configModule =
            { inputs, ... }:
            {
              flake.seen = {
                extra = inputs.extra.outPath;
                nixpkgs-lib = inputs.nixpkgs-lib.outPath;
              };
            };
        }
      );
      child = flake.caisson.manifest.children.flake-parts.checks;
    in
    {
      "test: a nested flake-parts configuration sees the added dependencies beside those of the top configuration" =
        {
          expr = child.outputs.flake.seen;
          expected = {
            extra = "/extra";
            nixpkgs-lib = mockDependencies.nixpkgs-lib.outPath;
          };
        };

      # The modules of a flake-parts configuration get `inputs` with
      # `self` among them, and `self.inputs` holds the dependencies
      # without `self`, as the `self` of a flake does.
      "test: the self of a flake-parts configuration holds the dependencies without self as its inputs" =
        {
          expr =
            (topWith (
              lib:
              lib.caisson.flake-parts.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { self, inputs, ... }:
                  {
                    flake.inputNames = {
                      self = builtins.attrNames self.inputs;
                      modules = builtins.attrNames inputs;
                    };
                  };
              }
            )).caisson.manifest.children.flake-parts.checks.outputs.flake.inputNames;
          expected = {
            self = builtins.attrNames mockDependencies;
            modules = builtins.attrNames (mockDependencies // { self = null; });
          };
        };

      # The `self` of a flake-parts top configuration has the source-info
      # names of the `self` Nix gives the flake, for a clean git flake,
      # a dirty one, a path flake, and a github flake: the root's
      # `dirty` and its null fields are left out.
      "test: the self of a flake-parts top configuration has the source-info names Nix gives each kind of flake" =
        let
          given = {
            git = {
              outPath = "/src";
              lastModified = 1;
              lastModifiedDate = "19700101000001";
              narHash = "sha256-SRC";
              rev = "0000000000000000000000000000000000000abc";
              shortRev = "0000000";
              revCount = 3;
              submodules = false;
            };
            dirtyGit = {
              outPath = "/src";
              lastModified = 1;
              lastModifiedDate = "19700101000001";
              narHash = "sha256-SRC";
              dirtyRev = "0000000000000000000000000000000000000abc-dirty";
              dirtyShortRev = "0000000-dirty";
              submodules = false;
            };
            path = {
              outPath = "/src";
              lastModified = 1;
              lastModifiedDate = "19700101000001";
              narHash = "sha256-SRC";
            };
            github = {
              outPath = "/src";
              lastModified = 1;
              lastModifiedDate = "19700101000001";
              narHash = "sha256-SRC";
              rev = "0000000000000000000000000000000000000abc";
              shortRev = "0000000";
            };
          };
          namesOf =
            self:
            (caisson.mkLib {
              dependencies = mockDependencies;
              root = caisson.roots.flake { inherit self; } null;
              systems = [ "x86_64-linux" ];
            }).caisson.flake-parts.mkTopConfiguration
              {
                moduleImports = _lib: [ ];
                configModule =
                  { self, ... }:
                  {
                    flake.names = {
                      sourceInfo = builtins.attrNames self.sourceInfo;
                      self = builtins.filter (name: builtins.hasAttr name self.sourceInfo || name == "dirty") (
                        builtins.attrNames self
                      );
                    };
                  };
              };
        in
        {
          expr = builtins.mapAttrs (_: self: (namesOf self).names) given;
          expected = builtins.mapAttrs (_: self: {
            sourceInfo = builtins.attrNames self;
            self = builtins.attrNames self;
          }) given;
        };

      "test: an added dependency the top configuration already pins is recorded as shadowed" = {
        expr = {
          dependencies = builtins.attrNames child.dependencies;
          shadowed = builtins.attrNames child.shadowedDependencies;
          shadowedTree = child.shadowedDependencies.nixpkgs-lib.outPath;
          kept = child.dependencies.nixpkgs-lib.outPath;
        };
        expected = {
          dependencies = builtins.attrNames (mockDependencies // { extra = null; });
          shadowed = [ "nixpkgs-lib" ];
          shadowedTree = "/shadowed-nixpkgs-lib";
          kept = mockDependencies.nixpkgs-lib.outPath;
        };
      };

      "test: the manifest records the pin files of an added dependency relative to the root" = {
        expr = {
          added = child.dependencies.extra.pin;
          shadowed = child.shadowedDependencies.nixpkgs-lib.pin.files;
        };
        expected = {
          added = {
            system = "flake";
            files = {
              refs = "eval-data-dirs/flake-pins/dev-dependencies/flake.nix";
              revisions = "eval-data-dirs/flake-pins/dev-dependencies/flake.lock";
            };
            url = null;
            follows = null;
          };
          shadowed = {
            refs = "eval-data-dirs/flake-pins/dev-dependencies/flake.nix";
            revisions = "eval-data-dirs/flake-pins/dev-dependencies/flake.lock";
          };
        };
      };

      # A root fetched from a working tree, as `roots.git` returns it:
      # its out path is the copy, and its `path` the directory of the
      # working tree that holds the pin directory.
      "test: the manifest records the pin files of an added dependency in the working tree of the root relative to the root" =
        {
          expr =
            let
              workingTreeLib = caisson.mkLib {
                dependencies = mockDependencies;
                root = caisson.roots.mkRoot { outPath = "/fetched"; } /src;
                systems = [ "x86_64-linux" ];
              };
              top = workingTreeLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.flake-parts.checks = lib.caisson.flake-parts.mkConfiguration {
                      dependencies = added;
                      moduleImports = _lib: [ ];
                    };
                  };
              };
            in
            top.caisson.manifest.children.flake-parts.checks.dependencies.extra.pin;
          expected = {
            system = "flake";
            files = {
              refs = "eval-data-dirs/flake-pins/dev-dependencies/flake.nix";
              revisions = "eval-data-dirs/flake-pins/dev-dependencies/flake.lock";
            };
            url = null;
            follows = null;
          };
        };

      # An added dependency without a `pin` has no pin system to move
      # it and carries no updater, as mkLib records a dependency of the
      # top configuration without a `pin`.
      "test: an added dependency moves natively by default, as a dependency of the top configuration that upgrades does not name" =
        {
          expr =
            let
              withHandWired = topWith (
                lib:
                lib.caisson.flake-parts.mkConfiguration {
                  dependencies = added // {
                    handWired.outPath = "/hand-wired";
                  };
                  moduleImports = _lib: [ ];
                }
              );
            in
            {
              added = child.dependencies.extra.upgrade;
              shadowed = child.shadowedDependencies.nixpkgs-lib.upgrade;
              top = child.dependencies.nixpkgs-lib.upgrade;
              addedWithoutPin = withHandWired.caisson.manifest.children.flake-parts.checks.dependencies.handWired;
            };
          expected =
            let
              native = {
                updater = "native";
                args = { };
                position = null;
              };
            in
            {
              added = native;
              shadowed = native;
              top = native;
              addedWithoutPin.outPath = "/hand-wired";
            };
        };

      "test: a configuration declared inside the nested configuration sees the added dependencies" = {
        expr =
          let
            nested = topWith (
              lib:
              lib.caisson.flake-parts.mkConfiguration {
                dependencies = added;
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.flake-parts.inner = lib.caisson.flake-parts.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule =
                        { inputs, ... }:
                        {
                          flake.seen = inputs.extra.outPath;
                        };
                    };
                  };
              }
            );
          in
          nested.caisson.manifest.children.flake-parts.checks.children.flake-parts.inner.outputs.flake.seen;
        expected = "/extra";
      };

      "test: reading the exports of the top configuration reads no dependency of a configuration its selector passes up to nothing" =
        {
          expr =
            let
              top = dependenciesLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.flake-parts.checks = lib.caisson.flake-parts.mkConfiguration {
                      dependencies = throw "the dependencies of the checks configuration were read";
                      moduleImports = _lib: [ ];
                    };
                    caisson.exported.flake-parts = _: { };
                  };
              };
              exports = top.caisson.manifest.outputs.exports;
            in
            {
              exports = builtins.attrNames exports.libOverlays ++ builtins.attrNames exports.modules;
              configurations = exports.configurations;
              lib = top.lib.caisson-core.evalManifest._type;
              # The `checks` output reads the configuration, so it reads
              # the dependencies, which throw.
              checks = (builtins.tryEval (builtins.attrNames top.checks.x86_64-linux)).success;
            };
          expected = {
            # The lib overlays the test library registers.
            exports = [
              "flake-parts"
              "structural"
            ];
            configurations = [ ];
            lib = "caisson-manifest";
            checks = false;
          };
        };

      "test: a configuration passed up whose imports read an added dependency evaluates when the root of the top configuration is read from its outputs" =
        {
          expr =
            let
              # The root a flake's `self` gives: reading its out path
              # forces the outputs of the top configuration, which publish
              # the configuration passed up.
              selfLib = caisson.mkLib {
                dependencies = mockDependencies;
                root.outPath = builtins.seq top "/src";
                systems = [ "x86_64-linux" ];
              };
              top = selfLib.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _modules: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.flake-parts.checks = lib.caisson.flake-parts.mkConfiguration {
                      dependencies = added // {
                        extra = added.extra // {
                          flakeModule = {
                            flake.seen = "imported";
                          };
                        };
                      };
                      moduleImports = _modules: [ ];
                      configModule =
                        { inputs, ... }:
                        {
                          imports = [ inputs.extra.flakeModule ];
                        };
                    };
                  };
              };
              child = top.caisson.manifest.children.flake-parts.checks;
            in
            {
              seen = child.outputs.flake.seen;
              files = child.dependencies.extra.pin.files;
            };
          expected = {
            seen = "imported";
            files = {
              refs = "eval-data-dirs/flake-pins/dev-dependencies/flake.nix";
              revisions = "eval-data-dirs/flake-pins/dev-dependencies/flake.lock";
            };
          };
        };

      "test: dependencies given to the top configuration are refused" = {
        expr =
          builtins.attrNames
            (dependenciesLib.caisson.flake-parts.mkTopConfiguration {
              dependencies = added;
              moduleImports = _lib: [ ];
            }).caisson.manifest.dependencies;
        expectedError = {
          type = "ThrownError";
          msg = "is given `dependencies`\\. A configuration is given\\s+`dependencies` when it is nested in another configuration";
        };
      };

      # `dependencies = null` is the default, and the top configuration takes
      # it as it takes no `dependencies`.
      "test: a flake-parts top configuration given dependencies = null evaluates as without it" = {
        expr =
          let
            pinCount =
              args:
              builtins.length (
                builtins.attrNames
                  (dependenciesLib.caisson.flake-parts.mkTopConfiguration (
                    {
                      moduleImports = _lib: [ ];
                    }
                    // args
                  )).caisson.manifest.dependencies
              );
          in
          pinCount { dependencies = null; } == pinCount { };
        expected = true;
      };

      # A top configuration from `mkModuleConfiguration` given
      # `dependencies = null`, its default, evaluates as one given no
      # `dependencies`.
      "test: mkModuleConfiguration as the top configuration given dependencies = null evaluates as without it" =
        {
          expr =
            let
              pinNames =
                args:
                builtins.attrNames
                  (dependenciesLib.caisson-core.finalizeTop (
                    dependenciesLib.caisson.integrations.mkModuleConfiguration (
                      {
                        type = "probe";
                        evaluate = _: { value = { }; };
                      }
                      // args
                    )
                  )).dependencies;
            in
            pinNames { dependencies = null; } == pinNames { };
          expected = true;
        };

      # A nested configuration given `dependencies = null` adds no
      # dependencies, so its manifest records no `shadowedDependencies`.
      "test: mkModuleConfiguration nested with dependencies = null records no shadowedDependencies" = {
        expr =
          (dependenciesLib.caisson-core.finalizeTop (
            dependenciesLib.caisson.structural.mkConfiguration {
              moduleImports = _lib: [ ];
              configModule = {
                caisson.children.structural.inner = dependenciesLib.caisson.integrations.mkModuleConfiguration {
                  type = "structural";
                  evaluate = _: { value = { }; };
                  dependencies = null;
                };
              };
            }
          )).children.structural.inner
            ? shadowedDependencies;
        expected = false;
      };
    };

  # The home-manager integration as a library integration: `lib.hm` is
  # an entry of the integration, composed over the library the
  # composition builds, and a home-manager evaluation runs on that
  # library. The ecosystem source is a stand-in source tree with the
  # files the integration reads, `modules/lib` (the function composed
  # as the `hm` entry) and `modules/modules.nix` (the module list),
  # each with the signature of the file it stands in for.
  homeManagerLib =
    let
      hmStub = ./home-manager-stub;
      # The same stub at a second path, the store copy of the parent
      # flake: a source tree equal in content to the declared source
      # tree at a different path, so a configuration can name another
      # home-manager and nothing but the refusal stands in its way.
      hmStubCopy = inputs.parent.outPath + "/tests/unit/home-manager-stub";
      # A home-manager configuration takes its system and its package
      # set from the composition: one system, and a stand-in set named
      # `default`.
      homeManagerComposition = {
        systems = [ "x86_64-linux" ];
        pkgSets = stubPkgSets { default = { }; };
      };
      mkCompositionWith =
        declaration: extraOverlays:
        caisson.mkLib (
          homeManagerComposition
          // {
            dependencies = mockDependencies // {
              inherit hmStub hmStubCopy;
            };
            libOverlays =
              _lib:
              {
                home-manager = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/home-manager");
                # The marker this composition adds and nothing else
                # does: reading it inside the evaluation shows which
                # library got there.
                marker = mkLibOverlay (
                  { ... }:
                  {
                    overlay = _final: _prev: {
                      caissonMarker = "from-the-composition";
                    };
                  }
                );
              }
              // extraOverlays;
          }
          // declaration
        );
      mkComposition = mkCompositionWith {
        defaultEcosystemSrc = dependencies: { home-manager = dependencies.hmStub; };
      };
      myLib = mkComposition { };
      # A composition that declares no home-manager: no
      # `defaultEcosystemSrc.home-manager`, and no input of that name.
      # The home-manager source comes from the `ecosystemSrc` of each
      # configuration.
      undeclaredLib = mkCompositionWith { } { };
      # A nixpkgs maintainer list for a composition to merge into. The
      # nixpkgs.lib mirror these tests compose on has none, so a
      # composition that reads the merged name supplies a list: the
      # home-manager entry imports it, which puts it in `prev` where
      # the merge reads it.
      nixpkgsMaintainers = {
        key = "a-nixpkgs-maintainer-list";
        overlay = _final: _prev: {
          maintainers.a-nixpkgs-maintainer = { };
        };
      };
      mkMaintainersComposition =
        declaration:
        caisson.mkLib (
          homeManagerComposition
          // {
            dependencies = mockDependencies // {
              inherit hmStub;
            };
            libOverlays = _lib: {
              home-manager = {
                imports = [
                  nixpkgsMaintainers
                  (mkLibOverlay (inputs.parent.outPath + "/lib-overlays/home-manager"))
                ];
                overlay = _final: _prev: { };
              };
            };
          }
          // declaration
        );
      # A configuration module that records what the library the
      # module system handed it contains.
      probeModule =
        { lib, ... }:
        {
          seenLib = {
            # An attribute this composition contributed and nixpkgs
            # does not have: present only if the library the modules
            # run on is the composed library.
            marker = lib.caissonMarker or null;
            # The name home-manager's modules read.
            hm = lib.hm.reachesLib or null;
            # A function of `hm` calling back through `lib.hm`: the
            # self-reference resolves through the composed fixpoint.
            viaFixpoint = (lib.hm.dag.entryAnywhere "x").viaFixpoint or null;
            # The home-manager maintainers under the name they are
            # read by. The merged `lib.maintainers` forces nixpkgs'
            # list, which lives beside the `lib` directory and so is
            # absent from the nixpkgs.lib mirror these tests compose
            # on; the home-manager half is read through `hm`.
            maintainer = lib.hm.maintainers ? home-manager-stub-maintainer;
            # A nixpkgs function, so the composed library is still
            # nixpkgs' library and not a bare `hm`.
            nixpkgs = lib.isFunction lib.id;
          };
        };
      # A composition for home-manager configurations in a flake: the
      # systems given, the package configs `default` and `other`, whose
      # set for a system says which it is, NixOS configurations over
      # the stand-in nixpkgs source tree, and a home-manager
      # configuration registered under the name `alice`.
      flakeLibWith =
        systems:
        caisson.mkLib {
          dependencies = mockDependencies // {
            nixosStub = ./nixos-stub;
            inherit hmStub;
          };
          name = "home-manager-configurations";
          defaultEcosystemSrc = dependencies: {
            nixpkgs = dependencies.nixosStub;
            nixos = dependencies.nixosStub;
            home-manager = dependencies.hmStub;
          };
          inherit systems;
          pkgSets =
            _lib:
            lib.genAttrs
              [
                "default"
                "other"
              ]
              (
                config:
                { name, parent }:
                {
                  _type = "caisson-manifest";
                  type = "nixpkgs";
                  inherit name parent;
                  children.nixpkgs = lib.genAttrs systems (system: {
                    _type = "caisson-manifest";
                    type = "nixpkgs";
                    name = system;
                    value.marker = "${config} for ${system}";
                  });
                }
              );
          libOverlays = _lib: {
            home-manager = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/home-manager");
            nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
          };
          # caisson's `default` NixOS module, which a flake that takes
          # caisson as a project has in its registry. A NixOS
          # configuration imports it unless the NixOS configuration
          # passes `moduleImports`.
          modules = _lib: {
            nixos = {
              inherit (lib.caisson.modules.nixos) default;
            };
          };
          # A package overlay of the flake itself, which adds nothing.
          # A configuration exports the package overlays its library
          # registers, so every configuration built on this library
          # has one to export.
          pkgOverlays = _lib: {
            tools.overlay = _final: _prev: { };
          };
          configs = callbackLib: {
            home-manager.alice = callbackLib.caisson.home-manager.mkModule (
              { ... }:
              { ... }:
              {
                seenLib.registered = true;
              }
            );
          };
        };
      # A flake with a home-manager configuration alone and a NixOS
      # configuration `laptop` on the set `other` with two home-manager
      # configurations, the second naming another user and selecting
      # `default`. `serving` adds a NixOS configuration `server` that
      # holds a configuration for another system.
      homeManagerConfiguration =
        lib: args: lib.caisson.home-manager.mkConfiguration ({ check = false; } // args);
      # The module of a NixOS configuration that declares the
      # home-manager configuration `alice`.
      laptopWithAlice =
        { lib, ... }:
        {
          users.users.alice.home = "/home/alice";
          caisson.children.home-manager.alice = homeManagerConfiguration lib { };
        };
      flakeWith =
        { serving }:
        { lib, ... }:
        {
          caisson.children.home-manager.alice = homeManagerConfiguration lib { };
          caisson.children.nixos = {
            laptop = lib.caisson.nixos.mkConfiguration {
              defaultPkgs = pkgSets: pkgSets.other;
              configModule =
                { lib, ... }:
                {
                  caisson.children.home-manager.alice = homeManagerConfiguration lib { };
                  caisson.children.home-manager.dana = homeManagerConfiguration lib {
                    defaultPkgs = pkgSets: pkgSets.default;
                    configModule = {
                      home.username = "someone-else";
                    };
                  };
                };
            };
          }
          // lib.optionalAttrs serving {
            server = lib.caisson.nixos.mkConfiguration {
              configModule =
                { lib, ... }:
                {
                  caisson.forChildren.systems = [ "aarch64-linux" ];
                  caisson.children.nixos.image = lib.caisson.nixos.mkConfiguration {
                    configModule = { };
                  };
                };
            };
          };
        };
      # A home-manager configuration finalized as a top configuration, read as the
      # home-manager CLI reads it: the evaluated home-manager
      # configuration.
      configuration = myLib.caisson.home-manager.mkTopConfiguration {
        configModule = probeModule;
        check = false;
      };
      # The same for a configuration an entry point with no
      # `mkTopConfiguration` returned.
      topOf =
        composition: declared:
        composition.caisson.integrations.topValue (composition.caisson-core.finalizeTop declared);
    in
    {
      # The proof that the composed library is passed to the modules:
      # while the configuration is evaluated, a module sees the
      # composition's marker and `lib.hm` on the same library. Composing `hm` with
      # `lib.extend` inside the evaluator cannot produce this: nixpkgs'
      # `lib/default.nix` builds its fixpoint with a bootstrap
      # `makeExtensible` that keeps no `__unfix__`, so `extend`
      # re-derives nixpkgs' fixpoint and `marker` comes back null while
      # `hm` is set.
      "test: the modules see the composition and lib.hm on one library" = {
        expr = configuration.config.seenLib;
        expected = {
          marker = "from-the-composition";
          hm = "from-the-composition";
          viaFixpoint = "from-the-composition";
          maintainer = true;
          nixpkgs = true;
        };
      };

      # An error of the module system about a definition in the inline
      # module of a home-manager configuration names that module as the
      # inline module of the configuration, with its path.
      "test: an undeclared option in the inline module of a home-manager configuration names the module" =
        let
          top = flakeLibWith [ "x86_64-linux" ];
          declared = top.caisson.structural.mkConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
                  configModule = {
                    home.packagez = [ ];
                  };
                };
              };
          };
          alice =
            (top.caisson-core.finalizeTop declared).children.system.x86_64-linux.children.home-manager.alice;
        in
        {
          expr = builtins.seq alice.value.config true;
          expectedError = {
            type = "ThrownError";
            msg = "The option `home\\.packagez' does not exist\\.(.|\n)*In `the inline module of the home-manager configuration `alice`, at children\\.system\\.x86_64-linux\\.children\\.home-manager\\.alice'";
          };
        };

      # `hm` is an entry of the composed library, so it is there
      # before any evaluation and every reader of the library sees it.
      "test: lib.hm is an attribute of the composed library" = {
        expr = myLib.hm.reachesLib;
        expected = "from-the-composition";
      };

      # The entry merges the home-manager maintainers into the
      # nixpkgs maintainer list, the name the `meta.maintainers` type
      # check of nixpkgs reads.
      "test: lib.maintainers holds both lists" = {
        expr =
          builtins.attrNames
            (mkMaintainersComposition {
              defaultEcosystemSrc = dependencies: { home-manager = dependencies.hmStub; };
            }).maintainers;
        expected = [
          "a-nixpkgs-maintainer"
          "home-manager-stub-maintainer"
        ];
      };

      # With no home-manager declared there are no maintainers to
      # merge, and the list is what the composition had.
      "test: a composition declaring no home-manager leaves lib.maintainers as it found it" = {
        expr = builtins.attrNames (mkMaintainersComposition { }).maintainers;
        expected = [ "a-nixpkgs-maintainer" ];
      };

      # The library a configuration that names its home-manager runs on
      # merges the maintainers of the home-manager source it names, the
      # way the entry does for a declared source.
      "test: a configuration naming its home-manager merges its maintainers" = {
        expr =
          ((mkMaintainersComposition { }).caisson.home-manager.mkTopConfiguration {
            ecosystemSrc = dependencies: dependencies.hmStub;
            configModule =
              { lib, ... }:
              {
                seenLib.maintainers = builtins.attrNames lib.maintainers;
              };
            check = false;
          }).config.seenLib.maintainers;
        expected = [
          "a-nixpkgs-maintainer"
          "home-manager-stub-maintainer"
        ];
      };

      # `lib.hm` of a composition that declares no home-manager is a
      # read of nothing, and says so.
      "test: lib.hm of a composition declaring no home-manager names the declaration" = {
        expr = builtins.deepSeq undeclaredLib.hm true;
        expectedError = {
          type = "ThrownError";
          msg = "[^.]caisson\\.home-manager: `lib\\.hm` is forced, and this composition declares no[[:space:]]+home-manager\\. Return a `home-manager` from the `defaultEcosystemSrc` function of the mkLib[[:space:]]+call";
        };
      };

    }
    # Each NixOS module of caisson that imports a module of an ecosystem
    # refuses a library with no source for it, and says to return the
    # source from the `defaultEcosystemSrc` function, the form mkLib
    # takes.
    // builtins.listToAttrs (
      builtins.map
        (
          { module, key }:
          {
            name = "test: the NixOS module ${module} with no ${key} source says to return it from defaultEcosystemSrc";
            value = {
              expr =
                builtins.deepSeq
                  ((builtins.import (inputs.parent.outPath + "/modules/nixos/${module}") { }) {
                    lib = undeclaredLib;
                    config = { };
                    options = { };
                  }).imports
                  true;
              expectedError = {
                type = "ThrownError";
                msg = "Return a `${key}` from the `defaultEcosystemSrc` function of the[[:space:]]+mkLib[[:space:]]+call, or pin a source named `${key}`";
              };
            };
          }
        )
        [
          {
            module = "colmena-deployment";
            key = "colmena";
          }
          {
            module = "disko";
            key = "disko";
          }
          {
            module = "microvm-host";
            key = "microvm";
          }
          {
            module = "nixops4-apply";
            key = "nixops4-nixos";
          }
        ]
    )
    // {

      # An entry is replaceable by key. The integration's entry is
      # keyed `home-manager`, so a same-key entry takes its place.
      "test: the hm entry is replaceable by its key" = {
        expr =
          (mkComposition {
            home-manager = {
              key = "home-manager";
              overlay = _final: _prev: {
                hm = {
                  reachesLib = "from-a-replacement-entry";
                };
              };
            };
          }).hm.reachesLib;
        expected = "from-a-replacement-entry";
      };

      # The home-manager integration composes home-manager's module
      # list from the declared source and hands it `modulesPath`, the
      # special argument home-manager's news entries interpolate. It
      # asks for the list without home-manager's nixpkgs module, so the
      # home-manager configuration runs on the package set it is given.
      "test: the integration reads the module list of the declared source" = {
        expr = {
          inherit (configuration.config.stub) minimal useNixpkgsModule;
          # The tail of the path, the head being the store copy of the
          # source tree the test flake declared.
          modulesPath = lib.hasSuffix "/home-manager-stub/modules" configuration.config.stub.modulesPath;
        };
        expected = {
          modulesPath = true;
          minimal = false;
          useNixpkgsModule = false;
        };
      };

      # What the evaluation result holds beside the configuration: the
      # names `modules/default.nix` of the home-manager source adds.
      "test: the evaluation result holds the activation package and the news" = {
        expr = {
          inherit (configuration)
            activationPackage
            activation-script
            newsDisplay
            newsEntries
            ;
          extendModules = builtins.isFunction configuration.extendModules;
        };
        expected = {
          activationPackage = "activation-package";
          activation-script = "activation-package";
          newsDisplay = "silent";
          newsEntries = [ ];
          extendModules = true;
        };
      };

      # Evaluating the configuration collects its failed assertions
      # and throws with their messages.
      "test: a failed assertion stops the evaluation" = {
        expr =
          (builtins.tryEval
            (myLib.caisson.home-manager.mkTopConfiguration {
              configModule = {
                assertions = [
                  {
                    assertion = false;
                    message = "the stub assertion";
                  }
                ];
              };
              check = false;
            }).activationPackage
          ).success;
        expected = false;
      };

      "test: the WithEcosystemArgs variant replaces the library like any evaluator argument" = {
        expr =
          (topOf myLib (
            myLib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
              configModule = probeModule;
              check = false;
              ecosystemArgs.lib = myLib // {
                caissonMarker = "from-ecosystemArgs";
              };
            }
          )).config.seenLib.marker;
        expected = "from-ecosystemArgs";
      };

      # caisson supplies the special argument `osConfig`, so an
      # `osConfig` in `ecosystemArgs.extraSpecialArgs` is refused, and
      # the refusal names the home-manager integration.
      "test: the caller's extraSpecialArgs may not name osConfig" = {
        expr =
          (topOf myLib (
            myLib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
              configModule = probeModule;
              check = false;
              ecosystemArgs.extraSpecialArgs.osConfig = { };
            }
          )).config.seenLib.marker;
        expectedError = {
          type = "ThrownError";
          msg = "[^.]caisson\\.home-manager: `ecosystemArgs\\.extraSpecialArgs` names `osConfig`, which caisson supplies";
        };
      };

      # caisson supplies `lib` and `modulesPath`, so either one in
      # `ecosystemArgs.extraSpecialArgs` is refused. `ecosystemArgs.lib`
      # and `ecosystemArgs.modulesPath` replace them.
      "test: the caller's extraSpecialArgs may not name lib" = {
        expr =
          (topOf myLib (
            myLib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
              configModule = probeModule;
              check = false;
              ecosystemArgs.extraSpecialArgs.lib = myLib // {
                caissonMarker = "from-extraSpecialArgs";
              };
            }
          )).config.seenLib.marker;
        expectedError = {
          type = "ThrownError";
          msg = "[^.]caisson\\.home-manager: `ecosystemArgs\\.extraSpecialArgs` names `lib`";
        };
      };
      "test: the caller's extraSpecialArgs may not name modulesPath" = {
        expr =
          (topOf myLib (
            myLib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
              configModule = probeModule;
              check = false;
              ecosystemArgs.extraSpecialArgs.modulesPath = "/elsewhere";
            }
          )).config.seenLib.marker;
        expectedError = {
          type = "ThrownError";
          msg = "[^.]caisson\\.home-manager: `ecosystemArgs\\.extraSpecialArgs` names `modulesPath`";
        };
      };

      # The `modulesPath` the modules receive is the one the evaluator
      # call is given, here a copy of the stub's modules directory.
      "test: the modules receive ecosystemArgs.modulesPath" =
        let
          given = toString (
            builtins.path {
              path = hmStub + "/modules";
              name = "modules-copy";
            }
          );
        in
        {
          expr =
            (topOf myLib (
              myLib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
                configModule =
                  { lib, modulesPath, ... }:
                  {
                    options.seenModulesPath = lib.mkOption {
                      type = lib.types.str;
                      default = modulesPath;
                    };
                  };
                check = false;
                ecosystemArgs.modulesPath = given;
              }
            )).config.seenModulesPath;
          expected = given;
        };

      # An `ecosystemSrc` naming the declared source names the source
      # the entry composed `hm` from, and the configuration runs on the
      # composed library.
      "test: a configuration naming the declared source runs on the composed library" = {
        expr =
          (myLib.caisson.home-manager.mkTopConfiguration {
            ecosystemSrc = dependencies: dependencies.hmStub;
            configModule = probeModule;
            check = false;
          }).config.seenLib;
        expected = {
          marker = "from-the-composition";
          hm = "from-the-composition";
          viaFixpoint = "from-the-composition";
          maintainer = true;
          nixpkgs = true;
        };
      };

      # A home-manager configuration is evaluated on a single library,
      # so its modules and its `lib.hm` come from the same source. The
      # declared source composed `hm`, and a configuration naming
      # another source is refused, with the declaration that would
      # compose an `hm` for it.
      "test: a configuration naming a second source beside the declared source is refused" = {
        expr =
          builtins.deepSeq
            (myLib.caisson.home-manager.mkTopConfiguration {
              ecosystemSrc = dependencies: dependencies.hmStubCopy;
              configModule = probeModule;
              check = false;
            }).config.seenLib
            true;
        expectedError = {
          type = "ThrownError";
          msg = "as its home-manager, and the composed library holds `lib\\.hm`";
        };
      };

      # With no home-manager declared, the source a configuration names
      # supplies its modules and its `lib.hm`: the modules see the
      # composition's marker and `lib.hm`, `hm` calls back through
      # `lib.hm` on the library the configuration runs on, and the
      # home-manager maintainers are there under `hm`.
      "test: a configuration names its home-manager when the composition declares none" = {
        expr =
          (undeclaredLib.caisson.home-manager.mkTopConfiguration {
            ecosystemSrc = dependencies: dependencies.hmStub;
            configModule = probeModule;
            check = false;
          }).config.seenLib;
        expected = {
          marker = "from-the-composition";
          hm = "from-the-composition";
          viaFixpoint = "from-the-composition";
          maintainer = true;
          nixpkgs = true;
        };
      };

      # The modules of such a configuration read `lib.hm.dag` the way
      # the modules of home-manager do, and the `lib` option the module
      # list sets to `lib.hm` is that same library.
      "test: the modules of a configuration naming its home-manager read lib.hm" = {
        expr =
          let
            evaluated = undeclaredLib.caisson.home-manager.mkTopConfiguration {
              ecosystemSrc = dependencies: dependencies.hmStub;
              configModule =
                { config, lib, ... }:
                {
                  seenLib = {
                    dag = (lib.hm.dag.entryAnywhere "x").data;
                    libOption = config.lib.reachesLib;
                  };
                };
              check = false;
            };
          in
          evaluated.config.seenLib;
        expected = {
          dag = "x";
          libOption = "from-the-composition";
        };
      };

      # The module system hands out the library the configuration runs
      # on wherever it creates a module: a submodule and an
      # `evalModules` call inside a module both see the composition and
      # `lib.hm`, under a declared home-manager and under a
      # home-manager the configuration names.
      "test: submodules and nested evaluations run on the same library" = {
        expr =
          let
            innerModule =
              { lib, ... }:
              {
                options.seen = lib.mkOption {
                  type = lib.types.attrs;
                  default = {
                    marker = lib.caissonMarker or null;
                    hm = lib.hm.reachesLib or null;
                  };
                };
              };
            probe =
              { config, lib, ... }:
              {
                options.sub = lib.mkOption {
                  type = lib.types.submodule innerModule;
                  default = { };
                };
                config.seenLib = {
                  submodule = config.sub.seen;
                  nested = (lib.evalModules { modules = [ innerModule ]; }).config.seen;
                };
              };
            seenUnder =
              composition: args:
              (composition.caisson.home-manager.mkTopConfiguration (
                {
                  configModule = probe;
                  check = false;
                }
                // args
              )).config.seenLib;
          in
          {
            declared = seenUnder myLib { };
            named = seenUnder undeclaredLib { ecosystemSrc = dependencies: dependencies.hmStub; };
          };
        expected = {
          declared = {
            submodule = {
              marker = "from-the-composition";
              hm = "from-the-composition";
            };
            nested = {
              marker = "from-the-composition";
              hm = "from-the-composition";
            };
          };
          named = {
            submodule = {
              marker = "from-the-composition";
              hm = "from-the-composition";
            };
            nested = {
              marker = "from-the-composition";
              hm = "from-the-composition";
            };
          };
        };
      };

      # With no home-manager declared and none named, there is no
      # home-manager source to evaluate: the miss is reported with the
      # places a source comes from.
      "test: a configuration naming no home-manager under no declaration is refused" = {
        expr =
          builtins.deepSeq
            (undeclaredLib.caisson.home-manager.mkTopConfiguration {
              configModule = probeModule;
              check = false;
            }).config.seenLib
            true;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.home-manager: the home-manager top configuration .* has no `home-manager` ecosystem source\\.";
        };
      };

      # The top configuration of a mkLib call with a `name` is named as
      # a top configuration, by that name.
      "test: a named home-manager top configuration with no source is refused as the top configuration" =
        {
          expr =
            builtins.deepSeq
              ((mkCompositionWith { name = "probe"; } { }).caisson.home-manager.mkTopConfiguration {
                configModule = probeModule;
                check = false;
              }).config.seenLib
              true;
          expectedError = {
            type = "ThrownError";
            msg = "caisson\\.home-manager: the home-manager top configuration `probe` for x86_64-linux has no `home-manager` ecosystem source\\.";
          };
        };

      # A flake-parts configuration declared with `dependencies` adds
      # them for the configurations nested in it, and a home-manager
      # configuration nested there resolves home-manager from
      # them, by name or through `ecosystemSrc`, though the
      # composition declares none.
      "test: a home-manager configuration resolves home-manager from the dependencies a configuration above it adds" =
        {
          expr =
            let
              composition = mkCompositionWith { } {
                flake-parts = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/flake-parts");
              };
              top = composition.caisson.flake-parts.mkTopConfiguration {
                moduleImports = _modules: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.flake-parts.checks = lib.caisson.flake-parts.mkConfiguration {
                      dependencies = {
                        home-manager = hmStub;
                        # A tree as a pin reader hands it over, so the
                        # record names the selected dependency.
                        selected.outPath = hmStub;
                      };
                      moduleImports = _modules: [ ];
                      configModule =
                        { lib, ... }:
                        {
                          caisson.children.home-manager = {
                            byName = lib.caisson.home-manager.mkConfiguration {
                              configModule = probeModule;
                              check = false;
                            };
                            selecting = lib.caisson.home-manager.mkConfiguration {
                              ecosystemSrc = dependencies: dependencies.selected;
                              configModule = probeModule;
                              check = false;
                            };
                          };
                        };
                    };
                  };
              };
              declared =
                top.caisson.manifest.children.flake-parts.checks.children.system.x86_64-linux.children.home-manager;
              seen = configuration: {
                inherit (configuration.value.config.seenLib) hm;
                ecosystem = configuration.ecosystems.home-manager;
              };
            in
            builtins.mapAttrs (_: seen) declared;
          expected = {
            byName = {
              hm = "from-the-composition";
              ecosystem = {
                from = "dependencies";
                source = "home-manager";
              };
            };
            selecting = {
              hm = "from-the-composition";
              ecosystem = {
                from = "ecosystemSrc";
                source = "selected";
              };
            };
          };
        };

      # A home-manager configuration is a configuration. A home-manager
      # configuration nested in another configuration takes the module
      # registered under its attribute name, such as `alice` for
      # `caisson.children.home-manager.alice`. Its user is that
      # attribute name unless a module of the home-manager configuration
      # names another. It runs on the package set selected by its parent.
      # Nested in a NixOS configuration, it runs on the set of that NixOS
      # configuration, unless the home-manager configuration selects.
      # A top configuration publishes it under `homeConfigurations`. Nested in a
      # NixOS configuration, its name is `<user>@<name>`, where `<name>`
      # is the name of the NixOS configuration. Elsewhere its name is its
      # attribute name.
      "test: a home-manager configuration declared inside a configuration is named, published and given its package set" =
        {
          expr =
            let
              lib = flakeLibWith [ "x86_64-linux" ];
              top = lib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule = flakeWith { serving = false; };
              };
              homeManagerConfigurations = top.homeConfigurations;
              seen = homeManagerConfiguration: {
                user = homeManagerConfiguration.config.home.username;
                set = homeManagerConfiguration.pkgs.marker;
              };
            in
            {
              names = builtins.attrNames homeManagerConfigurations;
              alone = seen homeManagerConfigurations.alice // {
                registered = homeManagerConfigurations.alice.config.seenLib.registered;
              };
              insideANixosConfiguration = seen homeManagerConfigurations."alice@laptop";
              selecting = seen homeManagerConfigurations."dana@laptop";
              aTopHasNoDeclaredName =
                (lib.caisson.home-manager.mkTopConfiguration {
                  configModule = { };
                  check = false;
                }).config.home.username;
            };
          expected = {
            names = [
              "alice"
              "alice@laptop"
              "dana@laptop"
            ];
            alone = {
              user = "alice";
              set = "default for x86_64-linux";
              registered = true;
            };
            insideANixosConfiguration = {
              user = "alice";
              set = "other for x86_64-linux";
            };
            selecting = {
              user = "someone-else";
              set = "default for x86_64-linux";
            };
            aTopHasNoDeclaredName = "";
          };
        };

      # A home-manager configuration nested in a NixOS
      # configuration is given the evaluation result of that NixOS
      # configuration. The home-manager integration hands it the
      # `config` of the NixOS configuration as `osConfig`. The `default`
      # NixOS module of caisson adds the module `nixos-parent` to the
      # modules the home-manager configuration imports by default, and
      # that module sets the home directory and the user ID from the
      # account the NixOS configuration declares, the Nix of the NixOS
      # configuration, and the option home-manager reads to tell that a
      # NixOS configuration activates the home-manager configuration.
      #
      # The five home-manager configurations below are these. A
      # home-manager configuration whose account the NixOS configuration
      # declares. A home-manager configuration whose account the NixOS
      # configuration does not declare, as with an account that
      # systemd-homed manages. A home-manager configuration that passes
      # `moduleImports` and so selects its modules itself. A
      # home-manager configuration nested in a NixOS configuration that
      # passes `moduleImports`, and so does not import the `default`
      # NixOS module. A home-manager configuration declared outside any
      # NixOS configuration.
      "test: a home-manager configuration declared inside a NixOS configuration is given its evaluation result" =
        {
          expr =
            let
              lib = flakeLibWith [ "x86_64-linux" ];
              # What a home-manager configuration sees of its NixOS
              # configuration through `osConfig`.
              probe =
                { osConfig, ... }:
                {
                  seenLib.parentNix = if osConfig == null then null else osConfig.nix.package;
                  programs.home-manager.enable = true;
                };
              # The class of the NixOS configuration, which only a
              # home-manager configuration nested in a NixOS configuration is
              # handed.
              classProbe =
                { osClass, ... }:
                {
                  seenLib.parentClass = osClass;
                };
              top = lib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.home-manager.alone = homeManagerConfiguration lib { configModule = probe; };
                    caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          users.users.declared = {
                            home = "/home/declared";
                            uid = 1001;
                          };
                          caisson.children.home-manager = {
                            declared = homeManagerConfiguration lib {
                              configModule.imports = [
                                probe
                                classProbe
                              ];
                            };
                            undeclared = homeManagerConfiguration lib { configModule = probe; };
                            selecting = homeManagerConfiguration lib {
                              configModule = probe;
                              moduleImports = _lib: [ ];
                            };
                          };
                        };
                    };
                    # A NixOS configuration that selects its modules
                    # itself. It does not import caisson's `default`
                    # NixOS module, so it adds nothing to the default
                    # modules of the home-manager configuration that
                    # `bare` declares.
                    caisson.children.nixos.bare = lib.caisson.nixos.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule =
                        { lib, ... }:
                        {
                          users.users.declared = {
                            home = "/home/declared";
                            uid = 1001;
                          };
                          caisson.children.home-manager.declared = homeManagerConfiguration lib {
                            configModule = probe;
                          };
                        };
                    };
                  };
              };
              seen =
                homeManagerConfiguration:
                let
                  inherit (homeManagerConfiguration) config;
                in
                {
                  inherit (config.seenLib) parentNix;
                  inherit (config.home) homeDirectory uid packages;
                  nix = config.nix.package;
                  activatedByTheParent = config.submoduleSupport.enable;
                };
              homeManagerConfigurations = top.homeConfigurations;
            in
            {
              declared = seen homeManagerConfigurations."declared@laptop" // {
                inherit (homeManagerConfigurations."declared@laptop".config.seenLib) parentClass;
              };
              undeclared = seen homeManagerConfigurations."undeclared@laptop";
              selecting = seen homeManagerConfigurations."selecting@laptop";
              insideANixosConfigurationThatSelects = seen homeManagerConfigurations."declared@bare";
              alone = seen homeManagerConfigurations.alone;
            };
          expected = {
            declared = {
              parentNix = "nix-of-the-nixos-configuration";
              parentClass = "nixos";
              homeDirectory = "/home/declared";
              uid = 1001;
              packages = [ "home-manager-cli" ];
              nix = "nix-of-the-nixos-configuration";
              activatedByTheParent = true;
            };
            undeclared = {
              parentNix = "nix-of-the-nixos-configuration";
              homeDirectory = "";
              uid = null;
              packages = [ "home-manager-cli" ];
              nix = "nix-of-the-nixos-configuration";
              activatedByTheParent = true;
            };
            selecting = {
              parentNix = "nix-of-the-nixos-configuration";
              homeDirectory = "";
              uid = null;
              packages = [ ];
              nix = null;
              activatedByTheParent = false;
            };
            insideANixosConfigurationThatSelects = {
              parentNix = "nix-of-the-nixos-configuration";
              homeDirectory = "";
              uid = null;
              packages = [ ];
              nix = null;
              activatedByTheParent = false;
            };
            alone = {
              parentNix = null;
              homeDirectory = "";
              uid = null;
              packages = [ ];
              nix = null;
              activatedByTheParent = false;
            };
          };
        };

      # A NixOS configuration activates the home-manager configurations
      # that it declares. The `default` NixOS module of caisson
      # imports a module that writes a systemd unit for each such
      # home-manager configuration. The unit is a system unit when the
      # NixOS configuration declares the account of the user of the
      # home-manager configuration in `users.users`. A home-manager
      # configuration whose user has no account there is refused, unless
      # the NixOS configuration lists the user in
      # `caisson.home-manager.activation.usersDeclaredElsewhere`, and
      # then the unit is a user unit.
      #
      # The NixOS configuration `laptop` below has four home-manager
      # configurations. It declares the account of the first. It lists
      # the users of the second and the third as declared elsewhere.
      # The third is nested in a structural configuration that `laptop`
      # declares, and `laptop` activates it too. The fourth is nested in
      # `image`, a second NixOS configuration that `laptop` declares.
      # That home-manager configuration belongs to
      # `image`, and `laptop` writes no unit for it.
      #
      # The NixOS configurations `clash`, `stray` and `both` are each
      # refused with a single assertion.
      # `clash` has two home-manager configurations for one user.
      # `stray` has a home-manager configuration whose user has no
      # account and is not listed, and that fails an assertion of the
      # home-manager configuration; `stray` refuses it without reading
      # the evaluated options of the home-manager configuration, so
      # that assertion is not what stops the evaluation. `both` lists a
      # user that it also declares.
      "test: a NixOS configuration writes a unit for each home-manager configuration declared inside it" =
        {
          expr =
            let
              lib = flakeLibWith [ "x86_64-linux" ];
              top = lib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          users.users.declared.home = "/home/declared";
                          caisson.home-manager.activation.usersDeclaredElsewhere = [
                            "elsewhere"
                            "layered"
                          ];
                          caisson.children.home-manager = {
                            declared = homeManagerConfiguration lib { configModule = { }; };
                            elsewhere = homeManagerConfiguration lib { configModule = { }; };
                          };
                          caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                            moduleImports = _lib: [ ];
                            configModule =
                              { lib, ... }:
                              {
                                caisson.children.home-manager.layered = homeManagerConfiguration lib { configModule = { }; };
                              };
                          };
                          caisson.children.nixos.image = lib.caisson.nixos.mkConfiguration {
                            configModule =
                              { lib, ... }:
                              {
                                users.users.inner.home = "/home/inner";
                                caisson.children.home-manager.inner = homeManagerConfiguration lib { configModule = { }; };
                              };
                          };
                        };
                    };
                    caisson.children.nixos.clash = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          users.users.shared.home = "/home/shared";
                          caisson.children.home-manager = {
                            first = homeManagerConfiguration lib { configModule.home.username = "shared"; };
                            second = homeManagerConfiguration lib { configModule.home.username = "shared"; };
                          };
                        };
                    };
                    caisson.children.nixos.stray = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          caisson.children.home-manager.typo = homeManagerConfiguration lib {
                            configModule = {
                              home.username = "nobody";
                              # It also fails an assertion declared in it,
                              # as a home-manager configuration with no
                              # home directory fails an assertion of
                              # home-manager. Reading the evaluated
                              # options of the home-manager
                              # configuration would throw.
                              assertions = [
                                {
                                  assertion = false;
                                  message = "the home-manager configuration fails";
                                }
                              ];
                            };
                          };
                        };
                    };
                    caisson.children.nixos.both = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          users.users.twice.home = "/home/twice";
                          caisson.home-manager.activation.usersDeclaredElsewhere = [ "twice" ];
                          caisson.children.home-manager.twice = homeManagerConfiguration lib { configModule = { }; };
                        };
                    };
                  };
              };
              units = evaluated: {
                system = builtins.attrNames evaluated.config.systemd.services;
                user = builtins.attrNames evaluated.config.systemd.user.services;
                refused = builtins.map (assertion: assertion.message) (
                  builtins.filter (assertion: !assertion.assertion) evaluated.config.assertions
                );
              };
              laptop = units top.nixosConfigurations.laptop;
              image = units top.nixosConfigurations.image;
              # How many assertions of a NixOS configuration fail, and whether the
              # message of the first names each of the words given.
              refusal =
                name: words:
                let
                  inherit (units top.nixosConfigurations.${name}) refused;
                in
                {
                  count = builtins.length refused;
                  names = builtins.all (word: lib.hasInfix word (builtins.head refused)) words;
                };
            in
            {
              inherit laptop image;
              clash = refusal "clash" [
                "shared"
                "first"
                "second"
              ];
              stray = refusal "stray" [
                "typo"
                "nobody"
                "usersDeclaredElsewhere"
              ];
              both = refusal "both" [ "twice" ];
              # A home-manager configuration that is refused gets no
              # unit of either kind.
              strayUnits = {
                inherit (units top.nixosConfigurations.stray) system user;
              };
            };
          expected = {
            laptop = {
              system = [ "home-manager-declared" ];
              user = [
                "home-manager-elsewhere"
                "home-manager-layered"
              ];
              refused = [ ];
            };
            image = {
              system = [ "home-manager-inner" ];
              user = [ ];
              refused = [ ];
            };
            clash = {
              count = 1;
              names = true;
            };
            stray = {
              count = 1;
              names = true;
            };
            both = {
              count = 1;
              names = true;
            };
            strayUnits = {
              system = [ ];
              user = [ ];
            };
          };
        };

      # A NixOS configuration that declares a home-manager configuration
      # writes the file `caisson/marker.json` under `/etc`.
      # The file holds the digest of the store path of the system that
      # the result of the childless evaluation of the NixOS
      # configuration builds.
      #
      # The stub of NixOS puts the number of system units into the
      # store path of a system. The NixOS configuration `laptop` has a
      # home-manager configuration, and `laptop` declares the account
      # of that home-manager configuration. The system of `laptop`
      # therefore has a single unit. The digest in the file must be
      # that of the system with no units.
      #
      # The NixOS configuration `bare` has no home-manager
      # configuration, and writes no file.
      #
      # The NixOS configuration `outer` declares the NixOS configuration
      # `image`, and `image` has a home-manager
      # configuration. That home-manager configuration belongs to
      # `image`. So `image` writes the file, and `outer` does not:
      # `image` is applied on a different machine, so it checks no
      # marker of `outer`.
      "test: a NixOS configuration with home-manager configurations records the system it runs without them" =
        {
          expr =
            let
              lib = flakeLibWith [ "x86_64-linux" ];
              withHomeManagerConfiguration =
                lib:
                { ... }:
                {
                  users.users.alice.home = "/home/alice";
                  caisson.children.home-manager.alice = homeManagerConfiguration lib { };
                };
              top = lib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
                      configModule = { lib, ... }: withHomeManagerConfiguration lib { };
                    };
                    caisson.children.nixos.bare = lib.caisson.nixos.mkConfiguration {
                      configModule = { };
                    };
                    caisson.children.nixos.outer = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          caisson.children.nixos.image = lib.caisson.nixos.mkConfiguration {
                            configModule = { lib, ... }: withHomeManagerConfiguration lib { };
                          };
                        };
                    };
                  };
              };
              file = "caisson/marker.json";
              recordOf =
                name:
                let
                  inherit (top.nixosConfigurations.${name}.config.environment) etc;
                in
                if etc ? ${file} then builtins.fromJSON etc.${file}.text else null;
            in
            {
              laptop = recordOf "laptop";
              laptopBuilds = top.nixosConfigurations.laptop.config.system.build.toplevel.outPath;
              bare = recordOf "bare";
              outer = recordOf "outer";
              image = recordOf "image";
            };
          expected = {
            laptop = {
              identity = builtins.hashString "sha256" "/nix/store/stub-system-with-0-units";
            };
            laptopBuilds = "/nix/store/stub-system-with-1-units";
            bare = null;
            outer = null;
            image = {
              identity = builtins.hashString "sha256" "/nix/store/stub-system-with-0-units";
            };
          };
        };

      # The library of a flake has registries: its lib overlays, its
      # modules and its package overlays. A configuration and its child
      # configurations share the library, so they have the same
      # registries, and every entry a child configuration holds is an
      # entry of the project. The selectors of the top configuration decide
      # what the project exports: a configuration exports to its parent
      # its child configurations, and none of its registry entries.
      #
      # The library below registers lib overlays, a NixOS module, and a
      # package overlay. `laptop` is a NixOS configuration that declares
      # the home-manager configuration `alice`. Each of them keeps the
      # default selectors, which choose every entry the project
      # registers.
      "test: a top configuration exports the registry entries its selectors choose, whatever its child configurations select" =
        {
          expr =
            let
              lib = flakeLibWith [ "x86_64-linux" ];
              top = lib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
                      configModule = laptopWithAlice;
                    };
                    caisson.libOverlays.exported = overlays: { inherit (overlays) nixos; };
                    caisson.modules.nixos.exported = _modules: { };
                    caisson.pkgOverlays.exported = _overlays: { };
                  };
              };
              exports = top.caisson.manifest.outputs.exports;
              laptop = top.nixosConfigurations.laptop.config.caisson.exports;
            in
            {
              libOverlays = builtins.attrNames exports.libOverlays;
              nixosModules = builtins.attrNames (exports.modules.nixos or { });
              pkgOverlays = builtins.attrNames exports.pkgOverlays;
              # The NixOS configuration exports what its own selectors
              # choose, and its parent exports none of it.
              laptopNixosModules = builtins.attrNames laptop.modules.nixos;
              laptopPkgOverlays = builtins.attrNames laptop.pkgOverlays;
              configurations = builtins.attrNames top.nixosConfigurations;
            };
          expected = {
            libOverlays = [ "nixos" ];
            nixosModules = [ ];
            pkgOverlays = [ ];
            laptopNixosModules = [ "default" ];
            laptopPkgOverlays = [ "tools" ];
            configurations = [ "laptop" ];
          };
        };

      # `export.enabled = false` turns the export of a registry off at
      # the top configuration, with child configurations declared in it.
      "test: a top configuration whose export is disabled exports no registry entry of its child configurations" =
        {
          expr =
            let
              lib = flakeLibWith [ "x86_64-linux" ];
              top = lib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
                      configModule = laptopWithAlice;
                    };
                    caisson.libOverlays.export.enabled = false;
                    caisson.modules.nixos.export.enabled = false;
                    caisson.pkgOverlays.export.enabled = false;
                  };
              };
              exports = top.caisson.manifest.outputs.exports;
            in
            {
              libOverlays = builtins.attrNames exports.libOverlays;
              nixosModules = builtins.attrNames (exports.modules.nixos or { });
              pkgOverlays = builtins.attrNames exports.pkgOverlays;
            };
          expected = {
            libOverlays = [ ];
            nixosModules = [ ];
            pkgOverlays = [ ];
          };
        };

      # A flake that lists the project in `projects` registers what the
      # top configuration of the project exports, under `<project>/<name>`.
      "test: a project that lists a top configuration with child configurations registers the entries its selectors choose" =
        {
          expr =
            let
              lib = flakeLibWith [ "x86_64-linux" ];
              producer = lib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
                      configModule = laptopWithAlice;
                    };
                    caisson.libOverlays.exported = overlays: { inherit (overlays) nixos; };
                    caisson.modules.nixos.exported = _modules: { };
                    caisson.pkgOverlays.exported = _overlays: { };
                  };
              };
              consumer = caisson.mkLib {
                dependencies = mockDependencies;
                projects = _dependencies: { inherit producer; };
              };
              registered =
                registry: builtins.filter (name: lib.hasPrefix "producer/" name) (builtins.attrNames registry);
              manifest = consumer.caisson-core.libManifest;
            in
            {
              libOverlays = registered manifest.libOverlays;
              nixosModules = registered (manifest.modules.nixos or { });
              pkgOverlays = registered (manifest.pkgOverlays or { });
            };
          expected = {
            libOverlays = [ "producer/nixos" ];
            nixosModules = [ ];
            pkgOverlays = [ ];
          };
        };

      # A project exports two lib overlays that import each other, and a
      # flake that lists the project selects one of them.
      "test: a project that lists a project whose exported lib overlays import each other composes them" =
        {
          expr =
            let
              producerLib = caisson.mkLib {
                dependencies = mockDependencies;
                name = "producer";
                systems = [ "x86_64-linux" ];
                libOverlays = _lib: cyclicLibOverlays;
              };
              producer = producerLib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule = {
                  caisson.libOverlays.exported = overlays: { inherit (overlays) a b; };
                };
              };
              consumer = caisson.mkLib {
                dependencies = mockDependencies;
                projects = _dependencies: { inherit producer; };
                extraLibOverlayImports = lib: [ lib.caisson-core.libManifest.libOverlays."producer/a" ];
              };
            in
            {
              inherit (consumer) cyclic-a cyclic-b;
              imports = builtins.map (
                imported: imported.key
              ) consumer.caisson-core.libManifest.libOverlays."producer/a".imports;
            };
          expected = {
            cyclic-a = true;
            cyclic-b = true;
            imports = [ "producer/b" ];
          };
        };

      # Evaluating a NixOS configuration for a system evaluates its child
      # configurations for that system. A home-manager configuration
      # nested in the NixOS configuration therefore has an evaluation
      # result for that system alone, and each evaluation result of the
      # NixOS configuration publishes its home-manager configuration. A
      # NixOS configuration can state other systems for its child
      # configurations (`caisson.forChildren.systems`). It then has
      # those child configurations for the systems it states.
      "test: a home-manager configuration declared inside a NixOS configuration is evaluated for the system of the NixOS configuration" =
        {
          expr =
            let
              lib = flakeLibWith [
                "x86_64-linux"
                "aarch64-linux"
              ];
              declared = lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule = flakeWith { serving = true; };
              };
              top = lib.caisson-core.finalizeTop declared;
              nixosConfigurations = top.children.system.x86_64-linux.children.nixos;
            in
            {
              systemsInsideTheLaptop = builtins.attrNames nixosConfigurations.laptop.children.system;
              homeManagerConfigurationSystem =
                nixosConfigurations.laptop.children.system.x86_64-linux.children.home-manager.alice.system;
              imagesOfTheServer = builtins.attrNames nixosConfigurations.server.children.system;
              published = builtins.filter (name: lib.hasSuffix "alice@laptop" name) (
                builtins.attrNames
                  (lib.caisson.structural.mkTopConfiguration {
                    moduleImports = _lib: [ ];
                    configModule = flakeWith { serving = true; };
                  }).homeConfigurations
              );
            };
          expected = {
            systemsInsideTheLaptop = [ "x86_64-linux" ];
            homeManagerConfigurationSystem = "x86_64-linux";
            imagesOfTheServer = [ "aarch64-linux" ];
            published = [
              "aarch64-linux/alice@laptop"
              "x86_64-linux/alice@laptop"
            ];
          };
        };

      # How a configuration is published is recorded on its manifest
      # when it is constructed, and applied where it is exported, so
      # an entry holds the integration, the upstream mapping, the name
      # and the value. A library that composes neither the nixos nor the
      # home-manager integration publishes such entries: it reads
      # nothing but the entries.
      "test: an entry holds what a top configuration needs to publish it" = {
        expr =
          let
            lib = flakeLibWith [ "x86_64-linux" ];
            top = lib.caisson-core.finalizeTop (
              lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule = flakeWith { serving = false; };
              }
            );
            entries = top.outputs.exports.configurations;
            elsewhere = caisson.mkLib { dependencies = mockDependencies; };
            published = elsewhere.caisson.integrations.publish entries;
          in
          {
            composesNeither = !(elsewhere.caisson ? nixos) && !(elsewhere.caisson ? home-manager);
            recorded = top.children.system.x86_64-linux.children.home-manager.alice.exportsTo.upstream.attrset;
            attrsets = builtins.attrNames published;
            homeManagerConfigurations = builtins.attrNames published.homeConfigurations;
            # The nested configurations are in `configurations` under
            # the names their integration gives them, and the
            # compatibility output holds the same values.
            inConfigurations = builtins.attrNames published.configurations.home-manager;
            same = builtins.all (
              name:
              published.configurations.home-manager.${name}.config.home.username
              == published.homeConfigurations.${name}.config.home.username
            ) (builtins.attrNames published.homeConfigurations);
            user = published.homeConfigurations."alice@laptop".config.home.username;
            described = builtins.map (entry: entry.description or null) (
              builtins.filter (entry: entry.integration == "home-manager") entries
            );
          };
        expected = {
          composesNeither = true;
          recorded = "homeConfigurations";
          attrsets = [
            "configurations"
            "homeConfigurations"
            "nixosConfigurations"
          ];
          homeManagerConfigurations = [
            "alice"
            "alice@laptop"
            "dana@laptop"
          ];
          inConfigurations = [
            "alice"
            "alice@laptop"
            "dana@laptop"
          ];
          same = true;
          user = "alice";
          described = [
            null
            "named alice@laptop from its name and the name of the NixOS configuration it is under"
            "named dana@laptop from its name and the name of the NixOS configuration it is under"
          ];
        };
      };

      # A published name may not contain `/`, which separates the
      # parts of a name, and a home-manager configuration whose name
      # does is refused.
      "test: a home-manager configuration whose published name holds the separator is refused" = {
        expr =
          builtins.attrNames
            ((flakeLibWith [ "x86_64-linux" ]).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.home-manager."alice/work" = lib.caisson.home-manager.mkConfiguration {
                    configModule = { };
                    check = false;
                  };
                };
            }).homeConfigurations;
        expectedError = {
          type = "ThrownError";
          msg = "named `alice/work`, and a published name may not contain\\s+`/`";
        };
      };

      # A configuration name may not be empty, and a child
      # configuration declared under the name `""` is refused where it
      # is declared.
      "test: a child configuration named with the empty string is refused" = {
        expr =
          builtins.attrNames
            ((flakeLibWith [ "x86_64-linux" ]).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos."" = lib.caisson.nixos.mkConfiguration {
                    configModule = { };
                  };
                };
            }).configurations;
        expectedError = {
          type = "ThrownError";
          msg = "is named ``, and a configuration name may not be empty";
        };
      };

      # The refusal of a child configuration named `""` does not
      # depend on its being exported.
      "test: an unexported child named with the empty string is refused" = {
        expr =
          builtins.attrNames
            ((flakeLibWith [ "x86_64-linux" ]).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nixos."" = lib.caisson.nixos.mkConfiguration {
                    configModule = { };
                  };
                  caisson.exported.nixos = _: { };
                };
            }).checks.x86_64-linux;
        expectedError = {
          type = "ThrownError";
          msg = "is named ``, and a configuration name may not be empty";
        };
      };
    };

  # The structural integration: the empty integration, evaluating
  # caisson's core module over a composition and returning what the
  # selectors chose.
  structural =
    let
      # The package set of `colmena eval` for a colmena configuration
      # of the integration `type` evaluated for x86_64-linux, in a
      # composition with no package config.
      introspectPkgsOfType =
        type:
        (caisson.mkLib {
          dependencies = mockDependencies;
          libOverlays = _lib: {
            caisson-colmena = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/caisson-colmena");
          };
        }).caisson.caisson-colmena.introspectPkgsOf
          {
            inherit type;
            system = "x86_64-linux";
            pkgSets = { };
          };
      registeringLib = caisson.mkLib {
        dependencies = mockDependencies;
        modules = callbackLib: {
          flake = {
            thing = callbackLib.caisson.flake-parts.mkModule ({ ... }: { });
            other = callbackLib.caisson.flake-parts.mkModule ({ ... }: { });
          };
          structural = {
            # Each entry stamps `whichEntry` with a marker, so which
            # entry a selection applied is observable in the evaluated
            # configuration.
            default = callbackLib.caisson.structural.mkModule (
              { ... }:
              { lib, ... }:
              {
                options.whichEntry = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                };
                config.whichEntry = "from-the-default";
              }
            );
            # Applied only when selected by name: imported together with
            # the default default it would conflict with the definition
            # above.
            named = callbackLib.caisson.structural.mkModule (
              { ... }:
              { lib, ... }:
              {
                options.whichEntry = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                };
                config.whichEntry = "from-the-registry";
              }
            );
          };
        };
        libOverlays = _lib: {
          provider = mkLibOverlay (
            { ... }:
            {
              overlay = _final: _prev: {
                provided = true;
              };
            }
          );
        };
      };
      # The same composition with a name declared, contributing the
      # namespace of that name to the composed library.
      namespacedLib = caisson.mkLib {
        dependencies = mockDependencies;
        name = "named-composition";
        libOverlays = _lib: {
          named-composition = mkLibOverlay (
            { ... }:
            {
              overlay = _final: prev: {
                named-composition = (prev.named-composition or { }) // {
                  marker = "from-the-namespace-overlay";
                };
              };
            }
          );
        };
      };
      # An option the nested configurations stamp, so which module a
      # configuration evaluated is observable.
      markerOption =
        { lib, ... }:
        {
          options.marker = lib.mkOption { type = lib.types.str; };
        };
      # A composition whose registered configurations nest: the top configuration,
      # found under the name the composition declares, declares `inner`
      # (found under its name) and `plain` (a module passed), and
      # `inner` declares `leaf`, which reads the marker of the
      # configuration it is declared in.
      nestingLib = caisson.mkLib {
        dependencies = mockDependencies;
        name = "nesting";
        configs = callbackLib: {
          structural = {
            nesting = callbackLib.caisson.structural.mkModule (
              { ... }:
              { lib, ... }:
              {
                imports = [ markerOption ];
                marker = "top";
                caisson.children.structural.inner = lib.caisson.structural.mkConfiguration { };
                caisson.children.structural.plain = lib.caisson.structural.mkConfiguration {
                  configModule = { };
                };
              }
            );
            inner = callbackLib.caisson.structural.mkModule (
              { ... }:
              { lib, ... }:
              {
                imports = [ markerOption ];
                marker = "${lib.caisson-core.evalManifest.name}, registered";
                caisson.children.structural.leaf = lib.caisson.structural.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ markerOption ];
                      marker = "leaf inside ${lib.caisson-core.evalManifest.parent.value.config.marker}";
                    };
                };
              }
            );
          };
        };
      };
      selectors =
        { ... }:
        {
          caisson.modules.flake.exported = modules: { inherit (modules) thing; };
          caisson.libOverlays.exported = overlays: { inherit (overlays) provider; };
        };
      # The names of the `flake` modules that a structural top
      # configuration over `registeringLib` with the modules `settings`
      # exports.
      exportedNames =
        settings:
        builtins.attrNames
          (registeringLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule = {
              imports = settings;
            };
          }).modules.flake or { };
    in
    {
      # A registry name may hold an `@`. The key of the registry
      # wrapper is `modules.<class>.<name>@<project>`, and the selection
      # and the `declaration` event of the module name the whole name,
      # `dev@shell`, and the project that registered it.
      "test: a module whose registry name holds an @ is recorded under its whole name" = {
        expr =
          let
            atLib = caisson.mkLib {
              dependencies = mockDependencies;
              name = "at-names";
              modules = callbackLib: {
                structural."dev@shell" = callbackLib.caisson.structural.mkModule ({ ... }: { });
              };
            };
            manifest =
              (atLib.caisson.structural.mkTopConfiguration {
                moduleImports = lib: [ lib.caisson.modules.structural."dev@shell" ];
                configModule = { };
              }).caisson.manifest;
            declared = builtins.filter (
              event: event.operation == "declaration" && atLib.hasPrefix "modules." event.key
            ) manifest.history;
          in
          {
            inherit (manifest.moduleImports) selected;
            declared = builtins.map (event: {
              inherit (event) key;
              inherit (event.origin) project;
            }) declared;
          };
        expected = {
          selected = [ "modules.structural.dev@shell" ];
          declared = [
            {
              key = "modules.structural.dev@shell";
              project = "at-names";
            }
          ];
        };
      };

      # An inline config module records the inline-module sentence as
      # its file, whether it is an attribute set or a function.
      "test: an inline config module records its file whether it is a set or a function" = {
        expr =
          let
            fileLib = caisson.mkLib {
              dependencies = mockDependencies;
              name = "inline-file";
            };
            inlineFilesOf =
              configModule:
              builtins.map (event: event.origin.file) (
                builtins.filter (event: event.operation == "declaration" && fileLib.hasPrefix "inline/" event.key)
                  (fileLib.caisson.structural.mkTopConfiguration { inherit configModule; }).caisson.manifest.history
              );
          in
          {
            set = inlineFilesOf { };
            function = inlineFilesOf ({ ... }: { });
          };
        expected = {
          set = [ "the inline module of the structural top configuration `inline-file`" ];
          function = [ "the inline module of the structural top configuration `inline-file`" ];
        };
      };

      "test: a top configuration returns the selected exports with the manifest beside them" = {
        expr =
          let
            top = registeringLib.caisson.structural.mkTopConfiguration {
              configModule = registeringLib.caisson.structural.mkModule selectors;
            };
          in
          {
            modules = builtins.attrNames top.modules.flake;
            libOverlays = builtins.attrNames top.libOverlays;
            hasManifest = top.caisson.manifest ? modules;
          };
        expected = {
          modules = [ "thing" ];
          libOverlays = [ "provider" ];
          hasManifest = true;
        };
      };

      # `caisson.flakeOutputs.modules` selects which exported modules
      # the flake publishes in its `modules` output. This flake
      # publishes none. The exported module `thing` is still in the
      # manifest of the flake, where a flake that lists this flake in
      # `projects` reads it. The `default` entry in the output is the
      # empty module that the `flake` class always has.
      "test: a flake keeps an exported module in the manifest and off the modules output" = {
        expr =
          let
            flake = registeringLib.caisson.flake-parts.mkTopConfiguration {
              configModule = registeringLib.caisson.flake-parts.mkModule (
                { ... }:
                {
                  imports = [ selectors ];
                  systems = [ "x86_64-linux" ];
                  caisson.flakeOutputs.modules = _: { };
                }
              );
              moduleImports = _lib: [ ];
            };
          in
          {
            output = builtins.attrNames flake.modules.flake;
            manifest = builtins.attrNames flake.lib.caisson-core.evalManifest.outputs.exports.modules.flake;
          };
        expected = {
          output = [ "default" ];
          manifest = [ "thing" ];
        };
      };

      "test: flake-parts and structural top configurations export the same registries" = {
        expr =
          let
            top = registeringLib.caisson.structural.mkTopConfiguration {
              configModule = registeringLib.caisson.structural.mkModule selectors;
            };
            flake = registeringLib.caisson.flake-parts.mkTopConfiguration {
              configModule = registeringLib.caisson.flake-parts.mkModule (
                { ... }:
                {
                  imports = [ selectors ];
                  systems = [ "x86_64-linux" ];
                }
              );
              moduleImports = _lib: [ ];
            };
          in
          {
            sameModules =
              builtins.attrNames flake.modules.flake == [ "default" ] ++ builtins.attrNames top.modules.flake;
            sameOverlays =
              builtins.attrNames flake.lib.caisson-core.evalManifest.outputs.exports.libOverlays
              == builtins.attrNames top.libOverlays;
            # Both publish the composed library as `lib`, with the
            # manifest of the top configuration in it.
            sameLib =
              builtins.attrNames top.lib.caisson-core.evalManifest.outputs.exports.libOverlays
              == builtins.attrNames top.libOverlays
              && top.lib.caisson-core.evalManifest.type == "structural"
              && builtins.attrNames top.lib.caisson == builtins.attrNames flake.lib.caisson;
          };
        expected = {
          sameModules = true;
          sameOverlays = true;
          sameLib = true;
        };
      };

      # The export settings of a class are options that caisson
      # declares for each class of the composition. A setting for a
      # class the composition does not have is refused, and so is a
      # setting a class does not have. Each would otherwise be ignored,
      # and the class would export its default selection.
      "test: an export setting is refused for an unknown class and for an unknown name" = {
        expr =
          let
            evaluates =
              settings:
              (builtins.tryEval (
                builtins.deepSeq (builtins.mapAttrs (_: builtins.attrNames)
                  (registeringLib.caisson-core.finalizeTop (
                    registeringLib.caisson.structural.mkConfiguration {
                      configModule = {
                        caisson.modules = settings;
                      };
                      moduleImports = _lib: [ ];
                    }
                  )).value.config.caisson.exports.modules
                ) true
              )).success;
          in
          {
            aClassOfTheComposition = evaluates { flake.exported = modules: modules; };
            aMisspelledClass = evaluates { flaek.exported = modules: modules; };
            aMisspelledSetting = evaluates { flake.exportd = modules: modules; };
          };
        expected = {
          aClassOfTheComposition = true;
          aMisspelledClass = false;
          aMisspelledSetting = false;
        };
      };

      # The settings of a class are the options of a submodule, so the
      # module system refuses a name under `export` that is not an
      # option, and an `export` that is not an attribute set.
      "test: a misspelled name under export is refused" = {
        expr = exportedNames [ { caisson.modules.flake.export.enabeld = false; } ];
        expectedError = {
          type = "ThrownError";
          msg = "The option `caisson\\.modules\\.flake\\.export\\.enabeld' does not exist";
        };
      };

      "test: an export that is a boolean is refused" = {
        expr = exportedNames [ { caisson.modules.flake.export = false; } ];
        expectedError = {
          type = "ThrownError";
          msg = "a value of type `bool'[[:space:]]+rather than an attribute set for the option[[:space:]]+`caisson\\.modules\\.flake\\.export'";
        };
      };

      "test: a misspelled setting of a class is refused" = {
        expr = exportedNames [ { caisson.modules.flake.exportd = modules: modules; } ];
        expectedError = {
          type = "ThrownError";
          msg = "The option `caisson\\.modules\\.flake\\.exportd' does not exist";
        };
      };

      # The exports of one class force the export settings of no other
      # class: the settings of `structural` throw when forced, and the
      # `flake` modules are exported without them.
      "test: the exports of a class force no export settings of another class" = {
        expr = exportedNames [
          {
            caisson.modules.structural.export.enabled = throw "the export settings of structural were forced";
          }
        ];
        expected = [
          "other"
          "thing"
        ];
      };

      # A priority on either setting takes effect, and equal definitions
      # of `export.enabled` merge.
      "test: the export settings take priorities and merge equal definitions" = {
        expr = {
          default = exportedNames [ ];
          disabled = exportedNames [ { caisson.modules.flake.export.enabled = false; } ];
          mkDefaultEnabled = exportedNames [
            { caisson.modules.flake.export.enabled = lib.mkDefault false; }
          ];
          mkDefaultOverridden = exportedNames [
            { caisson.modules.flake.export.enabled = lib.mkDefault false; }
            { caisson.modules.flake.export.enabled = true; }
          ];
          twiceEnabled = exportedNames [
            { caisson.modules.flake.export.enabled = false; }
            { caisson.modules.flake.export.enabled = false; }
          ];
          mkDefaultExported = exportedNames [
            { caisson.modules.flake.exported = lib.mkDefault (_: { }); }
            { caisson.modules.flake.exported = modules: { inherit (modules) thing; }; }
          ];
          split = exportedNames [
            { caisson.modules.flake.export.enabled = true; }
            { caisson.modules.flake.exported = modules: { inherit (modules) thing; }; }
          ];
        };
        expected = {
          default = [
            "other"
            "thing"
          ];
          disabled = [ ];
          mkDefaultEnabled = [ ];
          mkDefaultOverridden = [
            "other"
            "thing"
          ];
          twiceEnabled = [ ];
          mkDefaultExported = [ "thing" ];
          split = [ "thing" ];
        };
      };

      "test: the default default applies the entries named default" = {
        expr =
          (registeringLib.caisson-core.finalizeTop (
            registeringLib.caisson.structural.mkConfiguration {
              configModule = { };
            }
          )).value.config.whichEntry;
        expected = "from-the-default";
      };

      "test: a selection by name replaces the default default" = {
        expr =
          (registeringLib.caisson-core.finalizeTop (
            registeringLib.caisson.structural.mkConfiguration {
              configModule = { };
              moduleImports = lib: [ lib.caisson.modules.structural.named ];
            }
          )).value.config.whichEntry;
        expected = "from-the-registry";
      };

      # No entry point takes a `name`: a parentless configuration's name
      # is the name declared on mkLib. The pattern of the entry point
      # refuses the argument before the configuration is evaluated, so a `name`
      # can never quietly name the configuration.
      "test: a name argument is refused" = {
        expr = namespacedLib.caisson.structural.mkConfiguration {
          configModule = { };
          moduleImports = _lib: [ ];
          name = "named-top";
        };
        expectedError = unexpectedArgument "mkConfiguration" "name";
      };

      # flake-parts keys an exported module by moduleLocation, which
      # defaults to self.outPath, a rev-sensitive identity. The
      # project's name is rev-independent, so two revisions of one flake
      # key their modules identically and deduplicate rather than
      # colliding on an already-declared option.
      "test: moduleLocation is the declared name, not a store path" = {
        expr =
          let
            mkOutputs =
              tag:
              (caisson.mkLib {
                dependencies = mockDependencies;
                name = "rev-independent";
                modules = callbackLib: {
                  flake = {
                    thing = callbackLib.caisson.flake-parts.mkModule ({ ... }: { });
                  };
                };
              }).caisson.flake-parts.mkTopConfiguration
                {
                  configModule = {
                    systems = [ "x86_64-linux" ];
                    caisson.modules.flake.exported = modules: { inherit (modules) thing; };
                    flake.revTag = tag;
                  };
                  moduleImports = _lib: [ ];
                };
            # flake-parts publishes an exported module as a function, so
            # the stamped identity is read by applying it.
            stamp = outputs: (outputs.modules.flake.thing { })._file;
            first = mkOutputs "one";
            second = mkOutputs "two";
          in
          {
            file = builtins.toString (stamp first);
            # Two evaluation results that differ only in a rev-like fact stamp
            # their exported module the same, which is what lets a
            # consumer composing both deduplicate.
            sameAcrossRevs = builtins.toString (stamp first) == builtins.toString (stamp second);
          };
        expected = {
          file = "rev-independent#modules.flake.thing";
          sameAcrossRevs = true;
        };
      };

      # With no name declared, moduleLocation is not set and
      # flake-parts falls back to its default, derived from `self`.
      # These compositions supply no `self`, so that fallback is
      # observable as flake-parts' complaint rather than as a
      # name-shaped identity.
      "test: a composition declaring no name leaves moduleLocation to flake-parts" = {
        expr =
          let
            outputs =
              (caisson.mkLib {
                dependencies = mockDependencies;
                modules = callbackLib: {
                  flake = {
                    thing = callbackLib.caisson.flake-parts.mkModule ({ ... }: { });
                  };
                };
              }).caisson.flake-parts.mkTopConfiguration
                {
                  configModule = {
                    systems = [ "x86_64-linux" ];
                    caisson.modules.flake.exported = modules: { inherit (modules) thing; };
                  };
                  moduleImports = _lib: [ ];
                };
            stamped = outputs.modules.flake.thing { };
          in
          (builtins.tryEval (builtins.deepSeq stamped._file true)).success;
        expected = false;
      };

      # A top configuration whose mkLib call passes no `name`, with a
      # flake-parts configuration registered, is refused, with the
      # registered names, rather than evaluated with no config module.
      "test: a top configuration with no name and registered configurations is refused" = {
        expr =
          (caisson.mkLib {
            dependencies = mockDependencies;
            systems = [ "x86_64-linux" ];
            configs = callbackLib: {
              flake-parts.my-project = callbackLib.caisson.flake-parts.mkModule (
                { ... }:
                {
                  perSystem.packages.probe = derivation {
                    name = "probe";
                    system = "x86_64-linux";
                    builder = "/bin/sh";
                  };
                }
              );
            };
          }).caisson.flake-parts.mkTopConfiguration
            { moduleImports = _lib: [ ]; };
        expectedError = {
          type = "ThrownError";
          msg = "the flake-parts top configuration has no name, since the mkLib call[[:space:]]+passes no `name`, and it is given no `configModule`. The configurations[[:space:]]+registered for flake-parts are my-project.[[:space:]]+Set `name` in the mkLib call";
        };
      };

      # A top configuration whose mkLib call passes no `name`, with nothing
      # registered for its integration, has no config module: a
      # project that only registers modules evaluates.
      "test: a top configuration with no name and nothing registered for its integration has no config module" =
        {
          expr =
            let
              outputs =
                (caisson.mkLib {
                  dependencies = mockDependencies;
                  systems = [ "x86_64-linux" ];
                  modules = callbackLib: {
                    flake.thing = callbackLib.caisson.flake-parts.mkModule ({ ... }: { });
                  };
                }).caisson.flake-parts.mkTopConfiguration
                  { moduleImports = _lib: [ ]; };
            in
            builtins.attrNames outputs.packages;
          expected = [ "x86_64-linux" ];
        };

      # A structural top configuration is refused the same way where
      # configurations are registered for the structural integration.
      "test: a structural top configuration with no name and registered structural configurations is refused" =
        {
          expr = builtins.attrNames (
            (caisson.mkLib {
              dependencies = mockDependencies;
              systems = [ "x86_64-linux" ];
              configs = callbackLib: {
                structural.my-project = callbackLib.caisson.structural.mkModule { };
              };
            }).caisson.structural.mkTopConfiguration
              { moduleImports = _lib: [ ]; }
          );
          expectedError = {
            type = "ThrownError";
            msg = "the structural top configuration has no name, since the mkLib call[[:space:]]+passes no `name`, and it is given no `configModule`. The configurations[[:space:]]+registered for structural are my-project.[[:space:]]+Set `name` in the mkLib call";
          };
        };

      # A structural top configuration with no name and nothing registered for
      # the structural integration has no config module.
      "test: a structural top configuration with no name and nothing registered for its integration has no config module" =
        {
          expr = builtins.attrNames (
            (caisson.mkLib {
              dependencies = mockDependencies;
              systems = [ "x86_64-linux" ];
            }).caisson.structural.mkTopConfiguration
              { moduleImports = _lib: [ ]; }
          );
          expected = [
            "caisson"
            "checks"
            "configurations"
            "evalDataDirs"
            "lib"
            "libOverlays"
            "modules"
            "pkgOverlays"
            "sourceDirs"
          ];
        };

      # The package set of `colmena eval` is refused with the name of
      # the integration the colmena configuration was built with, the
      # `type` of its manifest: the colmena integration builds its hive
      # with the functions of caisson-colmena.
      "test: the package set of colmena eval of a colmena configuration is refused under the name colmena" =
        {
          expr = introspectPkgsOfType "colmena";
          expectedError = {
            type = "ThrownError";
            msg = "[^.]caisson\\.colmena: `colmena eval` of the colmena configuration for x86_64-linux";
          };
        };

      "test: the package set of colmena eval of a caisson-colmena configuration is refused under the name caisson-colmena" =
        {
          expr = introspectPkgsOfType "caisson-colmena";
          expectedError = {
            type = "ThrownError";
            msg = "[^.]caisson\\.caisson-colmena: `colmena eval` of the colmena configuration for x86_64-linux";
          };
        };

      "test: an evaluator argument is refused" = {
        expr = registeringLib.caisson.structural.mkConfiguration {
          configModule = { };
          modules = [ ];
        };
        expectedError = unexpectedArgument "mkConfiguration" "modules";
      };

      "test: ecosystemSrc is refused, the integration wrapping no ecosystem" = {
        expr = registeringLib.caisson.structural.mkConfiguration {
          configModule = { };
          ecosystemSrc = ./.;
        };
        expectedError = unexpectedArgument "mkConfiguration" "ecosystemSrc";
      };

      # Child configurations of a structural configuration, declared in
      # `caisson.children.structural`. Each child is finalized with
      # its attribute name, such as `inner` for
      # `caisson.children.structural.inner`, and with the manifest
      # of the result of the childless evaluation of its parent. A child
      # that passes no module takes the configuration registered under
      # its attribute name.
      "test: a nested configuration is finalized under its name and the result of its parent's childless evaluation" =
        {
          expr =
            let
              top = nestingLib.caisson-core.finalizeTop (nestingLib.caisson.structural.mkConfiguration { });
              inner = top.children.structural.inner;
              leaf = inner.children.structural.leaf;
            in
            {
              topName = top.name;
              topChildren = builtins.mapAttrs (_: builtins.attrNames) top.children;
              topOption = builtins.attrNames top.value.config.caisson.children.structural;
              optionIsTheChild = top.value.config.caisson.children.structural.inner.name;
              innerParent = {
                inherit (inner.parent) name childless;
                children = inner.parent.children;
              };
              innerMarker = inner.value.config.marker;
              innerSeesItself = inner.value.config.caisson.manifest.name;
              leafMarker = leaf.value.config.marker;
              leafNearest = leaf.nearest.structural.name;
              leafAncestors = builtins.map (ancestor: ancestor.name) leaf.ancestors;
              plainHasNone = top.children.structural.plain.children;
            };
          expected = {
            topName = "nesting";
            topChildren = {
              structural = [
                "inner"
                "plain"
              ];
            };
            topOption = [
              "inner"
              "plain"
            ];
            optionIsTheChild = "inner";
            innerParent = {
              name = "nesting";
              childless = true;
              children = { };
            };
            innerMarker = "inner, registered";
            innerSeesItself = "inner";
            leafMarker = "leaf inside inner, registered";
            leafNearest = "inner";
            leafAncestors = [
              "nesting"
              "nesting"
              "inner"
            ];
            plainHasNone = { };
          };
        };

      # Re-export: a configuration exports the configurations nested
      # in it that `exported` selects, and none of their registry
      # entries. The registry entries of the top configuration are what its
      # own selectors choose, whatever the configurations nested in it
      # select.
      "test: what the configurations declared inside select is not passed up" = {
        expr =
          let
            exportsOf =
              exported:
              (registeringLib.caisson-core.finalizeTop (
                registeringLib.caisson.structural.mkConfiguration {
                  moduleImports = _lib: [ ];
                  configModule =
                    { lib, ... }:
                    {
                      caisson.modules.flake.exported = modules: { inherit (modules) thing; };
                      caisson.libOverlays.exported = _overlays: { };
                      caisson.exported.structural = exported;
                      caisson.children.structural.middle = lib.caisson.structural.mkConfiguration {
                        moduleImports = _lib: [ ];
                        configModule =
                          { lib, ... }:
                          {
                            caisson.modules.flake.exported = _modules: { };
                            caisson.libOverlays.exported = _overlays: { };
                            caisson.children.structural.deep = lib.caisson.structural.mkConfiguration {
                              moduleImports = _lib: [ ];
                              configModule = {
                                caisson.modules.flake.exported = modules: { inherit (modules) other; };
                                caisson.libOverlays.exported = overlays: { inherit (overlays) provider; };
                              };
                            };
                          };
                      };
                    };
                }
              )).outputs.exports;
            names = exports: {
              modules = builtins.attrNames exports.modules.flake;
              libOverlays = builtins.attrNames exports.libOverlays;
            };
          in
          {
            all = names (exportsOf (configurations: configurations));
            none = names (exportsOf (_configurations: { }));
          };
        expected = {
          all = {
            modules = [ "thing" ];
            libOverlays = [ ];
          };
          none = {
            modules = [ "thing" ];
            libOverlays = [ ];
          };
        };
      };

      "test: mkConfigurations declares every registered configuration of the class" = {
        expr = builtins.attrNames (nestingLib.caisson.structural.mkConfigurations { });
        expected = [
          "inner"
          "nesting"
        ];
      };

      # A child configuration sees its parent without the child
      # configurations of that parent. A definition in the parent that
      # reads one of those children unguarded fails once a child gets
      # the value it defines. The same definition is readable from the
      # parent itself.
      "test: a nested configuration cannot read a result of the configurations beside it" = {
        expr =
          let
            top = nestingLib.caisson-core.finalizeTop (
              nestingLib.caisson.structural.mkConfiguration {
                configModule =
                  { config, lib, ... }:
                  {
                    imports = [ markerOption ];
                    marker = config.caisson.children.structural.quiet.value.config.marker;
                    caisson.children.structural.quiet = lib.caisson.structural.mkConfiguration {
                      configModule = {
                        imports = [ markerOption ];
                        marker = "quiet";
                      };
                    };
                    caisson.children.structural.reader = lib.caisson.structural.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ markerOption ];
                          marker = lib.caisson-core.evalManifest.parent.value.config.marker;
                        };
                    };
                  };
              }
            );
          in
          {
            fromTheHolder = top.value.config.marker;
            quiet = top.children.structural.quiet.value.config.marker;
            reader = (builtins.tryEval top.children.structural.reader.value.config.marker).success;
          };
        expected = {
          fromTheHolder = "quiet";
          quiet = "quiet";
          reader = false;
        };
      };

      # A user who meets this error needs three facts from it: the option
      # that was read, that the child configurations of a configuration
      # get it from the evaluation without the children of that
      # configuration, and the
      # guard that keeps a definition out of that evaluation.
      "test: the refusal of a read from inside names the option, the reason and the guard" = {
        expr =
          (nestingLib.caisson-core.finalizeTop (
            nestingLib.caisson.structural.mkConfiguration {
              configModule =
                { config, lib, ... }:
                {
                  imports = [ markerOption ];
                  marker = config.caisson.children.structural.quiet.value.config.marker;
                  caisson.children.structural.quiet = lib.caisson.structural.mkConfiguration {
                    configModule = {
                      imports = [ markerOption ];
                      marker = "quiet";
                    };
                  };
                  caisson.children.structural.reader = lib.caisson.structural.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        imports = [ markerOption ];
                        marker = lib.caisson-core.evalManifest.parent.value.config.marker;
                      };
                  };
                };
            }
          )).children.structural.reader.value.config.marker;
        expectedError = {
          type = "ThrownError";
          msg = "`caisson\\.children\\.structural\\.quiet` was forced in the childless evaluation[\\s\\S]*leaves out the child configurations of the structural\\s+configuration[\\s\\S]*Guard such a definition with `!lib\\.caisson\\.evalManifest\\.childless`";
        };
      };

      # A configuration declares a child under
      # `caisson.children.<integration>.<name>`, and the manifest holds it
      # under `children.<integration>.<name>`. The selector and the note
      # of an integration are `caisson.exported.<integration>` and
      # `caisson.exportNote.<integration>`. No option is declared under
      # `caisson.<integration>`.
      "test: a child is declared under caisson.children and its export settings under caisson.exported and caisson.exportNote" =
        {
          expr =
            let
              top = nestingLib.caisson-core.finalizeTop (
                nestingLib.caisson.structural.mkConfiguration {
                  configModule =
                    { lib, options, ... }:
                    {
                      options.probe = lib.mkOption { type = lib.types.raw; };
                      config = {
                        probe = {
                          children = options.caisson.children ? structural;
                          exported = options.caisson.exported ? structural;
                          exportNote = options.caisson.exportNote ? structural;
                          underTheIntegration = options.caisson ? structural;
                        };
                        caisson.children.structural.kept = lib.caisson.structural.mkConfiguration { };
                        caisson.children.structural.left = lib.caisson.structural.mkConfiguration { };
                        caisson.exported.structural = configurations: { inherit (configurations) kept; };
                        caisson.exportNote.structural = "the structural configuration `left` stays here";
                      };
                    };
                }
              );
              inherit (top.value) config;
            in
            {
              inherit (config) probe;
              children = builtins.attrNames top.children.structural;
              exported = builtins.attrNames (
                config.caisson.exported.structural config.caisson.children.structural
              );
              note = config.caisson.exportNote.structural;
            };
          expected = {
            probe = {
              children = true;
              exported = true;
              exportNote = true;
              underTheIntegration = false;
            };
            children = [
              "kept"
              "left"
            ];
            exported = [ "kept" ];
            note = "the structural configuration `left` stays here";
          };
        };

      "test: a child declared under caisson.<integration>.configurations is refused as an undeclared option" =
        {
          expr =
            (nestingLib.caisson-core.finalizeTop (
              nestingLib.caisson.structural.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    caisson.structural.configurations.inner = lib.caisson.structural.mkConfiguration { };
                  };
              }
            )).children;
          expectedError = {
            type = "ThrownError";
            msg = "The option `caisson\\.structural";
          };
        };

      "test: what is declared under an integration must be a configuration of that integration" = {
        expr =
          let
            declaring =
              definition:
              (nestingLib.caisson-core.finalizeTop (
                nestingLib.caisson.structural.mkConfiguration {
                  configModule = { lib, ... }: definition lib;
                }
              )).children;
          in
          {
            attrset =
              (builtins.tryEval
                (declaring (_lib: {
                  caisson.children.structural.wrong = { };
                })).structural.wrong.name
              ).success;
            otherIntegration =
              (builtins.tryEval
                (declaring (lib: {
                  caisson.children.flake-parts.wrong = lib.caisson.structural.mkConfiguration { };
                })).flake-parts.wrong.name
              ).success;
          };
        expected = {
          attrset = false;
          otherIntegration = false;
        };
      };

      # A flake-parts configuration has child configurations as a
      # structural configuration does. Each child is finalized under its
      # attribute name and the manifest of the result of the childless
      # evaluation of the flake-parts configuration. The registry
      # entries a child selects are not exported: the flake outputs hold
      # what the selectors of the flake-parts configuration choose.
      "test: a flake-parts configuration holds configurations declared inside it" = {
        expr =
          let
            top = registeringLib.caisson-core.finalizeTop (
              registeringLib.caisson.flake-parts.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    systems = [ "x86_64-linux" ];
                    caisson.modules.flake.exported = _modules: { };
                    caisson.libOverlays.exported = _overlays: { };
                    caisson.children.structural.inner = lib.caisson.structural.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule = {
                        caisson.modules.flake.exported = modules: { inherit (modules) thing; };
                        caisson.libOverlays.exported = overlays: { inherit (overlays) provider; };
                      };
                    };
                  };
                moduleImports = _lib: [ ];
              }
            );
            inner = top.children.structural.inner;
          in
          {
            type = top.type;
            children = builtins.mapAttrs (_: builtins.attrNames) top.children;
            innerParent = {
              inherit (inner.parent) type childless;
            };
            innerNearest = builtins.attrNames inner.nearest;
            flakeModules = builtins.attrNames top.outputs.flake.modules.flake;
            flakeLibOverlays = builtins.attrNames top.outputs.exports.libOverlays;
            # `mkTopConfiguration` is the finalized configuration's flake
            # outputs.
            topReturnsTheFlakeOutputs =
              let
                args = {
                  configModule = {
                    systems = [ "x86_64-linux" ];
                  };
                  moduleImports = _lib: [ ];
                };
                finalized = registeringLib.caisson-core.finalizeTop (
                  registeringLib.caisson.flake-parts.mkConfiguration args
                );
              in
              builtins.attrNames (registeringLib.caisson.flake-parts.mkTopConfiguration args)
              == builtins.attrNames finalized.outputs.flake;
          };
        expected = {
          type = "flake-parts";
          children = {
            structural = [ "inner" ];
          };
          innerParent = {
            type = "flake-parts";
            childless = true;
          };
          innerNearest = [ "flake-parts" ];
          flakeModules = [ "default" ];
          flakeLibOverlays = [ ];
          topReturnsTheFlakeOutputs = true;
        };
      };

      # flake-parts' `systems` defaults to the systems the composition
      # declares. For a composition that declares none, the flake
      # evaluates and has no per-system outputs.
      "test: a flake whose composition declares no system has no per-system outputs" = {
        expr =
          let
            outputs =
              (caisson.mkLib { dependencies = mockDependencies; }).caisson.flake-parts.mkTopConfiguration
                {
                  configModule = {
                    perSystem =
                      { ... }:
                      {
                        packages.probe = throw "evaluated with no system";
                      };
                    flake.reached = true;
                  };
                  moduleImports = _lib: [ ];
                };
          in
          {
            inherit (outputs) reached;
            packages = outputs.packages or { };
          };
        expected = {
          reached = true;
          packages = { };
        };
      };

      "test: the WithEcosystemArgs variant evaluates the same call with nothing merged" = {
        expr =
          (registeringLib.caisson-core.finalizeTop (
            registeringLib.caisson.structural.mkConfigurationWithEcosystemArgs {
              configModule = { };
              ecosystemArgs = { };
            }
          )).value.config.whichEntry;
        expected = "from-the-default";
      };
    };

  # The integration constructors: an owner declares a class and its
  # entry points; an alt declares the owner and its entry points.
  # An entry point is a pattern function, so its signature is what Nix
  # matches the call against.
  integrations =
    let
      declaringLib = caisson.mkLib {
        dependencies = mockDependencies;
        libOverlays = _lib: {
          # An owner whose pattern requires nothing.
          probe = mkLibOverlay (
            { ... }:
            {
              overlay =
                final: prev:
                let
                  evaluation = final.caisson.integrations.mkEvaluation {
                    compose = args: {
                      ecosystemArgs = {
                        modules = (args.moduleImports or (_lib: [ ])) final;
                        tag = args.tag or "none";
                      };
                    };
                    evaluate = _composed: callArgs: callArgs;
                  };
                  integration = final.caisson.integrations.mkIntegration {
                    name = "probe";
                    class = "probe";
                    mkConfiguration =
                      {
                        configModule ? null,
                        moduleImports ? null,
                        tag ? null,
                      }@args:
                      evaluation args;
                    mkConfigurationWithEcosystemArgs =
                      {
                        configModule ? null,
                        moduleImports ? null,
                        tag ? null,
                        ecosystemArgs ? null,
                      }@args:
                      evaluation args;
                    extra = {
                      marker = true;
                    };
                  };
                in
                {
                  caisson = (prev.caisson or { }) // {
                    probe = integration.namespace;
                  };
                };
            }
          );
          probe-alt = mkLibOverlay (
            { ... }:
            {
              overlay =
                final: prev:
                let
                  evaluation = final.caisson.integrations.mkEvaluation {
                    compose = _args: {
                      ecosystemArgs = {
                        alt = true;
                      };
                    };
                    evaluate = _composed: callArgs: callArgs;
                  };
                in
                {
                  caisson = (prev.caisson or { }) // {
                    probe-alt = final.caisson.integrations.mkAltIntegration {
                      name = "probe-alt";
                      over = final.caisson.probe;
                      mkConfiguration =
                        {
                          configModule ? null,
                        }@args:
                        evaluation args;
                      mkConfigurationWithEcosystemArgs =
                        {
                          configModule ? null,
                          ecosystemArgs ? null,
                        }@args:
                        evaluation args;
                    };
                  };
                };
            }
          );
          # An owner whose pattern requires two arguments, those its
          # composition destructures without a default, and an alt over
          # it that requires one.
          probe-strict = mkLibOverlay (
            { ... }:
            {
              overlay =
                final: prev:
                let
                  evaluation = final.caisson.integrations.mkEvaluation {
                    compose =
                      {
                        pkgSets,
                        configModule,
                        ...
                      }:
                      {
                        ecosystemArgs = {
                          inherit pkgSets configModule;
                        };
                      };
                    evaluate = _composed: callArgs: callArgs;
                  };
                  integration = final.caisson.integrations.mkIntegration {
                    name = "probe-strict";
                    class = "probeStrict";
                    mkConfiguration =
                      {
                        configModule,
                        pkgSets,
                        tag ? null,
                      }@args:
                      evaluation args;
                    mkConfigurationWithEcosystemArgs =
                      {
                        configModule,
                        pkgSets,
                        tag ? null,
                        ecosystemArgs ? null,
                      }@args:
                      evaluation args;
                  };
                in
                {
                  caisson = (prev.caisson or { }) // {
                    probe-strict = integration.namespace;
                  };
                };
            }
          );
          probe-strict-alt = mkLibOverlay (
            { ... }:
            {
              overlay =
                final: prev:
                let
                  evaluation = final.caisson.integrations.mkEvaluation {
                    compose = args: {
                      ecosystemArgs = {
                        inherit (args) configModule;
                      };
                    };
                    evaluate = _composed: callArgs: callArgs;
                  };
                in
                {
                  caisson = (prev.caisson or { }) // {
                    probe-strict-alt = final.caisson.integrations.mkAltIntegration {
                      name = "probe-strict-alt";
                      over = final.caisson.probe-strict;
                      mkConfiguration = { configModule }@args: evaluation args;
                      mkConfigurationWithEcosystemArgs =
                        {
                          configModule,
                          ecosystemArgs ? null,
                        }@args:
                        evaluation args;
                    };
                  };
                };
            }
          );
          # An owner and an alt whose compositions throw the moment
          # they are forced, so the error of a refused call shows
          # whether the pattern or the composition fired. The
          # evaluator returns the composition itself, so forcing the
          # result forces the composition through no other route:
          # a merge of the call's arguments forces its operands in
          # an order the Nix version decides.
          probe-forcing = mkLibOverlay (
            { ... }:
            {
              overlay =
                final: prev:
                let
                  evaluation = final.caisson.integrations.mkEvaluation {
                    compose = _args: throw "compose was forced";
                    evaluate = composed: _callArgs: composed;
                  };
                  integration = final.caisson.integrations.mkIntegration {
                    name = "probe-forcing";
                    class = "probeForcing";
                    mkConfiguration = { configModule }@args: evaluation args;
                    mkConfigurationWithEcosystemArgs =
                      {
                        configModule,
                        ecosystemArgs ? null,
                      }@args:
                      evaluation args;
                  };
                in
                {
                  caisson = (prev.caisson or { }) // {
                    probe-forcing = integration.namespace;
                  };
                };
            }
          );
          probe-forcing-alt = mkLibOverlay (
            { ... }:
            {
              overlay =
                final: prev:
                let
                  evaluation = final.caisson.integrations.mkEvaluation {
                    compose = _args: throw "compose was forced";
                    evaluate = composed: _callArgs: composed;
                  };
                in
                {
                  caisson = (prev.caisson or { }) // {
                    probe-forcing-alt = final.caisson.integrations.mkAltIntegration {
                      name = "probe-forcing-alt";
                      over = final.caisson.probe-forcing;
                      mkConfiguration = { configModule }@args: evaluation args;
                      mkConfigurationWithEcosystemArgs =
                        {
                          configModule,
                          ecosystemArgs ? null,
                        }@args:
                        evaluation args;
                    };
                  };
                };
            }
          );
        };
      };

      # A stand-in colmena source with the attributes the
      # integration reads, enough to evaluate a colmena configuration
      # whose module reads its node constructors.
      colmenaStub = {
        lib.makeHive = _: {
          __schema = "v0.5";
        };
        nixosModules = {
          deploymentOptions = { };
          assertionModule = { };
          keyChownModule = { };
          keyServiceModule = { };
        };
      };
    in
    {
      "test: an owner has mkModule and the module of its children" = {
        expr = {
          hasMkModule = builtins.isFunction declaringLib.caisson.probe.mkModule;
          childrenModule = declaringLib.caisson.probe.childrenModule.key;
          marker = declaringLib.caisson.probe.marker;
        };
        expected = {
          hasMkModule = true;
          childrenModule = "caisson-children:probe";
          marker = true;
        };
      };

      "test: the entry points evaluate the composed call and merge ecosystemArgs last" = {
        expr = {
          plain =
            (declaringLib.caisson.probe.mkConfiguration {
              configModule = { };
              tag = "t";
            }).tag;
          open =
            (declaringLib.caisson.probe.mkConfigurationWithEcosystemArgs {
              configModule = { };
              ecosystemArgs.tag = "override";
            }).tag;
        };
        expected = {
          plain = "t";
          open = "override";
        };
      };

      "test: mkEvaluation takes ecosystemArgs = null as omitted" = {
        expr =
          declaringLib.caisson.probe.mkConfigurationWithEcosystemArgs {
            configModule = { };
            tag = "t";
            ecosystemArgs = null;
          } == declaringLib.caisson.probe.mkConfigurationWithEcosystemArgs {
            configModule = { };
            tag = "t";
          };
        expected = true;
      };

      # The pattern of an entry point is its signature: an argument the
      # pattern does not name is Nix's function-argument error,
      # named after the entry point.
      "test: an argument the pattern does not name is refused" = {
        expr = declaringLib.caisson.probe.mkConfiguration {
          configModule = { };
          bogus = 1;
        };
        expectedError = unexpectedArgument "mkConfiguration" "bogus";
      };

      "test: the entry point refuses ecosystemArgs, which the WithEcosystemArgs variant admits" = {
        expr = declaringLib.caisson.probe.mkConfiguration {
          configModule = { };
          ecosystemArgs = { };
        };
        expectedError = unexpectedArgument "mkConfiguration" "ecosystemArgs";
      };

      "test: an alt has entry points and the class and the types of the owner" = {
        expr = {
          names = builtins.attrNames declaringLib.caisson.probe-alt;
          alt = (declaringLib.caisson.probe-alt.mkConfiguration { configModule = { }; }).alt;
        };
        expected = {
          names = [
            "class"
            "mkConfiguration"
            "mkConfigurationWithEcosystemArgs"
            # Its `mkConfiguration` takes `configModule` as optional.
            "mkConfigurations"
            "types"
          ];
          alt = true;
        };
      };

      # The types in an alt's `extra.types` are added to the owner's
      # types, as `mkIntegration` adds its `extra.types`.
      "test: an alt's extra types are added to the owner's types" = {
        expr =
          builtins.attrNames
            (declaringLib.caisson.integrations.mkAltIntegration {
              name = "probe-typed-alt";
              over = declaringLib.caisson.probe;
              mkConfiguration =
                {
                  configModule ? null,
                }:
                { };
              mkConfigurationWithEcosystemArgs =
                {
                  configModule ? null,
                  ecosystemArgs ? null,
                }:
                { };
              extra.types.added = "kept";
            }).types;
        expected = [
          "added"
          "configuration"
          "module"
        ];
      };

      # `over` is the integration that owns the class. A value without
      # `mkModule` is refused with a sentence that names the argument
      # and the alt.
      "test: an alt whose over has no mkModule is refused with the argument" = {
        expr =
          (declaringLib.caisson.integrations.mkAltIntegration {
            name = "probe-bad-alt";
            over = { };
            mkConfiguration = { }: { };
            mkConfigurationWithEcosystemArgs = { }: { };
          }).class;
        expectedError = {
          type = "ThrownError";
          msg = "caisson\\.integrations\\.mkAltIntegration: `over` of the integration `probe-bad-alt` is an attribute set without `mkModule`, and it must be the integration that owns the class, such as `final\\.caisson\\.nixos`\\.";
        };
      };

      "test: an alt whose over is an int is refused with the argument" = {
        expr =
          (declaringLib.caisson.integrations.mkAltIntegration {
            name = "probe-bad-alt";
            over = 1;
            mkConfiguration = { }: { };
            mkConfigurationWithEcosystemArgs = { }: { };
          }).class;
        expectedError = {
          type = "ThrownError";
          msg = "`over` of the integration `probe-bad-alt` is an int, and it must be the integration";
        };
      };

      # A pattern names the arguments the composition destructures
      # without a default, so a missing argument is Nix's function-argument
      # error, named after the entry point, and not an error from
      # inside the composition. Which of two missing arguments Nix
      # names first is for Nix to decide, so the empty call admits
      # either.
      "test: a missing required argument is reported under the entry point" = {
        expr = declaringLib.caisson.probe-strict.mkConfiguration { };
        expectedError = missingArgument "mkConfiguration" "(configModule|pkgSets)";
      };

      "test: a required argument missing beside the others is reported alone" = {
        expr = declaringLib.caisson.probe-strict.mkConfiguration {
          configModule = { };
        };
        expectedError = missingArgument "mkConfiguration" "pkgSets";
      };

      "test: the WithEcosystemArgs variant requires the same arguments" = {
        expr = declaringLib.caisson.probe-strict.mkConfigurationWithEcosystemArgs {
          ecosystemArgs = { };
        };
        expectedError = missingArgument "mkConfigurationWithEcosystemArgs" "(configModule|pkgSets)";
      };

      "test: an alt requires what its pattern names" = {
        expr = declaringLib.caisson.probe-strict-alt.mkConfiguration { };
        expectedError = missingArgument "mkConfiguration" "configModule";
      };

      "test: an integration requiring nothing takes no arguments at all" = {
        expr = (declaringLib.caisson.probe.mkConfiguration { }).tag;
        expected = "none";
      };

      "test: the arguments a pattern names are accepted" = {
        expr =
          (declaringLib.caisson.probe-strict.mkConfiguration {
            pkgSets = { };
            configModule = { };
          }).configModule;
        expected = { };
      };

      # The pattern is matched before the body exists. The probe's
      # composition throws the moment it is forced, so a refused call
      # that forced it would fail with "compose was forced"; the
      # function-argument error is the proof that it did not.
      "test: a missing argument is refused before the composition is forced" = {
        expr = declaringLib.caisson.probe-forcing.mkConfiguration { };
        expectedError = missingArgument "mkConfiguration" "configModule";
      };

      "test: an unknown argument is refused before the composition is forced" = {
        expr = declaringLib.caisson.probe-forcing.mkConfiguration {
          configModule = { };
          bogus = 1;
        };
        expectedError = unexpectedArgument "mkConfiguration" "bogus";
      };

      "test: the WithEcosystemArgs variant refuses before the composition is forced" = {
        expr = declaringLib.caisson.probe-forcing.mkConfigurationWithEcosystemArgs {
          ecosystemArgs = { };
        };
        expectedError = missingArgument "mkConfigurationWithEcosystemArgs" "configModule";
      };

      "test: an alt refuses before the composition is forced" = {
        expr = declaringLib.caisson.probe-forcing-alt.mkConfiguration { };
        expectedError = missingArgument "mkConfiguration" "configModule";
      };

      # The probe throws when composed, so the tests above are about
      # ordering and not about a composition that never runs.
      "test: an accepted call forces the composition" = {
        expr = builtins.deepSeq (declaringLib.caisson.probe-forcing.mkConfiguration {
          configModule = { };
        }) true;
        expectedError = {
          type = "ThrownError";
          msg = "compose was forced";
        };
      };

      # The integrations the parent registers, as this composition
      # composes them: `builtins.functionArgs` reads each pattern back.
      "test: each WithEcosystemArgs variant takes the arguments of its entry point plus ecosystemArgs" = {
        expr = builtins.listToAttrs (
          builtins.map (name: {
            inherit name;
            value =
              builtins.functionArgs lib.caisson.${name}.mkConfigurationWithEcosystemArgs
              == builtins.functionArgs lib.caisson.${name}.mkConfiguration // { ecosystemArgs = true; };
          }) integrationNames
        );
        expected = builtins.listToAttrs (
          builtins.map (name: {
            inherit name;
            value = true;
          }) integrationNames
        );
      };

      # The entry points whose constructor returns a configuration take
      # `configModule` as optional: each finds the configuration
      # registered under the name of the configuration. No entry point
      # takes `pkgSets` or `specialArgs`: a configuration takes its
      # package set from the composition, and special arguments go in
      # `ecosystemArgs` of the `WithEcosystemArgs` variant.
      "test: every entry point takes configModule, optional where it is found by name, and neither pkgSets nor specialArgs" =
        {
          expr = builtins.listToAttrs (
            builtins.map (name: {
              inherit name;
              value =
                let
                  signature = builtins.functionArgs lib.caisson.${name}.mkConfiguration;
                  byName = builtins.elem name [
                    "structural"
                    "caisson-colmena"
                    "caisson-disko"
                    "disko"
                    "flake-parts"
                    "nixos"
                    "nixos-minimal"
                    "nixos-test"
                    "nix-unit"
                    "nix-darwin"
                    "hjem"
                    "home-manager"
                    "home-manager-minimal"
                    "terranix"
                    "system-manager"
                    "caisson-facter"
                    "caisson-microvm"
                    "microvm"
                    "caisson-nixops4-composite"
                    "caisson-nixops4-resource"
                    "treefmt-nix"
                    "nvf"
                    "nixvim"
                    "nemacs"
                    "nix-topology"
                    "kubenix"
                    "nixidy"
                  ];
                  withEcosystemArgs = builtins.functionArgs lib.caisson.${name}.mkConfigurationWithEcosystemArgs;
                in
                signature ? configModule
                && signature.configModule == byName
                && !(signature ? pkgSets)
                && !(signature ? specialArgs)
                && !(withEcosystemArgs ? pkgSets)
                && !(withEcosystemArgs ? specialArgs);
            }) integrationNames
          );
          expected = builtins.listToAttrs (
            builtins.map (name: {
              inherit name;
              value = true;
            }) integrationNames
          );
        };

      # Each entry point takes the caisson-shaped arguments its
      # integration needs: an integration that resolves no ecosystem
      # source takes no `ecosystemSrc`, colmena takes its hive in place
      # of `configModule`, and a package config takes no `defaultPkgs`.
      "test: each entry point takes the caisson-shaped arguments but the documented exceptions" = {
        expr =
          let
            names = integrationNames ++ [
              "nixpkgs"
              "colmena"
              "nixops4"
            ];
            shaped = [
              "configModule"
              "defaultPkgs"
              "ecosystemSrc"
              "extraModuleImports"
              "moduleImports"
            ];
          in
          builtins.listToAttrs (
            builtins.map (name: {
              inherit name;
              value = builtins.filter (
                argument: builtins.functionArgs lib.caisson.${name}.mkConfiguration ? ${argument}
              ) shaped;
            }) names
          );
        expected =
          let
            names = integrationNames ++ [
              "nixpkgs"
              "colmena"
              "nixops4"
            ];
            shaped = [
              "configModule"
              "defaultPkgs"
              "ecosystemSrc"
              "extraModuleImports"
              "moduleImports"
            ];
            without = absent: builtins.filter (argument: !(builtins.elem argument absent)) shaped;
            exceptions = {
              structural = [ "ecosystemSrc" ];
              nemacs = [ "ecosystemSrc" ];
              caisson-facter = [ "ecosystemSrc" ];
              nix-unit = [ "ecosystemSrc" ];
              colmena = [ "configModule" ];
              nixpkgs = [ "defaultPkgs" ];
            };
          in
          builtins.listToAttrs (
            builtins.map (name: {
              inherit name;
              value = without (exceptions.${name} or [ ]);
            }) names
          );
      };

      "test: mkConfigurationFull takes the arguments of nixos.mkConfiguration" = {
        expr = builtins.functionArgs lib.caisson.nixos.mkConfigurationFull;
        expected = builtins.functionArgs lib.caisson.nixos.mkConfiguration;
      };

      # A colmena configuration with the attribute name `colmenaHive`
      # fills the `colmenaHive` output of the top configuration that declares
      # it. That output has a single value: the hive, with the `meta` of
      # the colmena configuration. The hive has no nodes when the colmena
      # configuration declares no NixOS configuration.
      "test: a colmena configuration declared as colmenaHive fills colmenaHive with its hive" = {
        expr =
          let
            hive =
              (lib.caisson.structural.mkTopConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                      ecosystemSrc = _dependencies: colmenaStub;
                      configModule.meta.description = "probe";
                    };
                  };
              }).colmenaHive;
          in
          {
            inherit (hive) __schema nodes;
            inherit (hive.metaConfig) description;
          };
        expected = {
          __schema = "v0.5";
          nodes = { };
          description = "probe";
        };
      };

      # A colmena configuration declared as `homelab` is published as
      # `configurations.caisson-colmena.homelab`, and `colmenaHive`
      # holds its hive too. The export record entry for `colmenaHive`
      # names the path it is derived from.
      "test: a colmena configuration declared as homelab fills colmenaHive" = {
        expr =
          let
            top = lib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.caisson-colmena.homelab = lib.caisson.caisson-colmena.mkConfiguration {
                    ecosystemSrc = _dependencies: colmenaStub;
                    configModule.meta.description = "homelab";
                  };
                };
            };
          in
          {
            names = builtins.attrNames top.configurations.caisson-colmena;
            inherit (top.colmenaHive.metaConfig) description;
            published = top.configurations.caisson-colmena.homelab.metaConfig.description;
            inherit (top.caisson.manifest.exportRecord.colmenaHive) derivedFrom;
          };
        expected = {
          names = [ "homelab" ];
          description = "homelab";
          published = "homelab";
          derivedFrom = [
            "configurations"
            "caisson-colmena"
            "homelab"
          ];
        };
      };

      # The pattern reads the argument names alone: a value the
      # composition never reads is never forced, whatever it holds.
      "test: the pattern forces the argument names alone" = {
        expr =
          (declaringLib.caisson.probe.mkConfiguration {
            configModule = throw "the value was forced";
            tag = "t";
          }).tag;
        expected = "t";
      };
    };

  # The evaluators of the `homeManager` class: home-manager
  # imports its whole module tree or the necessary modules alone, and
  # that is a choice of how to evaluate, so each way is an entry
  # point. `lib.caisson.home-manager` owns the class and evaluates it
  # with the whole module tree; `lib.caisson.home-manager-minimal` is an alt
  # over it, evaluating the same class with the necessary modules.
  # Both run over the composition the owner publishes, so the two
  # cannot express different profiles from the same arguments.
  #
  # The ecosystem source is a stand-in source tree with the files the
  # integrations read, `modules/lib` (the function composed as the
  # `hm` entry) and `modules/modules.nix` (the module list), each with
  # the signature of the file it stands in for, and
  # `modules/programs.nix` standing for the modules the minimal list
  # drops.
  homeManagerMinimal =
    let
      hmStub = ./home-manager-stub;
      mkCompositionWith =
        sets:
        caisson.mkLib {
          dependencies = mockDependencies // {
            inherit hmStub;
          };
          defaultEcosystemSrc = dependencies: { home-manager = dependencies.hmStub; };
          # A home-manager configuration takes its system and its
          # package set from the composition.
          systems = [ "x86_64-linux" ];
          pkgSets = stubPkgSets sets;
          libOverlays = _lib: {
            home-manager = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/home-manager");
            home-manager-minimal = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/home-manager-minimal");
          };
        };
      myLib = mkCompositionWith { default = { }; };
      # The arguments both entry points take, so the module list is
      # the sole difference between the evaluation results.
      commonArgs = {
        configModule = { };
        check = false;
      };
      whole = myLib.caisson.home-manager.mkTopConfiguration commonArgs;
      necessary = myLib.caisson.home-manager-minimal.mkTopConfiguration commonArgs;
      topOf = declared: myLib.caisson.integrations.topValue (myLib.caisson-core.finalizeTop declared);
    in
    {
      # The alt exists and evaluates the class the other way. The
      # module list home-manager imports is what `minimal` selects, so
      # that is where the entry points part.
      "test: the alt evaluates the class with the necessary modules alone" = {
        expr = {
          owner = {
            inherit (whole.config.stub) minimal moduleList;
          };
          alt = {
            inherit (necessary.config.stub) minimal moduleList;
          };
        };
        expected = {
          owner = {
            minimal = false;
            moduleList = "whole-tree";
          };
          alt = {
            minimal = true;
            moduleList = "necessary";
          };
        };
      };

      # What the difference costs the configuration: an option the
      # dropped modules declare is there under the owner and absent
      # under the alt.
      "test: an option of the dropped modules is absent from the alt" = {
        expr = {
          owner = whole.options ? programs && whole.options.programs ? stub;
          alt = necessary.options.programs ? stub;
        };
        expected = {
          owner = true;
          alt = false;
        };
      };

      # A minimal configuration imports what it uses from
      # `modulesPath`, the special argument the alt supplies.
      "test: the alt supplies modulesPath so a configuration imports for itself" = {
        expr =
          (myLib.caisson.home-manager-minimal.mkTopConfiguration (
            commonArgs
            // {
              configModule =
                { modulesPath, ... }:
                {
                  imports = [ "${modulesPath}/programs.nix" ];
                  programs.stub.enable = true;
                };
            }
          )).config.programs.stub.enable;
        expected = true;
      };

      # The alt has constructors only, beside the class and the types of
      # the owner: the registration form of the class and its
      # composition belong to the integration that owns the class.
      "test: the alt has entry points and the class and the types of the owner" = {
        expr = builtins.attrNames myLib.caisson.home-manager-minimal;
        expected = [
          "class"
          "mkConfiguration"
          "mkConfigurationWithEcosystemArgs"
          "mkConfigurations"
          "mkTopConfiguration"
          "types"
        ];
      };

      # The alt finds its module under `configs/home-manager-minimal/<name>`,
      # so its `mkConfigurations` declares a configuration for each
      # configuration registered there, evaluated by the alt with the
      # module registered under its name. Declared in a top configuration,
      # each is a home-manager configuration, published in
      # `configurations.home-manager` and in `homeConfigurations`,
      # which is derived from it.
      "test: mkConfigurations of the alt declares the configurations registered for the alt" = {
        expr =
          let
            registeringLib = caisson.mkLib {
              dependencies = mockDependencies // {
                inherit hmStub;
              };
              # The name of a top configuration, which `alice` is finalized as.
              name = "alice";
              defaultEcosystemSrc = dependencies: { home-manager = dependencies.hmStub; };
              systems = [ "x86_64-linux" ];
              pkgSets = stubPkgSets { default = { }; };
              libOverlays = _lib: {
                home-manager = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/home-manager");
                home-manager-minimal = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/home-manager-minimal");
              };
              configs = callbackLib: {
                home-manager.whole = callbackLib.caisson.home-manager.mkModule { };
                home-manager-minimal.alice = callbackLib.caisson.home-manager.mkModule (
                  { ... }:
                  { lib, ... }:
                  {
                    options.registeredAs = lib.mkOption { type = lib.types.str; };
                    config.registeredAs = "home-manager-minimal";
                  }
                );
              };
            };
            declared = registeringLib.caisson.home-manager-minimal.mkConfigurations { check = false; };
            alice = (registeringLib.caisson-core.finalizeTop declared.alice).x86_64-linux;
            top = registeringLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.home-manager = lib.caisson.home-manager-minimal.mkConfigurations {
                    check = false;
                  };
                };
            };
          in
          {
            names = builtins.attrNames declared;
            type = alice.type;
            inherit (alice.value.config) registeredAs;
            inherit (alice.value.config.stub) minimal;
            published = {
              configurations = builtins.attrNames top.configurations.home-manager;
              homeConfigurations = builtins.attrNames top.homeConfigurations;
              inherit (top.homeConfigurations.alice.config) registeredAs;
              inherit (top.caisson.manifest.exportRecord.homeConfigurations.alice) derivedFrom;
            };
          };
        expected = {
          names = [ "alice" ];
          type = "home-manager";
          registeredAs = "home-manager-minimal";
          minimal = true;
          published = {
            configurations = [ "alice" ];
            homeConfigurations = [ "alice" ];
            registeredAs = "home-manager-minimal";
            derivedFrom = [
              "configurations"
              "home-manager"
              "alice"
            ];
          };
        };
      };

      # The alt takes the arguments of the integration that owns the
      # class, and what it returns is a configuration of that
      # integration: a home-manager configuration, published where
      # home-manager configurations are.
      "test: the alt takes the arguments of the owner and returns a home-manager configuration" = {
        expr = {
          sameArguments =
            builtins.functionArgs myLib.caisson.home-manager-minimal.mkConfiguration
            == builtins.functionArgs myLib.caisson.home-manager.mkConfiguration;
          type =
            (myLib.caisson-core.finalizeTop (myLib.caisson.home-manager-minimal.mkConfiguration commonArgs))
            .x86_64-linux.type;
        };
        expected = {
          sameArguments = true;
          type = "home-manager";
        };
      };

      # `minimal` is not an argument of either entry point: it names
      # the way of evaluating, and each entry point evaluates its way.
      "test: the owner refuses minimal" = {
        expr = myLib.caisson.home-manager.mkConfiguration (commonArgs // { minimal = true; });
        expectedError = unexpectedArgument "mkConfiguration" "minimal";
      };

      "test: the alt refuses minimal" = {
        expr = myLib.caisson.home-manager-minimal.mkConfiguration (commonArgs // { minimal = false; });
        expectedError = unexpectedArgument "mkConfiguration" "minimal";
      };

      # The `WithEcosystemArgs` variant of the alt passes its arguments
      # to the full surface of the evaluator, so the module list can
      # still be replaced outright.
      "test: the WithEcosystemArgs variant of the alt merges ecosystemArgs last" = {
        expr =
          (topOf (
            myLib.caisson.home-manager-minimal.mkConfigurationWithEcosystemArgs (
              commonArgs // { ecosystemArgs.minimal = false; }
            )
          )).config.stub.moduleList;
        expected = "whole-tree";
      };

      # Both entry points use the same composition, so an argument of
      # the class is passed to the alt unchanged.
      "test: the alt composes through the integration that owns the class" = {
        expr =
          (topOf (
            myLib.caisson.home-manager-minimal.mkConfigurationWithEcosystemArgs (
              commonArgs
              // {
                ecosystemArgs.extraSpecialArgs.marker = "from-extraSpecialArgs";
                configModule =
                  { marker, ... }:
                  {
                    news.display = marker;
                  };
              }
            )
          )).config.news.display;
        expected = "from-extraSpecialArgs";
      };

      # The composition reports a package set it cannot find against
      # the integration whose constructor was called. Here nothing
      # selects, and the composition declares no set named `default`.
      # The package set is read back from the evaluation result, which
      # is where it is selected.
      "test: a missing default package set is reported against the alt" = {
        expr =
          builtins.seq
            ((mkCompositionWith { stable = { }; }).caisson.home-manager-minimal.mkTopConfiguration commonArgs)
            .pkgs
            true;
        expectedError = {
          type = "ThrownError";
          msg = "[^.]caisson\\.home-manager-minimal: this home-manager configuration for x86_64-linux runs on the package set named `default`";
        };
      };
    };

  # An integration's namespace under `lib.caisson`.
  integrationNamespace = {

    # An integration's overlay merges its namespace over what an
    # earlier overlay put there, so an attribute that a lib overlay
    # selected before it adds to `lib.caisson.nixos` stays beside the
    # functions the integration's overlay writes.
    "test: an earlier overlay's attributes in lib.caisson.nixos stay" = {
      expr =
        let
          composed = lib.caisson-core.mkLib {
            dependencies = mockDependencies // {
              nixosStub = ./nixos-stub;
            };
            name = "namespaces";
            defaultEcosystemSrc = dependencies: {
              nixpkgs = dependencies.nixosStub;
              nixos = dependencies.nixosStub;
            };
            systems = [ "x86_64-linux" ];
            pkgSets = stubPkgSets { default = { }; };
            libOverlays = _lib: {
              nixos = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixos");
              extra = mkLibOverlay (
                { ... }:
                {
                  overlay = _final: prev: {
                    caisson = (prev.caisson or { }) // {
                      nixos = (prev.caisson.nixos or { }) // {
                        extra = "kept";
                      };
                    };
                  };
                }
              );
            };
            libOverlayImports =
              coreLib:
              let
                registered = coreLib.caisson-core.libManifest.libOverlays;
              in
              [
                registered.extra
                registered.nixos
              ];
          };
        in
        {
          nixos = composed.caisson.nixos.extra or null;
          mkConfiguration = composed.caisson.nixos ? mkConfiguration;
        };
      expected = {
        nixos = "kept";
        mkConfiguration = true;
      };
    };
  };

  # An integration that a project adds to `lib.caisson` from its
  # library overlay, in the way `mkIntegration` documents. A library
  # that lists the project composes the overlay, and every configuration
  # evaluated over that library has the option
  # `caisson.children.greeter` from the core module of caisson,
  # with no module of the project that imports `childrenModule`.
  # A configuration of the integration holds the options of caisson
  # from `frameworkModules`, though caisson registers no `core` for its
  # class.
  outsideIntegration =
    let
      # The library overlay of the project, which sets
      # `lib.caisson.greeter`.
      greeterOverlay = mkLibOverlay (
        { ... }:
        {
          overlay =
            final: prev:
            let
              configuration =
                args:
                final.caisson.integrations.mkModuleConfiguration {
                  type = "greeter";
                  evaluate =
                    { lib, manifest }:
                    let
                      # caisson registers no `core` for the class
                      # `greeter`, so the framework modules are the
                      # options of caisson and its checks.
                      modules =
                        lib.caisson.integrations.frameworkModules "greeter" (lib.caisson.modules.greeter or { })
                        ++ [
                          {
                            options.greeting = lib.mkOption { type = lib.types.str; };
                          }
                          args.configModule
                        ];
                      # The special arguments, joined by those of
                      # `ecosystemArgs.specialArgs`, and the module that
                      # refuses the configuration where they name `lib`.
                      special = lib.caisson.integrations.ecosystemSpecialArgsOf {
                        context = "caisson.greeter";
                      } { inherit lib; } args;
                      deferred = lib.caisson.integrations.deferOptionCheck manifest (
                        lib.evalModules (
                          {
                            specialArgs = special.value;
                            modules = modules ++ special.modules;
                          }
                          // lib.caisson.integrations.ecosystemArgsBeside { } args
                        )
                      );
                    in
                    {
                      inherit (deferred)
                        value
                        config
                        options
                        graph
                        ;
                      inherit modules;
                    };
                };
              integration = final.caisson.integrations.mkIntegration {
                name = "greeter";
                class = "greeter";
                mkConfiguration = { configModule }@args: configuration args;
                mkConfigurationWithEcosystemArgs =
                  {
                    configModule,
                    ecosystemArgs ? null,
                  }@args:
                  configuration args;
              };
            in
            {
              caisson = (prev.caisson or { }) // {
                greeter = integration.namespace;
              };
            };
        }
      );
      # A project that is not a top configuration is selected as the attribute
      # set of the entries it exports.
      listingLib = caisson.mkLib {
        dependencies = mockDependencies;
        projects = _dependencies: {
          greeter-project = {
            libOverlays.default = greeterOverlay;
          };
        };
      };
      top = listingLib.caisson.structural.mkTopConfiguration {
        moduleImports = _modules: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.greeter.hello = lib.caisson.greeter.mkConfiguration {
              configModule.greeting = "hello from greeter-project";
            };
          };
      };
    in
    {
      "test: an integration added by a listed project has its configurations option" = {
        expr = {
          integrations = builtins.filter (name: name == "greeter" || name == "structural") (
            listingLib.caisson.integrations.integrationsOfLib listingLib
          );
          greeting = top.caisson.manifest.children.greeter.hello.value.config.greeting;
        };
        expected = {
          integrations = [
            "greeter"
            "structural"
          ];
          greeting = "hello from greeter-project";
        };
      };

      # caisson's core module declares the options of `childrenModule`
      # for the integration of the project, so importing
      # `childrenModule` into a caisson evaluation declares them a
      # second time.
      "test: importing the childrenModule of an integration added by a listed project declares its options twice" =
        {
          expr =
            builtins.attrNames
              (listingLib.caisson.structural.mkTopConfiguration {
                moduleImports = _modules: [ ];
                configModule =
                  { lib, ... }:
                  {
                    imports = [ lib.caisson.greeter.childrenModule ];
                    caisson.children.greeter = { };
                  };
              }).checks;
          expectedError = {
            type = "ThrownError";
            msg = "The option `caisson\\.children\\.greeter' in .* is already declared in";
          };
        };

      # The `WithEcosystemArgs` variant of the integration hands the
      # special arguments of its `ecosystemArgs` to the modules, as an
      # integration written from `lib.caisson.integrations` does.
      "test: an integration from a project hands its ecosystemArgs special arguments to its modules" = {
        expr =
          (listingLib.caisson.structural.mkTopConfiguration {
            moduleImports = _modules: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.greeter.hello = lib.caisson.greeter.mkConfigurationWithEcosystemArgs {
                  configModule =
                    { greetingArg, ... }:
                    {
                      greeting = greetingArg;
                    };
                  ecosystemArgs.specialArgs.greetingArg = "hello through specialArgs";
                };
              };
          }).caisson.manifest.children.greeter.hello.value.config.greeting;
        expected = "hello through specialArgs";
      };

      # A special argument of its `ecosystemArgs` that names `lib`
      # fails that configuration alone: the configuration beside it
      # evaluates.
      "test: an integration from a project refuses a special argument it supplies in that configuration alone" =
        let
          children =
            (listingLib.caisson.structural.mkTopConfiguration {
              moduleImports = _modules: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.greeter = {
                    hello = lib.caisson.greeter.mkConfiguration {
                      configModule.greeting = "hello";
                    };
                    refused = lib.caisson.greeter.mkConfigurationWithEcosystemArgs {
                      configModule.greeting = "refused";
                      ecosystemArgs.specialArgs.lib = lib;
                    };
                  };
                };
            }).caisson.manifest.children.greeter;
        in
        {
          expr =
            assert children.hello.value.config.greeting == "hello";
            children.refused.value.config.greeting;
          expectedError = {
            type = "ThrownError";
            msg = "[^.]caisson\\.greeter: `ecosystemArgs\\.specialArgs` names `lib`, which caisson supplies";
          };
        };

      # The core module of caisson declares
      # `caisson.children.greeter`, as it declares the
      # configurations options of the integrations of caisson. A
      # registry entry that defines the option is held to the rule of
      # the check `registries` for every option under `caisson`: the
      # entry `undeclared` imports no module that declares the option,
      # and the check refuses it with the option and the file that
      # declares it. The entry `declared` imports the core module of
      # caisson for its class, and the check passes. The check
      # evaluates each entry that no configuration selects as well, so
      # each library registers the one entry it reads.
      "test: the check registries holds the configurations option of an integration from a project to the core module" =
        let
          # The core module of caisson for the class `structural`. The
          # library of the entries lists no caisson, so the entries
          # read it from the library of this file.
          structuralCore = lib.caisson.modules.structural.core;
          greeting = lib: {
            caisson.children.greeter.hello = lib.caisson.greeter.mkConfiguration {
              configModule.greeting = "hello from an entry";
            };
          };
          entries = {
            undeclared = { lib, ... }: greeting lib;
            declared =
              { lib, ... }:
              {
                imports = [ structuralCore ];
              }
              // greeting lib;
          };
          # The library that registers the entry `entry` alone.
          entriesLibWith =
            entry:
            caisson.mkLib {
              dependencies = mockDependencies;
              systems = [ "x86_64-linux" ];
              projects = _dependencies: {
                greeter-project = {
                  libOverlays.default = greeterOverlay;
                };
              };
              modules = _lib: {
                structural.${entry} = entries.${entry};
              };
            };
          # The message of the check `registries` of a top configuration whose
          # structural configuration `child` selects the entry.
          messageOf =
            entry:
            ((entriesLibWith entry).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.structural.child = lib.caisson.structural.mkConfiguration {
                    moduleImports = lib: [ lib.caisson.modules.structural.${entry} ];
                    configModule = { };
                  };
                };
            }).caisson.manifest.checks.x86_64-linux.registries.derivation.message;
          # The message of the check `registries` of a top configuration that
          # selects no entry.
          unselectedMessageOf =
            entry:
            ((entriesLibWith entry).caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule = { };
            }).caisson.manifest.checks.x86_64-linux.registries.derivation.message;
        in
        {
          expr = {
            refused = lib.hasInfix "defines `caisson.children.greeter` in <unknown-file>, declared in lib-overlays/integrations/integration.nix" (
              messageOf "undeclared"
            );
            accepted = messageOf "declared";
            refusedAlone =
              lib.hasInfix "`modules.structural.undeclared`" (unselectedMessageOf "undeclared")
              && lib.hasInfix "evaluated alone:\n  defines `caisson.children.greeter` in " (
                unselectedMessageOf "undeclared"
              );
            acceptedAlone = unselectedMessageOf "declared";
          };
          expected = {
            refused = true;
            accepted = "";
            refusedAlone = true;
            acceptedAlone = "";
          };
        };
    };

  # An integration whose `evaluate` leaves out `frameworkModules`, so its
  # configurations have no options under `caisson`. Each use of such a
  # configuration that forces its `config` gives the refusal that names
  # the integration, for a top configuration and for a configuration
  # nested in a structural top configuration.
  noCaissonOptions =
    let
      bareOverlay = mkLibOverlay (
        { ... }:
        {
          overlay =
            final: prev:
            let
              configuration =
                _args:
                final.caisson.integrations.mkModuleConfiguration {
                  type = "bare";
                  evaluate =
                    { lib, manifest }:
                    let
                      modules = [
                        {
                          options.label = lib.mkOption {
                            type = lib.types.str;
                            default = "x";
                          };
                        }
                      ];
                    in
                    {
                      value = lib.evalModules { inherit modules; };
                      inherit modules;
                    };
                };
              integration = final.caisson.integrations.mkIntegration {
                name = "bare";
                class = "bare";
                mkConfiguration = { }@args: configuration args;
                mkConfigurationWithEcosystemArgs =
                  {
                    ecosystemArgs ? null,
                  }@args:
                  configuration args;
                top = manifest: manifest;
              };
            in
            {
              caisson = (prev.caisson or { }) // {
                bare = integration.namespace;
              };
            };
        }
      );
      bareLib = caisson.mkLib {
        dependencies = mockDependencies;
        systems = [ "x86_64-linux" ];
        projects = _dependencies: {
          bare-project = {
            libOverlays.default = bareOverlay;
          };
        };
      };
      top = bareLib.caisson.bare.mkTopConfiguration { };
      refusal = {
        type = "ThrownError";
        msg = "has no options under `caisson`, so caisson has no options to";
      };
    in
    {
      "test: the checks of a top configuration with no caisson options give the refusal" = {
        expr = builtins.attrNames top.checks.x86_64-linux;
        expectedError = refusal;
      };
      "test: the children of a top configuration with no caisson options give the refusal" = {
        expr = builtins.attrNames top.children;
        expectedError = refusal;
      };
      "test: the checks of a nested configuration with no caisson options give the refusal" = {
        expr =
          builtins.attrNames
            (bareLib.caisson.structural.mkTopConfiguration {
              moduleImports = _modules: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.bare.a = lib.caisson.bare.mkConfiguration { };
                };
            }).checks.x86_64-linux;
        expectedError = refusal;
      };
      # The top configuration of a mkLib call with a `name` is named as
      # a top configuration, by that name.
      "test: the refusal names a top configuration with a name as the top configuration" = {
        expr =
          builtins.attrNames
            (
              (caisson.mkLib {
                dependencies = mockDependencies;
                name = "probe";
                systems = [ "x86_64-linux" ];
                projects = _dependencies: {
                  bare-project = {
                    libOverlays.default = bareOverlay;
                  };
                };
              }).caisson.bare.mkTopConfiguration
                { }
            ).checks.x86_64-linux;
        expectedError = {
          type = "ThrownError";
          msg = "caisson: the bare top configuration `probe` has no options under `caisson`";
        };
      };
    };

  # The options that `childrenModuleFor` declares are declared in
  # lib-overlays/integrations/integration.nix, whichever module imports
  # it, so the options reference links that file.
  childrenOptionDeclarations = {
    "test: the children, exported, and exportNote options are declared in integration.nix" = {
      expr =
        let
          options =
            (lib.evalModules {
              modules = [
                {
                  _file = "importer.nix";
                  imports = [ (lib.caisson.integrations.childrenModuleFor [ "nixos" ]) ];
                }
              ];
            }).options.caisson;
        in
        builtins.map
          (
            option:
            builtins.map (
              file: lib.hasSuffix "/lib-overlays/integrations/integration.nix" (toString file)
            ) option.declarations
          )
          [
            options.children.nixos
            options.exported.nixos
            options.exportNote.nixos
          ];
      expected = [
        [ true ]
        [ true ]
        [ true ]
      ];
    };
  };

  # The checks over the root of a top configuration share the names of its
  # default checks. The integration `rooted` declares the default check
  # `probe`, and its upstream mapping gives a check over the root under
  # the name its configuration sets as `rootCheckName`. Its `top`
  # returns the manifests by system, so a test reads the checks of the
  # top configuration from its manifest.
  rootCheckNames =
    let
      pass =
        name:
        builtins.derivation {
          inherit name;
          system = "x86_64-linux";
          builder = "/bin/sh";
          args = [
            "-c"
            "echo pass > $out"
          ];
        };
      rootedOverlay = mkLibOverlay (
        { ... }:
        {
          overlay =
            final: prev:
            let
              configuration =
                args:
                final.caisson.integrations.mkModuleConfiguration {
                  type = "rooted";
                  perSystem = true;
                  exportsTo = {
                    value = _manifest: "rooted";
                    upstream = {
                      attrset = "rooted";
                      single = true;
                      rootChecks =
                        { manifest, ... }:
                        {
                          ${manifest.value.config.rootCheckName} = {
                            derivation = pass "root";
                            category = "eval";
                            description = "the root passes";
                          };
                        };
                    };
                  };
                  checks = _: {
                    probe = {
                      derivation = pass "probe";
                      category = "eval";
                      description = "the probe passes";
                    };
                  };
                  evaluate =
                    { lib, manifest }:
                    let
                      modules =
                        lib.caisson.integrations.frameworkModules "rooted" (lib.caisson.modules.rooted or { })
                        ++ [
                          {
                            options.rootCheckName = lib.mkOption {
                              type = lib.types.str;
                              default = "root";
                            };
                          }
                          args.configModule
                        ];
                      deferred = lib.caisson.integrations.deferOptionCheck manifest (
                        lib.evalModules {
                          specialArgs = { inherit lib; };
                          inherit modules;
                        }
                      );
                    in
                    {
                      inherit (deferred)
                        value
                        config
                        options
                        graph
                        ;
                      inherit modules;
                    };
                };
              integration = final.caisson.integrations.mkIntegration {
                name = "rooted";
                class = "rooted";
                top = evaluations: evaluations;
                mkConfiguration = { configModule }@args: configuration args;
                mkConfigurationWithEcosystemArgs =
                  {
                    configModule,
                    ecosystemArgs ? null,
                  }@args:
                  configuration args;
              };
            in
            {
              caisson = (prev.caisson or { }) // {
                rooted = integration.namespace;
              };
            };
        }
      );
      rootedLib = caisson.mkLib {
        dependencies = mockDependencies;
        root = {
          outPath = ./.;
        };
        systems = [ "x86_64-linux" ];
        projects = _dependencies: {
          rooted-project = {
            libOverlays.default = rootedOverlay;
          };
        };
      };
      # The names of the checks of a rooted top configuration that holds a
      # rooted configuration whose check over the root is named
      # `rootCheckName`.
      checkNamesWith =
        rootCheckName:
        builtins.attrNames
          (rootedLib.caisson.rooted.mkTopConfiguration {
            configModule =
              { lib, ... }:
              {
                caisson.children.rooted.child = lib.caisson.rooted.mkConfiguration {
                  configModule = { inherit rootCheckName; };
                };
              };
          }).x86_64-linux.checks.x86_64-linux;
    in
    {
      "test: a check over the root beside the default checks of the top configuration keeps its name" = {
        expr = checkNamesWith "root";
        expected = [
          "probe"
          "registries"
          "root"
        ];
      };

      "test: a check over the root named registries is refused, naming both sources" = {
        expr = checkNamesWith "registries";
        expectedError = {
          type = "ThrownError";
          msg = "the check `registries` of .* for x86_64-linux is declared[[:space:]]+twice: as the check that every top configuration carries, declared at .*[[:space:]]+and as a check over the root of the top configuration \\(`rootChecksOf`\\), declared at";
        };
      };

      "test: a check over the root named as a default check of the top configuration is refused, naming both sources" =
        {
          expr = checkNamesWith "probe";
          expectedError = {
            type = "ThrownError";
            msg = "the check `probe` of .* for x86_64-linux is declared[[:space:]]+twice: as a check over the root of the top configuration \\(`rootChecksOf`\\), declared at .*[[:space:]]+and as a default check of the rooted integration, declared at";
          };
        };
    };

  # The helpers of `lib.caisson.integrations` that read registries,
  # modules, manifests, and exported entries.
  integrationHelpers =
    let
      inherit (lib.caisson) integrations;
      segment = type: name: { inherit type name; };
      manifestOf = type: children: {
        _type = "caisson-manifest";
        inherit type children;
      };
      # A library that lists the projects `caisson`, `a`, and `listed`,
      # which export no modules.
      listingLib = caisson.mkLib {
        dependencies = mockDependencies;
        projects = _dependencies: {
          caisson.modules = { };
          a.modules = { };
          listed.modules = { };
        };
      };
      # A library that lists the project `p`. `p` exports a structural
      # module and a package overlay as `default`. It also exports, as
      # `u/default`, the `default` of a project `u` that `p` lists.
      # Each records its key in `picked`. The library holds them as
      # `p/default` and `p/u/default`. Its package config `probe` is
      # built from the stub nixpkgs source.
      reExportingLib =
        let
          picks = label: { config.picked = [ label ]; };
          overlay = label: {
            overlay = _final: prev: { picked = (prev.picked or [ ]) ++ [ label ]; };
          };
        in
        caisson.mkLib {
          dependencies = mockDependencies // {
            nixpkgs = ./nixpkgs-stub;
          };
          systems = [ "x86_64-linux" ];
          projects = _dependencies: {
            p = {
              modules.structural = {
                default =
                  { lib, ... }:
                  {
                    options.picked = lib.mkOption {
                      type = lib.types.listOf lib.types.str;
                      default = [ ];
                    };
                    config.picked = [ "p/default" ];
                  };
                "u/default" = picks "p/u/default";
              };
              pkgOverlays = {
                default = overlay "p/default";
                "u/default" = overlay "p/u/default";
              };
            };
          };
          libOverlays = _lib: {
            nixpkgs = mkLibOverlay (inputs.parent.outPath + "/lib-overlays/nixpkgs");
          };
          pkgSets = lib: { probe = lib.caisson.nixpkgs.mkConfiguration { configModule = { }; }; };
        };
    in
    {
      # A registry name names an entry when it is the entry's name, or
      # that name under a project the library lists. In a library that
      # lists `caisson` and `a`, `a/b/core` does not name `core`: it is
      # an entry that `a` re-exports from a project it lists.
      "test: named matches the entry and a listed project's entry" = {
        expr = builtins.map (listingLib.caisson.integrations.named "core") [
          "core"
          "caisson/core"
          "a/b/core"
          "hardcore"
          "core/extra"
          "unlisted/core"
        ];
        expected = [
          true
          true
          false
          false
          false
          false
        ];
      };

      # `select` returns the entries whose names name the leaf, in the
      # order of their names, as `coreModules` does for `core`.
      "test: select returns the entries a leaf names" = {
        expr =
          let
            inherit (listingLib.caisson) integrations;
            registry = {
              core = "local core";
              "listed/core" = "listed core";
              "listed/other/core" = "re-exported core";
              hardcore = "another entry";
              default = "local default";
            };
          in
          {
            core = integrations.select "core" registry;
            default = integrations.select "default" registry;
            coreModules = integrations.coreModules registry;
          };
        expected = {
          core = [
            "local core"
            "listed core"
          ];
          default = [ "local default" ];
          coreModules = [
            "local core"
            "listed core"
          ];
        };
      };

      # The default selection of a configuration holds the `default`
      # module of a listed project `p`, and not the module that `p`
      # re-exports from a project it lists, `p/u/default`. The default
      # selection of lib overlays likewise holds `p/default` alone.
      "test: the default module selection leaves out a default that a listed project re-exports" = {
        expr =
          let
            top = reExportingLib.caisson-core.finalizeTop (
              reExportingLib.caisson.structural.mkConfiguration { configModule = { }; }
            );
          in
          {
            picked = top.value.config.picked;
            default = builtins.map (entry: entry.key) top.value.config.caisson.manifest.moduleImports.default;
          };
        expected = {
          picked = [ "p/default" ];
          default = [ "modules.structural.p/default" ];
        };
      };

      # By default, the package sets of a package config apply the
      # `default` package overlay of a listed project `p`, and not the
      # package overlay that `p` re-exports from a project it lists,
      # `p/u/default`.
      "test: the default package overlay selection leaves out a default that a listed project re-exports" =
        {
          expr = reExportingLib.caisson-core.libManifest.pkgSets.probe.pkgOverlays;
          expected = [ "p/default" ];
        };

      # A module states its class by `_class` or by the key of the
      # registry it was read from. A module of the class generic, a
      # function, and a module with no key state none.
      "test: classOfModule reads the class a module states" = {
        expr = {
          declared = integrations.classOfModule { _class = "nixos"; };
          registered = integrations.classOfModule { key = "modules.homeManager.shell@project"; };
          wrapped = integrations.classOfModule { key = "registered.modules.darwin.base@project"; };
          generic = integrations.classOfModule { key = "modules.generic.shared@project"; };
          function = integrations.classOfModule ({ ... }: { });
          plain = integrations.classOfModule { };
        };
        expected = {
          declared = "nixos";
          registered = "homeManager";
          wrapped = "darwin";
          generic = null;
          function = null;
          plain = null;
        };
      };

      # A name path reads as the address under `children` of the
      # manifests, and the empty path as the top configuration.
      "test: showNamePath writes a name path as an address under children" = {
        expr = {
          top = integrations.showNamePath [ ];
          nested = integrations.showNamePath [
            (segment "structural" "rack")
            (segment "nixos" "nas-1")
          ];
          quoted = integrations.showNamePath [
            (segment "structural" "web.example")
            (segment "nixos" "nas-1")
          ];
        };
        expected = {
          top = "the top configuration";
          nested = "children.structural.rack.children.nixos.nas-1";
          quoted = "children.structural.\"web.example\".children.nixos.nas-1";
        };
      };

      # The exports of a manifest are a list of the one export it
      # records, and an export with `only` applies to the manifests it
      # holds true for. A list recorded as `exportsTo` is refused.
      "test: exportsOf lists the export that applies to a manifest" = {
        expr =
          let
            onlyNixos = {
              upstream.attrset = "onlyNixos";
              only = manifest: manifest.type == "nixos";
            };
            exportsOf =
              manifest: builtins.map (export: export.upstream.attrset) (integrations.exportsOf manifest);
          in
          {
            none = integrations.exportsOf { type = "structural"; };
            one = exportsOf {
              type = "nixos";
              exportsTo = onlyNixos;
            };
            filtered = exportsOf {
              type = "home-manager";
              exportsTo = onlyNixos;
            };
            list =
              (builtins.tryEval (
                integrations.exportsOf {
                  type = "nixos";
                  exportsTo = [ onlyNixos ];
                }
              )).success;
          };
        expected = {
          none = [ ];
          one = [ "onlyNixos" ];
          filtered = [ ];
          list = false;
        };
      };

      # The nodes whose checks a configuration gathers: the
      # configuration, its children, those inside a system, and their
      # children in turn. A package config is left out.
      "test: checkNodesOf walks the nested configurations" = {
        expr = builtins.map (node: integrations.showNamePath node.namePath) (
          integrations.checkNodesOf (
            manifestOf "structural" {
              nixos.laptop = manifestOf "nixos" {
                home-manager.alice = manifestOf "home-manager" { };
              };
              nixpkgs.default = manifestOf "nixpkgs" { };
              system.x86_64-linux.children.nixos.server = manifestOf "nixos" { };
            }
          )
        );
        expected = [
          "the top configuration"
          "children.nixos.laptop"
          "children.nixos.laptop.children.home-manager.alice"
          "children.system.x86_64-linux.children.nixos.server"
        ];
      };

      # A member whose last segment is alone keeps it as its name, and
      # members whose last segments collide gain the segments that tell
      # them apart.
      "test: namedByPath names members by their paths" = {
        expr = builtins.map (item: item.name) (
          integrations.namedByPath [
            { path = [ (segment "nixos" "laptop") ]; }
            {
              path = [
                (segment "structural" "office")
                (segment "nixos" "server")
              ];
            }
            {
              path = [
                (segment "structural" "lab")
                (segment "nixos" "server")
              ];
            }
          ]
        );
        expected = [
          "laptop"
          "office/server"
          "lab/server"
        ];
      };

      # `publicationOf` keys what `of` gives for each entry as
      # `publish` keys the values: in `configurations` by integration
      # and then name, and in the compatibility outputs by output, then
      # by system for an output keyed by system, then by name, where
      # `derive` receives the path in `configurations` and the value
      # there.
      "test: publicationOf keys a value of each entry as publish keys the outputs" = {
        expr =
          let
            entries = [
              {
                integration = "nixos";
                upstream.attrset = "nixosConfigurations";
                path = [ (segment "nixos" "laptop") ];
                value = "laptop value";
              }
              {
                integration = "nixpkgs";
                upstream = {
                  attrset = "packages";
                  bySystem = true;
                };
                system = "x86_64-linux";
                path = [
                  (segment "system" "x86_64-linux")
                  (segment "nixpkgs" "hello")
                ];
                value = "hello value";
              }
            ];
          in
          {
            names = integrations.publicationOf (entry: (builtins.elemAt entry.path 0).name) (
              path: name: "${name} from ${builtins.concatStringsSep "." path}"
            ) entries;
            values = integrations.publish entries;
          };
        expected = {
          names = {
            configurations = {
              nixos.laptop = "laptop";
              nixpkgs.hello = "x86_64-linux";
            };
            nixosConfigurations.laptop = "laptop from configurations.nixos.laptop";
            packages.x86_64-linux.hello = "x86_64-linux from configurations.nixpkgs.hello";
          };
          values = {
            configurations = {
              nixos.laptop = "laptop value";
              nixpkgs.hello = "hello value";
            };
            nixosConfigurations.laptop = "laptop value";
            packages.x86_64-linux.hello = "hello value";
          };
        };
      };

      # A module with `_class` states the class of its `_class`, even
      # where it also carries a key of the registry that names another
      # class.
      "test: classOfModule prefers _class over the class of a key" = {
        expr = {
          registered = integrations.classOfModule {
            _class = "nixos";
            key = "modules.homeManager.shell@project";
          };
          wrapped = integrations.classOfModule {
            _class = "nixos";
            key = "registered.modules.darwin.base@project";
          };
        };
        expected = {
          registered = "nixos";
          wrapped = "nixos";
        };
      };

      # The paths of the nodes start from the top configuration, also where
      # the checks are gathered in a nested configuration, so the
      # first node is written as its address and not as the top
      # configuration.
      "test: checkNodesOf gives paths from the top configuration for a nested configuration" = {
        expr = builtins.map (node: integrations.showNamePath node.namePath) (
          integrations.checkNodesOf (
            manifestOf "nixos" {
              home-manager.alice = manifestOf "home-manager" { };
            }
            // {
              name = "laptop";
              ancestors = [
                { type = "lib"; }
                (manifestOf "structural" { })
              ];
            }
          )
        );
        expected = [
          "children.nixos.laptop"
          "children.nixos.laptop.children.home-manager.alice"
        ];
      };

      # The checks a nested configuration gathers keep the names they
      # would have in a top configuration: the segments of the path above
      # that configuration are dropped.
      "test: checksOf names the checks of a nested configuration as in a top configuration" = {
        expr =
          let
            check = derivation: {
              enable = true;
              category = "build";
              inherit derivation;
              code = [ ];
            };
          in
          integrations.checksOf (
            manifestOf "nixos" {
              nixos.installer = manifestOf "nixos" { } // {
                checks.x86_64-linux.toplevel = check "installer derivation";
              };
            }
            // {
              name = "laptop";
              ancestors = [
                { type = "lib"; }
                (manifestOf "structural" { })
              ];
              checkCategories.build = {
                description = "Builds.";
                volatile = false;
              };
              checks.x86_64-linux.toplevel = check "laptop derivation";
            }
          );
        expected = {
          x86_64-linux = {
            toplevel = "laptop derivation";
            "installer/toplevel" = "installer derivation";
          };
        };
      };

      # The entry of a deferred configuration is not a manifest, and
      # nothing in it is evaluated before its args are given, so the
      # nodes leave it out.
      "test: checkNodesOf leaves out a deferred entry" = {
        expr = builtins.map (node: integrations.showNamePath node.namePath) (
          integrations.checkNodesOf (
            manifestOf "structural" {
              nixos.later = {
                _type = "caisson-deferred";
                type = "nixos";
              };
              nixos.server = manifestOf "nixos" { };
            }
          )
        );
        expected = [
          "the top configuration"
          "children.nixos.server"
        ];
      };

      # A member that appears with the same path more than once gets
      # the same name each time.
      "test: namedByPath gives a repeated path the same name" = {
        expr = builtins.map (item: item.name) (
          integrations.namedByPath [
            {
              path = [
                (segment "structural" "office")
                (segment "nixos" "server")
              ];
            }
            {
              path = [
                (segment "structural" "lab")
                (segment "nixos" "server")
              ];
            }
            {
              path = [
                (segment "structural" "office")
                (segment "nixos" "server")
              ];
            }
          ]
        );
        expected = [
          "office/server"
          "lab/server"
          "office/server"
        ];
      };

      # An output whose upstream mapping says `single` holds the value
      # of its one entry with no name key, under each system for an
      # output keyed by system.
      "test: publicationOf holds the one value of a single output" = {
        expr = integrations.publicationOf (entry: entry.value) (_path: value: value) [
          {
            integration = "flake-parts";
            upstream = {
              attrset = "lib";
              single = true;
            };
            path = [ (segment "flake-parts" "lib") ];
            value = "lib value";
          }
          {
            integration = "treefmt-nix";
            upstream = {
              attrset = "formatter";
              single = true;
              bySystem = true;
            };
            system = "x86_64-linux";
            path = [
              (segment "system" "x86_64-linux")
              (segment "treefmt-nix" "formatter")
            ];
            value = "formatter value";
          }
        ];
        expected = {
          configurations = {
            flake-parts.lib = "lib value";
            treefmt-nix.formatter = "formatter value";
          };
          lib = "lib value";
          formatter.x86_64-linux = "formatter value";
        };
      };

      # An output keyed by system refuses an entry that has no system.
      "test: publicationOf refuses an entry without a system in an output keyed by system" = {
        expr =
          (integrations.publicationOf (entry: entry.value) (_path: value: value) [
            {
              integration = "nixpkgs";
              upstream = {
                attrset = "packages";
                bySystem = true;
              };
              system = "x86_64-linux";
              path = [
                (segment "system" "x86_64-linux")
                (segment "nixpkgs" "hello")
              ];
              value = "hello value";
            }
            {
              integration = "nixpkgs";
              upstream.attrset = "packages";
              path = [ (segment "nixpkgs" "cowsay") ];
              value = "cowsay value";
            }
          ]).packages;
        expectedError = {
          type = "ThrownError";
          msg = "packages: this output is keyed by system, and these configurations";
        };
      };
    };
}
