# SPDX-License-Identifier: MIT
#
# The pinned-world suite: caisson, the repository this file lives in,
# composed with concrete pinned versions of the upstream world
# (nixpkgs, home-manager, colmena, disko, nix-darwin, terranix,
# system-manager, microvm.nix, read from
# eval-data-dirs/flake-pins/dev-dependencies) and exercised end to end.
# Every upstream expectation caisson relies on is held by a probe here,
# so a pin that moves and breaks an expectation fails at evaluation, in
# this suite, rather than in a consumer.
#
# The checks configuration (configs/flake-parts/checks) runs it as the
# `pinned-world` check, so `nix flake check` evaluates the suite at the
# committed pins and a change to caisson is judged against the last
# known good world. The drift workflow advances the pins in the working
# tree, committing nothing, and runs the same check against today's
# upstreams.
#
# `inputs` are the inputs of the checks configuration, with `caisson`
# set to the flake of caisson evaluated from the source of this
# repository. Where eval-data-dirs/flake-pins/dev-dependencies names a
# dependency that the flake.lock of caisson pins as well (caisson-core,
# flake-parts, nixpkgs-lib), `inputs` hold the pin of flake.lock.
# caisson-core is read through the composed library of caisson,
# `inputs.caisson.lib.caisson-core`, the caisson-core that caisson
# pins, and the suite composes no other. `pkgs` is nixpkgs for
# x86_64-linux, which the checks configuration imports for all of its
# tests.
#
# `extraDependencies` are added to the dependencies of the compositions
# of the class probe, and the sources `extraEcosystemSrc` returns
# replace those their `defaultEcosystemSrc` returns, so a result can
# read that world with an ecosystem given a source of the wrong kind
# (`classProbeRoots`).
{
  inputs,
  pkgs,
  extraDependencies ? { },
  extraEcosystemSrc ? _dependencies: { },
}:

let

  core = inputs.caisson.lib.caisson-core;
  inherit (core) compose resolve;

  # caisson's integrations as the keyed entries a registry holds: the
  # overlays caisson exports, registered by mkLib from the `projects`
  # entry `caisson` and read back from the manifest, each keyed
  # `caisson/<name>` and importing the published nixpkgs-lib entry. The suite composes them with
  # caisson-core's `compose` directly, the way mkLib does, so the
  # composition guarantees are probed on the real entries. The
  # `nixpkgs-lib` import of each exported overlay is the entry of the
  # flake that built it, caisson's pin; mkLib replaces every published
  # key with the entry of the flake that calls it, and a direct
  # composition does the same by listing the world's entry, since the
  # last occurrence of a key supplies its value.
  registered =
    (core.mkLib {
      dependencies = { inherit (inputs) nixpkgs-lib; };
      projects = _dependencies: { caisson = inputs.caisson; };
    }).caisson-core.libManifest.libOverlays;

  # The registry names of caisson-core's entries, read from the
  # registry: which entries caisson-core is made of is not something
  # caisson relies on, so the suite does not list them. caisson-core
  # runs this suite against its branches, and a branch that adds
  # or removes an entry must not fail here for that alone.
  coreNames = builtins.filter (name: builtins.match "caisson-core/.*" name != null) (
    builtins.attrNames registered
  );

  composed = compose {
    entries = builtins.map (name: registered.${name}) coreNames ++ [
      registered."caisson/integrations"
      registered."caisson/flake-parts"
      registered."caisson/tooling"
      registered."caisson/nixpkgs"
      registered."caisson/nixos"
      registered."caisson/nixos-minimal"
      registered."caisson/nixos-test"
      registered."caisson/home-manager"
      registered."caisson/hjem"
      registered."caisson/caisson-colmena"
      registered."caisson/colmena"
      registered."caisson/caisson-disko"
      registered."caisson/disko"
      registered."caisson/caisson-facter"
      registered."caisson/caisson-microvm"
      registered."caisson/microvm"
      registered."caisson/caisson-nixops4-composite"
      registered."caisson/caisson-nixops4-resource"
      registered."caisson/nixops4"
      registered."caisson/nix-darwin"
      registered."caisson/terranix"
      registered."caisson/system-manager"
      registered."caisson/treefmt-nix"
      registered."caisson/nvf"
      registered."caisson/nixvim"
      registered."caisson/nemacs"
      registered."caisson/nix-topology"
      registered."caisson/kubenix"
      registered."caisson/nixidy"
      registered."caisson/structural"
      # Last, so its value replaces the pin the overlays import while
      # its position stays where the first import placed it.
      registered."caisson/nixpkgs-lib"
    ];
  };

  # The names caisson adds under `caisson`, beside the names of
  # `caisson-core` that the `framework` overlay mirrors there: the
  # integrations, the pkgs-dependent tooling, the option types, and the
  # framework names that a flake using caisson writes.
  addedCaissonNames = [
    "caisson-colmena"
    "caisson-disko"
    "caisson-facter"
    "caisson-microvm"
    "caisson-nixops4-composite"
    "caisson-nixops4-resource"
    "callConsumerFlake"
    "callFlake"
    "colmena"
    "configs"
    "conventions"
    "dependencies"
    "disko"
    "eval-weight"
    "evalDataDirs"
    "flake-parts"
    "hjem"
    "home-manager"
    "integrations"
    "kubenix"
    "libOverlays"
    "microvm"
    "mkMemoizedDerivationRead"
    "mkVolatileCheck"
    "modules"
    "nemacs"
    "nix-darwin"
    "nix-topology"
    "nixidy"
    "nixops4"
    "nixos"
    "nixos-minimal"
    "nixos-test"
    "nixpkgs"
    "nixvim"
    "nvf"
    "pins"
    "pkgOverlays"
    "realizeInputs"
    "root"
    "roots"
    "sourceDirs"
    "structural"
    "system-manager"
    "terranix"
    "treefmt-nix"
    "types"
  ];

  expectedCoreNames = [
    "compose"
    "coreEntries"
    "defaultDirs"
    "ecosystemSrc"
    "evalManifest"
    "importApply"
    "libManifest"
    "mkEvalDataDir"
    "mkEvalDataDirs"
    "mkExtendedLib"
    "mkLib"
    "mkLibOverlay"
    "mkLibOverlays"
    "mkModule"
    "mkModules"
    "mkPackage"
    "mkPackages"
    "mkShardedPackages"
    "mkSourceDir"
    "mkSourceDirs"
    "pkgsManifest"
    "resolve"
  ];

  # Every name in `expected` is among `actual`. The probes hold caisson
  # to the names it relies on; a name caisson-core adds beside them is
  # not caisson's to refuse, so an addition upstream passes and a removal
  # or rename fails.
  includesAll = expected: actual: builtins.all (name: builtins.elem name actual) expected;

  # nixpkgs for aarch64-darwin, the package set of tests/darwin-system.
  darwinPkgs = import inputs.nixpkgs { system = "aarch64-darwin"; };

  # What a composition declares for the configurations evaluated on
  # it: the system, and a package config whose set for that system is
  # `pkgs`, marked so a configuration can show it runs on this set and
  # not on nixpkgs imported again.
  declaresPkgs = {
    systems = [ "x86_64-linux" ];
    pkgSets = _lib: {
      default =
        { name, parent }:
        {
          _type = "caisson-manifest";
          type = "nixpkgs";
          inherit name parent;
          children.nixpkgs.x86_64-linux = {
            _type = "caisson-manifest";
            type = "nixpkgs";
            name = "x86_64-linux";
            value = pkgs // {
              pinnedWorldProbe = "the set the composition declares";
            };
          };
        };
    };
  };

  # The arguments of the mkLib calls of the `conventions` probes besides
  # those `conventions` gives: nixpkgs as the source of the package
  # sets and the library, for x86_64-linux.
  conventionsLibArgs = {
    dependencies = { inherit (inputs) nixpkgs flake-parts; };
    name = "conventions";
    systems = [ "x86_64-linux" ];
    projects = _dependencies: { caisson = inputs.caisson; };
    defaultEcosystemSrc = dependencies: {
      nixpkgs-lib = dependencies.nixpkgs;
      nixos = dependencies.nixpkgs;
    };
  };

  # What the `conventions` probes compare between two compositions: the
  # names and keys of the modules and configurations the composition
  # registered, by class or integration, the keys and origins of its
  # library and package overlays, and the names of its package configs.
  # The registries hold the entries caisson exports too, which both
  # compositions register from `projects`. The lists name the entries
  # this composition registered from its root.
  conventionsRegistriesOf =
    composed:
    let
      manifest = composed.caisson-core.libManifest;
      own = builtins.filter (name: builtins.match ".*/.*" name == null);
      keysOf =
        entries:
        builtins.map (name: {
          key = entries.${name}.key or null;
          origin = entries.${name}.origin or null;
        }) (own (builtins.attrNames entries));
    in
    {
      modules = builtins.mapAttrs (_: entries: own (builtins.attrNames entries)) (
        builtins.removeAttrs manifest.modules (
          builtins.filter (class: own (builtins.attrNames manifest.modules.${class}) == [ ]) (
            builtins.attrNames manifest.modules
          )
        )
      );
      configs = builtins.mapAttrs (_: entries: own (builtins.attrNames entries)) manifest.configs;
      moduleKeys = builtins.mapAttrs (_: keysOf) manifest.modules;
      configKeys = builtins.mapAttrs (_: keysOf) manifest.configs;
      libOverlays = keysOf manifest.libOverlays;
      pkgOverlays = keysOf manifest.pkgOverlays;
      inherit (manifest) evalDataDirs sourceDirs;
      pkgSets = builtins.attrNames manifest.pkgSets;
    };

  # A project whose packages/ `conventions` lists: its root
  # packages, packages under `kdePackages`, `haskellPackages`, a
  # segment the package set lacks, and the scopes its core package
  # overlay adds (packages/project). Its package set and its flake.
  packagesProjectPath = ./packages/project;
  packagesLib = inputs.caisson.lib.caisson.mkLib (
    conventionsLibArgs
    // {
      name = "topside";
      root = {
        outPath = packagesProjectPath;
        path = packagesProjectPath;
        dirty = false;
      };
    }
  );
  packagesSet = packagesLib.caisson.nixpkgs.pkgSets.default.children.nixpkgs.x86_64-linux.value;
  packagesTop = packagesLib.caisson.flake-parts.mkTopConfiguration { configModule = { }; };

  # A project that registers its packages through `mkRawPackages`: a
  # root package `foo` beside the scope path `foo.bar`, a root package
  # no scope path shadows, packages under `kdePackages`, in a scope
  # inside a scope that its `core` overlay adds, and in a scope of the
  # project alone at two depths. The `core` overlay adds a package to
  # `pkgs.rawprobe` itself, and the overlay `late`, which the package
  # config `default` applies after the overlay of the packages, adds
  # one to `pkgs.rawprobe.rawprobe-root`. The package config `bare`
  # selects no overlays, so only `core` applies.
  rawPackagesLib = inputs.caisson.lib.caisson.mkLib (
    conventionsLibArgs
    // {
      name = "rawprobe";
      packages =
        lib:
        lib.caisson.mkRawPackages {
          foo = { writeText }: writeText "foo" "the root package foo";
          solo = { writeText }: writeText "solo" "";
          "foo.bar" = { foo, writeText }: writeText "bar" "" // { inherit foo; };
          "kdePackages.qtRaw" =
            {
              qtbase,
              foo,
              writeText,
            }:
            writeText "qt-raw" "" // { inherit qtbase foo; };
          "probeOuter.probeInner.atInner" =
            {
              innerMember,
              outerMember,
              foo,
              writeText,
            }:
            writeText "at-inner" "" // { inherit innerMember outerMember foo; };
          "rawOnly.deep" = { foo, writeText }: writeText "deep" "" // { inherit foo; };
          "rawOnly.deeper.leaf" =
            {
              deep,
              foo,
              writeText,
            }:
            writeText "leaf" "" // { inherit deep foo; };
        };
      pkgOverlays = lib: {
        core = lib.caisson.mkPkgOverlay (_: {
          overlay = final: prev: {
            rawprobe = (prev.rawprobe or { }) // {
              handWritten = final.writeText "hand-written" "";
            };
            probeOuter = final.lib.makeScope final.newScope (self: {
              outerMember = "outer";
              probeInner = final.lib.makeScope self.newScope (_inner: {
                innerMember = "inner";
              });
            });
          };
        });
        late = lib.caisson.mkPkgOverlay (_: {
          overlay = _final: prev: {
            rawprobe = prev.rawprobe // {
              rawprobe-root = prev.rawprobe.rawprobe-root.overrideScope (
                scope: _: { lateAdded = scope.callPackage ({ writeText }: writeText "late" "") { }; }
              );
            };
          };
        });
      };
      pkgSets = lib: {
        default = lib.caisson.nixpkgs.mkConfiguration {
          configModule =
            { lib, ... }:
            {
              caisson.nixpkgs.extraOverlays = [ lib.caisson.pkgOverlays.late ];
            };
        };
        bare = lib.caisson.nixpkgs.mkConfiguration {
          configModule = {
            caisson.nixpkgs.overlays = [ ];
          };
        };
      };
    }
  );
  rawPackagesSet = rawPackagesLib.caisson.nixpkgs.pkgSets.default.children.nixpkgs.x86_64-linux.value;

  minimalNixosBase =
    { ... }:
    {
      boot.loader.grub.enable = false;
      fileSystems."/" = {
        device = "none";
        fsType = "tmpfs";
      };
      system.stateVersion = "25.05";
    };

  # What `nixosSystem` of the nixpkgs flake adds to a NixOS
  # configuration, read from that flake: its store path as
  # `nixpkgs.flake.source`, and the version suffix and revision its
  # library carries.
  nixosSystemFlakeModule = {
    nixpkgs.flake.source = inputs.nixpkgs.outPath;
    system.nixos.versionSuffix = inputs.nixpkgs.lib.trivial.versionSuffix;
    system.nixos.revision = inputs.nixpkgs.lib.trivial.revisionWithDefault null;
  };

  # The colmena and disko probes compose with declared ecosystems: a
  # node resolves the colmena source, a layout resolves the disko
  # source, and the package set, the library and the NixOS module
  # collection resolve from the declaration, as they do in a consumer
  # flake. The library and the NixOS module collection are the same
  # nixpkgs pin as the package set. The flake of nemacs is listed in
  # `projects`, which registers its `core` module for the `nemacs`
  # class.
  hiveLib = core.mkLib hiveLibArgs;
  hiveLibArgs = declaresPkgs // {
    dependencies = {
      inherit (inputs)
        nixpkgs
        colmena
        flake-parts
        disko
        home-manager
        nvf
        treefmt-nix
        nixvim
        nix-topology
        kubenix
        nixidy
        system-manager
        hjem
        terranix
        microvm
        nixops4
        nixops4-nixos
        ;
    }
    // extraDependencies;
    projects = _dependencies: {
      caisson = inputs.caisson;
      nemacs = inputs.nemacs;
    };
    defaultEcosystemSrc =
      dependencies:
      {
        nixpkgs-lib = dependencies.nixpkgs;
        nixos = dependencies.nixpkgs;
      }
      // extraEcosystemSrc dependencies;
  };

  # The registered world: the composition of `hiveLib` under the name
  # `pinned-world`, with a configuration registered for each class in
  # tests/pinned-world/configs. Its top configuration is the structural configuration
  # registered under that name, which declares a configuration of each
  # integration and gives none of them a module, so each takes the
  # module registered under its name.
  registeredLib = core.mkLib (
    hiveLibArgs
    // {
      name = "pinned-world";
      configs = lib: lib.caisson-core.mkModules ./configs;
    }
  );
  registeredWorld = registeredLib.caisson.structural.mkTopConfiguration { };

  # Every manifest of a top configuration, from the top configuration down through `children`. A
  # configuration evaluated per system has a manifest for each system.
  # The `children` of that manifest are the configurations evaluated
  # for that system.
  manifestsOf =
    manifest:
    [ manifest ]
    ++ builtins.concatMap (
      byName:
      builtins.concatMap (
        value:
        if (value._type or null) == "caisson-manifest" then
          manifestsOf value
        else
          builtins.concatMap manifestsOf (builtins.attrValues value)
      ) (builtins.attrValues byName)
    ) (builtins.attrValues (manifest.children or { }));

  # Disk layouts as disko writes them, from disko's examples: a disk
  # with an ESP and LUKS around LVM, and one with mdadm, ZFS, LUKS and
  # LVM over three disks.
  luksLvmLayout = import "${inputs.disko}/example/luks-lvm.nix";
  complexLayout = import "${inputs.disko}/example/complex.nix";

  # A layout whose disk and partition names begin with `_`.
  underscoreLayout = {
    disko.devices.disk._data = {
      type = "disk";
      device = "/dev/vda";
      content = {
        type = "gpt";
        partitions._p = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
      };
    };
  };

  # What a NixOS configuration installed onto a layout needs beside the
  # layout, which gives it its file systems.
  diskoNixosBase = {
    boot.loader.grub.enable = false;
    system.stateVersion = "25.05";
  };

  # The NixOS configuration that `nixosSystem` of the nixpkgs flake
  # evaluates from the NixOS module of disko, the layout and
  # `diskoNixosBase`, with no caisson involved. Its host name is `nas-1`, the host name caisson gives the
  # NixOS configuration declared as `nas-1`.
  upstreamDiskoNixosConfiguration =
    layout:
    inputs.nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        "${inputs.disko}/module.nix"
        layout
        diskoNixosBase
        { networking.hostName = "nas-1"; }
      ];
    };

  # A top configuration holding a disko configuration of `integration` named
  # `nas-1`, over `layout`. With `nixosModule`, the layout declares a
  # NixOS configuration named `nas-1` from that module, installed onto
  # the layout. `args` are further arguments passed to `mkConfiguration`
  # for the layout.
  layoutTop =
    {
      integration,
      layout,
      nixosModule ? null,
      args ? { },
    }:
    hiveLib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.${integration}.nas-1 = lib.caisson.${integration}.mkConfiguration (
            args
            // {
              configModule =
                { lib, ... }:
                {
                  imports = [ layout ];
                }
                // (
                  if nixosModule == null then
                    { }
                  else
                    {
                      caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
                        configModule = nixosModule;
                      };
                    }
                );
            }
          );
        };
    };

  # The manifest of the disko configuration `nas-1` of a `layoutTop`.
  layoutManifest = integration: top: top.caisson.manifest.children.${integration}.nas-1;

  # A top configuration that declares a colmena configuration named
  # `colmenaHive`. The colmena configuration declares a NixOS
  # configuration for each NixOS module given, by name. `nixosArgs` are further arguments of the constructor of each
  # NixOS configuration. The colmena configuration disallows a bare
  # `colmena apply`.
  colmenaTopWith =
    nixosArgs: nixosModules:
    hiveLib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
            configModule =
              { lib, ... }:
              {
                meta.allowApplyAll = false;
                caisson.children.nixos = builtins.mapAttrs (
                  _: configModule: lib.caisson.nixos.mkConfiguration ({ inherit configModule; } // nixosArgs)
                ) nixosModules;
              };
          };
        };
    };
  colmenaTop = colmenaTopWith { };

  # A top configuration holding the root composite of NixOps4, declared
  # under the name `nixops4`, which declares a resource for each NixOS
  # module given, by name, holding a NixOS configuration of that name. `root`
  # is a further module of the root composite, `resources` a further
  # module of each resource, by name, and `wiring` a function of the
  # `members` argument of the root composite returning more such
  # modules, by name, as a composite wires one member to another.
  # `defaultPkgs` is the selection of the root composite and
  # `nixosArgs` further arguments of the constructor of each NixOS
  # configuration.
  nixops4TopWith =
    {
      root ? { },
      resources ? { },
      wiring ? _: { },
      defaultPkgs ? null,
      nixosArgs ? { },
    }:
    nixosModules:
    hiveLib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.caisson-nixops4-composite.nixops4 =
            lib.caisson.caisson-nixops4-composite.mkConfiguration
              {
                inherit defaultPkgs;
                configModule =
                  { lib, members, ... }:
                  {
                    imports = [ root ];
                    caisson.children.caisson-nixops4-resource = builtins.mapAttrs (
                      name: nixosModule:
                      lib.caisson.caisson-nixops4-resource.mkConfiguration {
                        configModule =
                          { lib, ... }:
                          {
                            imports = [
                              (resources.${name} or { })
                              ((wiring members).${name} or { })
                            ];
                            caisson.children.nixos.${name} = lib.caisson.nixos.mkConfiguration (
                              { configModule = nixosModule; } // nixosArgs
                            );
                          };
                      }
                    ) nixosModules;
                  };
              };
        };
    };

  # The entry the top configuration holds for the root composite named `nixops4`, of
  # the native or the upstream-compatible integration.
  nixops4Entry =
    top:
    let
      children = top.caisson.manifest.children;
    in
    (children.caisson-nixops4-composite or children.nixops4).nixops4;

  # The export of a root as NixOps4's command reads it: the root
  # function called with the deploying system and the outputs of each
  # resource, here `stub` for every output the resource declares, at
  # the fixpoint, as the command closes it.
  nixops4Export =
    root:
    let
      fixpoint = root.rootFunction {
        resourceProviderSystem = "x86_64-linux";
        outputValues = nixops4StubOutputs fixpoint.members;
      };
    in
    fixpoint;

  # The output values NixOps4 passes for the members of an export, with
  # `stub` for every output a resource declares.
  nixops4StubOutputs = builtins.mapAttrs (
    _: member:
    if member ? resource then
      builtins.mapAttrs (_: _: "stub") member.resource.outputsSkeleton
    else
      nixops4StubOutputs member.members
  );

  # The root composite of a top configuration's `nixops4`, finalized as NixOps4
  # finalizes it, with `stub` outputs: its manifest.
  nixops4RootManifest =
    top:
    (nixops4Entry top).finalize {
      args = {
        resourceProviderSystem = "x86_64-linux";
        outputValues = nixops4StubOutputs (nixops4Export top.nixops4).members;
      };
      argsSource = _: "the probe";
    };

  # A top configuration holding a nixops4 configuration named `nixops4` whose
  # module imports the root modules given, as NixOps4's `mkRoot` takes
  # them, with the allow-list `cacheableOutputs`.
  nixops4UpstreamTopWith =
    {
      cacheableOutputs ? { },
    }:
    modules:
    hiveLib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.nixops4.nixops4 = lib.caisson.nixops4.mkConfiguration {
            inherit cacheableOutputs;
            configModule.imports = modules;
          };
        };
    };

  # Root modules as a NixOps4 user writes them: a resource whose output
  # another member reads, a member that deploys NixOS through
  # nixops4-nixos, and a
  # nested composite holding a resource.
  nixops4UpstreamRoot =
    { providers, members, ... }:
    {
      _class = "nixops4Component";
      providers.local = inputs.nixops4.modules.nixops4Provider.local;
      members.address = {
        type = providers.local.exec;
        inputs.executable = "/bin/true";
      };
      members.probe = {
        imports = [ inputs.nixops4-nixos.modules.nixops4Component.nixos ];
        type = providers.local.exec;
        nixpkgs = inputs.nixpkgs;
        nixos.module = minimalNixosBase;
        ssh.host = members.address.outputs.stdout;
        ssh.hostPublicKey = nixops4HostKey;
      };
      members.group.members.inner = {
        type = providers.local.exec;
        inputs.executable = "/bin/false";
      };
    };

  # A host key for the machines NixOps4 deploys in the probes.
  nixops4HostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAiszi43aOWWV7voNgQ1Ifa7LGKwGJfOuiLM1n42h2Y8";

  # A further module of a native root composite: a resource `address`
  # of NixOps4's `local` provider, whose `stdout` another member reads.
  nixops4AddressRoot =
    { lib, ... }:
    {
      caisson.children.caisson-nixops4-resource.address =
        lib.caisson.caisson-nixops4-resource.mkConfiguration
          {
            configModule =
              { providers, ... }:
              {
                providers.local = inputs.nixops4.modules.nixops4Provider.local;
                type = providers.local.exec;
                inputs.executable = "/bin/true";
              };
          };
    };

  # The paths of the args an `argsNeeded` names, each a list of names.
  nixops4ArgPathsOf =
    let
      walk =
        path: value:
        if core.isArg value then
          [ path ]
        else
          builtins.concatMap (name: walk (path ++ [ name ]) value.${name}) (builtins.attrNames value);
    in
    walk [ ];

  # A native composite whose module is `module`, under `lib`.
  nixops4Composite =
    lib: module:
    lib.caisson.caisson-nixops4-composite.mkConfiguration {
      configModule = module;
    };

  # A native resource of the `exec` type of NixOps4's `local` provider,
  # with the further module `module`.
  nixops4Exec =
    lib: module:
    lib.caisson.caisson-nixops4-resource.mkConfiguration {
      configModule =
        { providers, ... }:
        {
          imports = [ module ];
          providers.local = inputs.nixops4.modules.nixops4Provider.local;
          type = providers.local.exec;
          inputs.executable = "/bin/true";
        };
    };

  # A native resource of the `state_file` type of NixOps4's `local`
  # provider, a resource that holds the state of others.
  nixops4StateFile =
    lib:
    lib.caisson.caisson-nixops4-resource.mkConfiguration {
      configModule =
        { providers, ... }:
        {
          providers.local = inputs.nixops4.modules.nixops4Provider.local;
          type = providers.local.state_file;
          inputs.name = "state.json";
        };
    };

  # A composite module that records its `members` argument as `seen`.
  nixops4SeesMembers =
    { lib, members, ... }:
    {
      options.seen = lib.mkOption { type = lib.types.raw; };
      config.seen = members;
    };

  # A top configuration whose root composite `nixops4` has the module `module`.
  nixops4RootTopWith =
    module:
    hiveLib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.caisson-nixops4-composite.nixops4 = nixops4Composite lib module;
        };
    };

  # Whether forcing a value fails with an error a probe can catch.
  nixops4Fails = value: !(builtins.tryEval (builtins.deepSeq value true)).success;

  # A deferred configuration of a tool that is not NixOps4, declared
  # beside a NixOps4 root: it takes the cacheable arg `who` and
  # greets it. The tool reads no output of a flake, so its integration
  # gives no upstream mapping, and its entry is published as
  # `configurations.greeter.<name>` alone, a function of `who`. Its
  # discovery program is named `greeter-discover`.
  greeterConfiguration =
    lib:
    lib.caisson-core.mkDeferredConfiguration {
      type = "greeter";
      record.exportsTo = {
        value =
          entry: who:
          (entry.finalize {
            args = { inherit who; };
            argsSource = _: "the probe";
          }).outputs.greeting;
      };
      configuration =
        {
          name,
          parent,
          args,
        }:
        lib.caisson.integrations.mkModuleConfiguration {
          type = "greeter";
          evaluate =
            { lib, ... }:
            let
              evaluated = lib.evalModules {
                specialArgs = { inherit lib; };
                modules = lib.caisson.integrations.frameworkModules "structural" { } ++ [
                  (
                    { lib, ... }:
                    {
                      options.greeting = lib.mkOption { type = lib.types.str; };
                      config.greeting = "hello ${args.who}";
                    }
                  )
                ];
              };
            in
            {
              value = evaluated;
              outputs.greeting = evaluated.config.greeting;
              argsNeeded.who = lib.caisson-core.mkArg { cacheable = true; };
              discoverArgs = { system }: pkgs.writeShellScript "greeter-discover" "echo '{\"who\":\"world\"}'";
            };
        } { inherit name parent; };
    };

  # What a microvm.nix guest needs beside what microvm.nix's guest
  # module gives it, which boots it and gives it its file systems.
  microvmGuestBase = {
    system.stateVersion = "25.05";
  };

  # A guest in microvm.nix's own form, as microvm.nix's examples write
  # one: it runs on qemu and reads the store of its host over 9p.
  upstreamMicrovmGuest = {
    imports = [ microvmGuestBase ];
    microvm = {
      hypervisor = "qemu";
      mem = 640;
      shares = [
        {
          tag = "ro-store";
          source = "/nix/store";
          mountPoint = "/nix/.ro-store";
          proto = "9p";
        }
      ];
    };
  };

  # A guest in caisson's form that sets the `microvm.*` options itself: it
  # runs on cloud-hypervisor with two virtual CPUs, 768 megabytes, the
  # vsock CID 3 and the store of its host over virtiofs.
  cloudHypervisorGuest = {
    imports = [ microvmGuestBase ];
    microvm = {
      hypervisor = "cloud-hypervisor";
      vcpu = 2;
      mem = 768;
      vsock.cid = 3;
      shares = [
        {
          tag = "ro-store";
          source = "/nix/store";
          mountPoint = "/nix/.ro-store";
          proto = "virtiofs";
        }
      ];
    };
  };

  # A NixOS host named `host` that selects caisson's `microvm-host`
  # module, inside the structural top configuration of `registeredLib`. The host holds
  # the caisson-microvm configuration `pool` and the microvm
  # configuration `upstream`. `pool` starts its guests at boot and
  # leaves a running guest whose configuration changed as it is. Its
  # guest `a` sets the `microvm.*` options itself. Its guest `b` sets none
  # of them. Its guest `c` selects its modules itself, caisson's
  # `microvm-guest` NixOS module alone.
  microvmHostTop = registeredLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
          extraModuleImports = lib: [ lib.caisson.modules.nixos."caisson/microvm-host" ];
          configModule =
            { lib, ... }:
            {
              imports = [ minimalNixosBase ];
              caisson.children.caisson-microvm.pool = lib.caisson.caisson-microvm.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    autostart = true;
                    restartIfChanged = false;
                    caisson.children.nixos.a = lib.caisson.nixos.mkConfiguration {
                      configModule = cloudHypervisorGuest;
                    };
                    caisson.children.nixos.b = lib.caisson.nixos.mkConfiguration {
                      configModule = microvmGuestBase;
                    };
                    caisson.children.nixos.c = lib.caisson.nixos.mkConfiguration {
                      moduleImports = lib: [ lib.caisson.modules.nixos."caisson/microvm-guest" ];
                      configModule = microvmGuestBase;
                    };
                  };
              };
              caisson.children.nixos.upstream = lib.caisson.microvm.mkConfiguration {
                configModule = upstreamMicrovmGuest;
              };
            };
        };
      };
  };

  # A hive in the format colmena reads, with every feature the
  # upstream-compatible integration supports: `meta.nixpkgs`, shared and
  # per-node special arguments, `defaults` that read the node's name, a
  # node as a single module and a node as a list of modules, and a node
  # that reads another through `nodes`.
  # nixvim's library section as nixvim builds it outside a flake, from
  # its public entry point `lib/overlay.nix`, whose `evalNixvim` leaves
  # the option `flake` unset.
  nixvimOutsideAFlake = (pkgs.lib.extend (import "${inputs.nixvim}/lib/overlay.nix")).nixvim;

  upstreamHive = {
    meta = {
      nixpkgs = pkgs;
      allowApplyAll = false;
      specialArgs.shared = "everywhere";
      nodeSpecialArgs.beta.only = "beta";
    };
    defaults =
      { name, ... }:
      {
        imports = [ minimalNixosBase ];
        networking.hostName = name;
      };
    alpha =
      { shared, nodes, ... }:
      {
        environment.etc.shared.text = shared;
        environment.etc.peer.text = nodes.beta.config.networking.hostName;
      };
    beta = [
      (
        { only, ... }:
        {
          environment.etc.only.text = only;
        }
      )
    ];
  };

  # A top configuration holding the upstream hive as a colmena configuration named
  # `colmenaHive`.
  upstreamHiveTop = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.colmena.colmenaHive = lib.caisson.colmena.mkConfiguration {
          hive = upstreamHive;
        };
      };
  };

  # A NixOS configuration that declares two home-manager
  # configurations, evaluated with the real home-manager over the
  # real NixOS. The NixOS configuration declares the account of the
  # first home-manager configuration. It does not declare the account of the
  # second, and lists that user as declared elsewhere, as for an
  # account that systemd-homed manages.
  nixosConfigurationWithHomeManagerConfigurations = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule =
            { lib, ... }:
            let
              homeManagerConfiguration =
                module:
                lib.caisson.home-manager.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.home-manager;
                  configModule = {
                    imports = [ module ];
                    home.stateVersion = "25.05";
                    programs.home-manager.enable = true;
                  };
                };
            in
            {
              imports = [ minimalNixosBase ];
              users.users.declared = {
                isNormalUser = true;
                home = "/home/declared";
                uid = 1001;
              };
              caisson.home-manager.activation.usersDeclaredElsewhere = [ "undeclared" ];
              caisson.children.home-manager = {
                declared = homeManagerConfiguration { };
                undeclared = homeManagerConfiguration { home.homeDirectory = "/home/undeclared"; };
              };
            };
        };
      };
  };

  # A NixOS configuration that imports caisson's `default` NixOS
  # module and the NixOS module `gaming` (tests/pinned-world/added-defaults),
  # each of which adds a home-manager module to the defaults of its
  # child home-manager configuration.
  nixosConfigurationWithTwoAdditions =
    (core.mkLib (
      hiveLibArgs
      // {
        name = "added-defaults";
        modules = lib: lib.caisson-core.mkModules ./added-defaults;
      }
    )).caisson.structural.mkTopConfiguration
      {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.nixpkgs;
              extraModuleImports = lib: [ lib.caisson.modules.nixos.gaming ];
              configModule =
                { lib, ... }:
                {
                  imports = [ minimalNixosBase ];
                  users.users.declared = {
                    isNormalUser = true;
                    home = "/home/declared";
                    uid = 1001;
                  };
                  caisson.children.home-manager.declared = lib.caisson.home-manager.mkConfiguration {
                    ecosystemSrc = dependencies: dependencies.home-manager;
                    configModule = {
                      home.stateVersion = "25.05";
                    };
                  };
                };
            };
          };
      };

  # Three flake-parts top configurations. `listed` registers the flake
  # module `shared`, written inline, so no path key of the module system
  # tells its two imports apart from one. `reexporting` lists `listed`
  # under the name `renamed` and exports `renamed/shared`, under that
  # name and as `motd`. The top configuration `reader` lists `listed` and
  # `reexporting`, and selects the module as `listed/shared` and as
  # `reexporting/renamed/shared`. The module adds to a list option that
  # `reader` declares. `readerOfTheLibrary` selects the entry `shared`
  # from the library of `listed`. `readerOfTheRenamed` selects the
  # module as `listed/shared` and as `reexporting/motd`.
  reexportedModules =
    let
      libArgs = {
        dependencies = { inherit (inputs) nixpkgs flake-parts; };
        systems = [ "x86_64-linux" ];
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
      };
      topModule =
        { lib, config, ... }:
        {
          options.probe = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
          config.systems = [ "x86_64-linux" ];
          config.flake.probe = config.probe;
        };
      listedLib = core.mkLib (
        libArgs
        // {
          name = "listed";
          projects = _dependencies: { caisson = inputs.caisson; };
          modules = lib: {
            flake.shared = lib.caisson-core.mkModule "flake" ({ ... }: { ... }: { probe = [ "shared" ]; });
          };
        }
      );
      listed = listedLib.caisson.flake-parts.mkTopConfiguration {
        configModule.systems = [ "x86_64-linux" ];
      };
      reexporting =
        (core.mkLib (
          libArgs
          // {
            name = "reexporting";
            projects = _dependencies: {
              caisson = inputs.caisson;
              renamed = listed;
            };
          }
        )).caisson.flake-parts.mkTopConfiguration
          {
            configModule = {
              systems = [ "x86_64-linux" ];
              caisson.modules.flake.exported = modules: {
                inherit (modules) "renamed/shared";
                motd = modules."renamed/shared";
              };
            };
          };
      readerLib = core.mkLib (
        libArgs
        // {
          name = "reader";
          projects = _dependencies: {
            caisson = inputs.caisson;
            inherit listed reexporting;
          };
        }
      );
      # A top configuration named `name` that lists caisson and `projects`, and
      # selects the module `shared` of each project of `projects`.
      readerOfTheNamed =
        {
          name ? "reader",
          projects,
        }:
        (core.mkLib (
          libArgs
          // {
            inherit name;
            projects = _dependencies: { caisson = inputs.caisson; } // projects;
          }
        )).caisson.flake-parts.mkTopConfiguration
          {
            extraModuleImports =
              lib:
              builtins.map (listedAs: lib.caisson.modules.flake."${listedAs}/shared") (
                builtins.attrNames projects
              );
            configModule = topModule;
          };
      # A top configuration built from the source `source` that declares the
      # name `name`, null for none, and registers a flake module `shared`
      # that adds `value`.
      namedAt =
        {
          source,
          name,
          value,
        }:
        (core.mkLib (
          libArgs
          // {
            inherit name;
            root.outPath = source;
            projects = _dependencies: { caisson = inputs.caisson; };
            modules = lib: {
              flake.shared = lib.caisson-core.mkModule "flake" ({ ... }: { ... }: { probe = [ value ]; });
            };
          }
        )).caisson.flake-parts.mkTopConfiguration
          { configModule.systems = [ "x86_64-linux" ]; };
    in
    {
      inherit readerLib;
      reader = readerLib.caisson.flake-parts.mkTopConfiguration {
        extraModuleImports = lib: [
          lib.caisson.modules.flake."listed/shared"
          lib.caisson.modules.flake."reexporting/renamed/shared"
        ];
        configModule = topModule;
      };
      # Two top configurations that declare no name, each registering a
      # flake module `shared` that adds a different value, and a top
      # configuration that lists them
      # as `first` and `second` and selects both modules.
      readerOfTheUnnamed =
        let
          unnamed =
            value:
            (core.mkLib (
              libArgs
              // {
                projects = _dependencies: { caisson = inputs.caisson; };
                modules = lib: {
                  flake.shared = lib.caisson-core.mkModule "flake" ({ ... }: { ... }: { probe = [ value ]; });
                };
              }
            )).caisson.flake-parts.mkTopConfiguration
              { configModule.systems = [ "x86_64-linux" ]; };
        in
        (core.mkLib (
          libArgs
          // {
            name = "reader";
            projects = _dependencies: {
              caisson = inputs.caisson;
              first = unnamed "first";
              second = unnamed "second";
            };
          }
        )).caisson.flake-parts.mkTopConfiguration
          {
            extraModuleImports = lib: [
              lib.caisson.modules.flake."first/shared"
              lib.caisson.modules.flake."second/shared"
            ];
            configModule = topModule;
          };
      readerOfTheRenamed = readerLib.caisson.flake-parts.mkTopConfiguration {
        extraModuleImports = lib: [
          lib.caisson.modules.flake."listed/shared"
          lib.caisson.modules.flake."reexporting/motd"
        ];
        configModule = topModule;
      };
      readerOfTheLibrary = readerLib.caisson.flake-parts.mkTopConfiguration {
        extraModuleImports = _lib: [ listedLib.caisson.modules.flake.shared ];
        configModule = topModule;
      };
      # Two top configurations from different sources that declare the name
      # `shared`.
      readerOfTheSameNamed = readerOfTheNamed {
        projects = {
          x = namedAt {
            source = "/probe-first";
            name = "shared";
            value = "first";
          };
          y = namedAt {
            source = "/probe-second";
            name = "shared";
            value = "second";
          };
        };
      };
      # One top configuration listed under two names.
      readerOfTheTwiceListed =
        let
          once = namedAt {
            source = "/probe-first";
            name = "shared";
            value = "first";
          };
        in
        readerOfTheNamed {
          projects = {
            x = once;
            y = once // { };
          };
        };
      # A top configuration that declares no name, listed under two names.
      readerOfTheUnnamedTwice =
        let
          once = namedAt {
            source = "/probe-first";
            name = null;
            value = "first";
          };
        in
        readerOfTheNamed {
          projects = {
            x = once;
            y = once;
          };
        };
      # A top configuration named `caisson` that lists caisson.
      readerNamedAsItsProject = readerOfTheNamed {
        name = "caisson";
        projects = { };
      };
      # A top configuration that declares no name, listed under the name that
      # another top configuration declares.
      readerOfTheUnnamedUnderATakenName = readerOfTheNamed {
        projects = {
          x = namedAt {
            source = "/probe-first";
            name = "shared";
            value = "first";
          };
          shared = namedAt {
            source = "/probe-second";
            name = null;
            value = "second";
          };
        };
      };
    };

  # A composition that lists caisson and registers a home-manager module
  # named `nixos-parent` (tests/pinned-world/selection-keys/local),
  # with a NixOS configuration and a home-manager configuration nested
  # in it. caisson's `default` NixOS module adds caisson's
  # `nixos-parent` to the defaults of the home-manager configuration.
  # The NixOS configuration also adds `extra`, a module of the library
  # `elsewhere`, which the composition does not list
  # (tests/pinned-world/selection-keys/elsewhere).
  nixosConfigurationWithACollidingName =
    let
      elsewhere = core.mkLib (
        hiveLibArgs
        // {
          name = "elsewhere";
          modules = lib: lib.caisson-core.mkModules ./selection-keys/elsewhere;
        }
      );
    in
    (core.mkLib (
      hiveLibArgs
      // {
        name = "selection-keys";
        modules = lib: lib.caisson-core.mkModules ./selection-keys/local;
      }
    )).caisson.structural.mkTopConfiguration
      {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.nixpkgs;
              configModule =
                { lib, ... }:
                {
                  imports = [ minimalNixosBase ];
                  caisson.forChildren.extraDefaultModuleImports.homeManager = _lib: [
                    elsewhere.caisson.modules.homeManager.extra
                  ];
                  users.users.declared = {
                    isNormalUser = true;
                    home = "/home/declared";
                    uid = 1001;
                  };
                  caisson.children.home-manager.declared = lib.caisson.home-manager.mkConfiguration {
                    ecosystemSrc = dependencies: dependencies.home-manager;
                    configModule = {
                      home.stateVersion = "25.05";
                    };
                  };
                };
            };
          };
      };

  # The same NixOS configuration, with home-manager configurations that
  # set `caisson.useUserPackages`: a home-manager configuration for the
  # account the NixOS configuration declares, another for the user
  # declared elsewhere, and a third, for another declared account, that
  # leaves it unset.
  nixosConfigurationWithUserPackages = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule =
            { lib, ... }:
            let
              homeManagerConfiguration =
                module:
                lib.caisson.home-manager.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.home-manager;
                  configModule =
                    { pkgs, ... }:
                    {
                      imports = [ module ];
                      home.stateVersion = "25.05";
                      home.packages = [ pkgs.hello ];
                    };
                };
            in
            {
              imports = [ minimalNixosBase ];
              users.users.declared = {
                isNormalUser = true;
                home = "/home/declared";
                uid = 1001;
              };
              users.users.plain = {
                isNormalUser = true;
                home = "/home/plain";
                uid = 1002;
              };
              caisson.home-manager.activation.usersDeclaredElsewhere = [ "undeclared" ];
              caisson.children.home-manager = {
                declared = homeManagerConfiguration { caisson.useUserPackages = true; };
                undeclared = homeManagerConfiguration {
                  home.homeDirectory = "/home/undeclared";
                  caisson.useUserPackages = true;
                };
                plain = homeManagerConfiguration { };
              };
            };
        };
      };
  };

  # The library caisson evaluates a NixOS configuration on. It has
  # `lib.caisson`, and it holds the manifest of that evaluation result.
  #
  # The check `aNixosModuleImportsWhatDeclaresItsCaissonOptions` below
  # needs such a library without the evaluation result it came from. A
  # module of the NixOS configuration hands the library out through an
  # option.
  nixosEvaluationLib =
    (hiveLib.caisson.nixos.mkTopConfiguration {
      ecosystemSrc = dependencies: dependencies.nixpkgs;
      configModule =
        { lib, ... }:
        {
          imports = [ minimalNixosBase ];
          options.pinnedWorldLib = lib.mkOption { type = lib.types.raw; };
          config.pinnedWorldLib = lib;
        };
    }).config.pinnedWorldLib;

  # Evaluates a NixOS system from one module of caisson, with what
  # that module imports and nothing else from caisson.
  #
  # caisson adds its core module to every NixOS evaluation it runs.
  # The core module declares the options under `caisson`. So inside
  # caisson, a module can use those options without importing the
  # core module, and nothing shows that the import is missing.
  #
  # This evaluation is made with the `eval-config.nix` of NixOS, so no
  # core module is added. It runs on the library above, so the module
  # finds `lib.caisson` and a manifest. A module that uses an option
  # under `caisson` therefore evaluates here only if the module
  # imports what declares that option.
  nixosSystemFromOnly =
    module:
    import "${inputs.nixpkgs}/nixos/lib/eval-config.nix" {
      lib = nixosEvaluationLib;
      system = "x86_64-linux";
      specialArgs.lib = nixosEvaluationLib;
      modules = [
        minimalNixosBase
        module
      ];
    };

  # The checks probes compose for two systems, x86_64-linux and
  # aarch64-linux, with a package config whose set for each of them is
  # `pkgs`. A check is a derivation that only writes its output, named
  # for the check.
  checksSystems = [
    "x86_64-linux"
    "aarch64-linux"
  ];
  checksLib = core.mkLib checksLibArgs;
  checksLibArgs = (
    hiveLibArgs
    // {
      systems = checksSystems;
      pkgSets = _lib: {
        default =
          { name, parent }:
          {
            _type = "caisson-manifest";
            type = "nixpkgs";
            inherit name parent;
            children.nixpkgs = pkgs.lib.genAttrs checksSystems (system: {
              _type = "caisson-manifest";
              type = "nixpkgs";
              name = system;
              value = pkgs;
            });
          };
      };
    }
  );
  checkMarker = name: pkgs.runCommand name { } "touch $out";
  # A check of a volatile category is a fixed-output derivation: this
  # check writes an empty file, whose hash it declares.
  fixedOutputCheckMarker =
    name: attrs:
    pkgs.runCommand name (
      attrs
      // {
        outputHashMode = "flat";
        outputHashAlgo = "sha256";
        outputHash = builtins.hashString "sha256" "";
      }
    ) "touch $out";
  checksNixosConfiguration =
    lib: module:
    lib.caisson.nixos.mkConfiguration {
      ecosystemSrc = dependencies: dependencies.nixpkgs;
      configModule = {
        imports = [
          minimalNixosBase
          module
        ];
      };
    };

  # A structural top configuration on `checksLib` with the NixOS
  # configuration `good` and, beside it, configurations that declare no
  # check and whose modules misspell an option or a class: the
  # structural configuration `typo`, which misspells
  # `caisson.forChildren` as `caisson.forChildrn` and declares the
  # NixOS configuration `inner`, the structural configuration
  # `class-key`, which adds to the default selection of the class
  # `nixOS`, a name that is not a class, and the flake-parts
  # configuration `per-system-typo`, which misspells `perSystem` as
  # `perSystm`, so the module declares its check `hello` nowhere.
  misspelledWithoutChecksTop = checksLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos.good = checksNixosConfiguration lib { };
        caisson.children.structural = {
          typo = lib.caisson.structural.mkConfiguration {
            configModule =
              { lib, ... }:
              {
                caisson.forChildrn.extraDefaultModuleImports.nixos = _lib: [ ];
                caisson.children.nixos.inner = checksNixosConfiguration lib { };
              };
          };
          class-key = lib.caisson.structural.mkConfiguration {
            configModule = {
              caisson.forChildren.extraDefaultModuleImports.nixOS = _lib: [ ];
            };
          };
        };
        caisson.children.flake-parts.per-system-typo = lib.caisson.flake-parts.mkConfiguration {
          moduleImports = _lib: [ ];
          configModule = {
            perSystm =
              { pkgs, ... }:
              {
                checks.hello = pkgs.hello;
              };
          };
        };
      };
  };

  # A flake-parts top configuration whose NixOS configuration `laptop` and
  # home-manager configuration `alice` each misspell an option and turn
  # off the only check their integration declares, `toplevel` and
  # `activation`. Its NixOS configuration `good` misspells nothing.
  checksOffTop = hiveLib.caisson.flake-parts.mkTopConfiguration {
    configModule =
      { lib, ... }:
      {
        systems = [ "x86_64-linux" ];
        caisson.children.nixos.good = lib.caisson.nixos.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule = minimalNixosBase;
        };
        caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule = {
            imports = [ minimalNixosBase ];
            services.opensshh.enable = true;
            caisson.checks.toplevel.enable = false;
          };
        };
        caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.home-manager;
          configModule = {
            imports = [ aliceHomeModule ];
            programs.gitt.enable = true;
            caisson.checks.activation.enable = false;
          };
        };
      };
  };

  # A flake-parts top configuration that hands its `checks` output to the
  # partition `dev`. Under `perSystem` it publishes the package `hello`,
  # defines the check `plain` in `checks`, declares the check `smoke`
  # in `caisson.checks`, and annotates the default check
  # `hello-package` of the flake-parts integration.
  partitionedChecksTop = hiveLib.caisson.flake-parts.mkTopConfiguration {
    configModule = {
      imports = [ inputs.flake-parts.flakeModules.partitions ];
      systems = [ "x86_64-linux" ];
      partitionedAttrs.checks = "dev";
      partitions.dev.module = { };
      perSystem =
        { pkgs, ... }:
        {
          packages.hello = pkgs.runCommand "hello" { } "touch $out";
          checks.plain = pkgs.runCommand "plain" { } "touch $out";
          caisson.checks.smoke = {
            derivation = pkgs.runCommand "smoke" { } "touch $out";
            category = "build";
          };
          caisson.checks.hello-package.category = "eval";
        };
    };
  };

  # A flake-parts top configuration with the home-manager configuration
  # `alice`, evaluated with home-manager's minimal module list. That
  # list holds `programs/autojump.nix`, which defines `programs.fish`,
  # and not `programs/fish.nix`, which declares it. `programs/fish.nix`
  # reads `programs.man`, which `programs/man` declares. The module of
  # `alice` imports both from `modulesPath`.
  minimalHomeTop = hiveLib.caisson.flake-parts.mkTopConfiguration {
    configModule =
      { lib, ... }:
      {
        systems = [ "x86_64-linux" ];
        caisson.children.home-manager.alice = lib.caisson.home-manager-minimal.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.home-manager;
          configModule =
            { modulesPath, ... }:
            {
              imports = [
                aliceHomeModule
                "${modulesPath}/programs/fish.nix"
                "${modulesPath}/programs/man"
              ];
            };
        };
      };
  };

  # A structural top configuration that declares the category `hardware` and the stage
  # `quick`. The NixOS configuration `nas-1`, evaluated for both
  # systems, declares the checks `smoke` and `boots`, and the check
  # `off`, which it turns off. The structural configuration `lab`
  # evaluates its child configurations for aarch64-linux. `lab`
  # declares the NixOS configuration `arm`, which declares the check
  # `smoke`.
  checksTopWith =
    extra:
    checksLib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          imports = [ extra ];
          caisson.checkCategories.hardware = {
            description = "the machine boots on its hardware";
            volatile = true;
          };
          caisson.checkStages.quick = {
            description = "the checks that evaluate";
            select = entry: entry.category == "eval";
          };
          caisson.children.structural.lab = lib.caisson.structural.mkConfiguration {
            configModule =
              { lib, ... }:
              {
                caisson.forChildren.systems = [ "aarch64-linux" ];
                caisson.children.nixos.arm = checksNixosConfiguration lib {
                  caisson.checks.smoke = {
                    derivation = checkMarker "arm-smoke";
                    category = "eval";
                    description = "the NixOS configuration evaluates";
                  };
                };
              };
          };
          caisson.children.nixos.nas-1 = checksNixosConfiguration lib {
            caisson.checks.smoke = {
              derivation = checkMarker "nas-1-smoke";
              category = "eval";
              description = "the NixOS configuration evaluates";
            };
            caisson.checks.boots = {
              derivation = fixedOutputCheckMarker "nas-1-boots" { requiredSystemFeatures = [ "kvm" ]; };
              category = "hardware";
            };
            caisson.checks.off = {
              derivation = checkMarker "nas-1-off";
              category = "eval";
              enable = false;
            };
          };
        };
    };
  checksTop = checksTopWith { };

  # True when reading `value`, checks by system and then name or a
  # check record, fails: every name is read, and the store path of
  # every derivation, or every field of every record entry.
  checksFail =
    value:
    !(builtins.tryEval (
      builtins.deepSeq (builtins.mapAttrs (
        _: builtins.mapAttrs (_: entry: if entry ? drvPath then entry.drvPath else entry)
      ) value) true
    )).success;

  # A flake that declares checks under `perSystem`: `plain`, an entry of
  # `checks` that `caisson.checks` annotates, `bare`, an entry of
  # `checks` nothing annotates, `declared`, a check `caisson.checks`
  # declares, and `hidden`, a check it declares and turns off. The NixOS
  # configuration `nas-1` nested in the flake declares the check
  # `smoke`. The flake-parts configuration `checks`, also nested in the
  # flake, defines the check `suite` under `perSystem`.
  checksFlake = checksLib.caisson.flake-parts.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        perSystem =
          { ... }:
          {
            checks.plain = checkMarker "plain";
            checks.bare = checkMarker "bare";
            caisson.checks.plain = {
              category = "format";
              description = "the files are formatted";
            };
            caisson.checks.declared = {
              derivation = checkMarker "declared";
              category = "unit";
            };
            caisson.checks.hidden = {
              derivation = checkMarker "hidden";
              category = "eval";
              enable = false;
            };
          };
        caisson.children.nixos.nas-1 = checksNixosConfiguration lib {
          caisson.checks.smoke = {
            derivation = checkMarker "nas-1-smoke";
            category = "eval";
          };
        };
        caisson.children.flake-parts.checks = lib.caisson.flake-parts.mkConfiguration {
          moduleImports = _lib: [ ];
          configModule = {
            perSystem.checks.suite = checkMarker "suite";
          };
        };
      };
  };

  # A configuration of an integration written for the probe, `stub`,
  # evaluated per system as the module system over the core module of
  # the nixos class, which declares `caisson.checks` at the top level of
  # the options. The integration declares the default check `artifact`, of
  # the category `probe`, which it declares as well.
  # The library of the registries probes: `checksLib` with the NixOS
  # modules of tests/pinned-world/registries that `entries` names
  # registered, such as `undeclared`, which defines an option under
  # `caisson` and imports nothing, and `declared`, which defines the
  # same option and imports the core module of caisson for the nixos
  # class. The lib overlays of tests/pinned-world/registries that
  # `entries` names are registered too, and none is selected. The check
  # `registries` reads every entry the library registers, so each probe
  # registers the entries it reads.
  registriesLibWith =
    entries:
    let
      named = builtins.intersectAttrs (pkgs.lib.genAttrs entries (_: null));
    in
    core.mkLib (
      checksLibArgs
      // {
        modules = lib: {
          nixos = named (lib.caisson-core.mkModules ./registries/modules).nixos;
        };
        libOverlays = lib: named (lib.caisson-core.mkLibOverlays ./registries/lib-overlays);
      }
    );

  # A structural top configuration on `checksLib` with the modules and the
  # configurations of tests/pinned-world/registries-stray registered.
  # The configurations are the NixOS configuration `laptop`, the file
  # `notes.md` beside it, the directory `no-default`, which holds no
  # default.nix, the configuration `old` in `configs/flake`, a group
  # that names no integration, and the file `README.md` beside the
  # groups. The modules are the NixOS module `probe` and the file
  # `README.md` beside the classes. The eval data directories are the
  # directory `ssh-keys/admins`, the file `notes.md` beside it, and the
  # file `README.md` beside the kinds. The source directories are the
  # directory `rust-crates/app` and the file `notes.md` beside it.
  registriesStrayTop =
    (core.mkLib (
      checksLibArgs
      // {
        modules = lib: lib.caisson-core.mkModules ./registries-stray/modules;
        configs = lib: lib.caisson-core.mkModules ./registries-stray/configs;
        evalDataDirs = lib: lib.caisson-core.mkEvalDataDirs ./registries-stray/eval-data-dirs;
        sourceDirs = lib: lib.caisson-core.mkSourceDirs ./registries-stray/source-dirs;
      }
    )).caisson.structural.mkTopConfiguration
      {
        moduleImports = _lib: [ ];
        configModule = { };
      };

  # A structural top configuration whose modules and configs directories hold
  # symlinks (tests/pinned-world/registries-symlinks): to a directory,
  # to a file, and to nothing, beside the classes and among the entries
  # of a class.
  registriesSymlinksTop =
    (core.mkLib (
      checksLibArgs
      // {
        modules = lib: lib.caisson-core.mkModules ./registries-symlinks/modules;
        configs = lib: lib.caisson-core.mkModules ./registries-symlinks/configs;
      }
    )).caisson.structural.mkTopConfiguration
      {
        moduleImports = _lib: [ ];
        configModule = { };
      };

  # A structural top configuration on `registriesLibWith [ entry ]` whose
  # NixOS configuration `nas-1` selects the registered module `entry`,
  # with the modules `nixos.default` selects.
  registriesTopWith =
    entry:
    (registriesLibWith [ entry ]).caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            extraModuleImports = lib: [ lib.caisson.modules.nixos.${entry} ];
            configModule = minimalNixosBase;
          };
        };
    };

  # A structural top configuration on `registriesLibWith entries` whose
  # NixOS configuration `nas-1` selects none of the entries.
  unselectedRegistriesTopWith =
    entries:
    (registriesLibWith entries).caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = minimalNixosBase;
          };
        };
    };

  # The names of the special arguments the evaluators of the
  # integrations pass: `osClass`, `osConfig` and `darwinConfig` from
  # home-manager, `osConfig`, `osOptions`, `utils`, `name` and
  # `hjem-lib` from hjem, `modulesPath` from NixOS, home-manager,
  # nix-darwin, nixvim, nvf and nix-topology, `nixosModulesPath` and
  # `userborn` from system-manager, `self`, `inputs`, `flake-parts-lib`
  # and `moduleLocation` from flake-parts and nvf, `name` and `nodes`
  # from colmena, `kubenix` and `parentConfig` from kubenix,
  # `resourceProviderSystem` from NixOps4, and `pkgs`. `hostName` is a
  # name that a configuration passes through `ecosystemArgs`.
  specialArgNames = [
    "osClass"
    "osConfig"
    "darwinConfig"
    "osOptions"
    "utils"
    "hjem-lib"
    "modulesPath"
    "nixosModulesPath"
    "userborn"
    "self"
    "inputs"
    "flake-parts-lib"
    "moduleLocation"
    "name"
    "nodes"
    "kubenix"
    "parentConfig"
    "resourceProviderSystem"
    "pkgs"
    "hostName"
  ];

  # A NixOS module that asks for the argument `name` and whose
  # definitions depend on its value, as a module does that defines
  # options only in a configuration nested in NixOS:
  # `{ osClass, lib, ... }: lib.optionalAttrs (osClass == "nixos") { … }`.
  askingFor =
    name:
    pkgs.lib.setFunctionArgs (
      args:
      pkgs.lib.optionalAttrs (args.${name} == "nixos") {
        caisson.exportNote.structural = "a note of a module that asks for `${name}`";
      }
    ) { ${name} = false; };

  # A structural top configuration on `checksLib` that registers, for each
  # name of `specialArgNames`, the NixOS module `asks-for-<name>`
  # (`askingFor`), and the NixOS module `imports-one-that-asks`, which
  # imports `askingFor "osClass"`. No configuration selects them.
  askingRegistriesTop =
    (core.mkLib (
      checksLibArgs
      // {
        modules = lib: {
          nixos =
            builtins.listToAttrs (
              builtins.map (name: {
                name = "asks-for-${name}";
                value = lib.caisson-core.mkModule "nixos" (_: askingFor name);
              }) specialArgNames
            )
            // {
              imports-one-that-asks = lib.caisson-core.mkModule "nixos" (_: {
                imports = [ (askingFor "osClass") ];
              });
            };
        };
      }
    )).caisson.structural.mkTopConfiguration
      {
        moduleImports = _lib: [ ];
        configModule = { };
      };

  # The default checks of the integrations: a structural top configuration
  # on `hiveLib` that declares a NixOS configuration, a home-manager
  # configuration, a system-manager configuration, a terranix
  # configuration and a flake-parts configuration whose `perSystem`
  # declares the package `hello`.
  defaultChecksTop = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule = minimalNixosBase;
        };
        caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.home-manager;
          configModule = {
            home.username = "alice";
            home.homeDirectory = "/home/alice";
            home.stateVersion = "25.05";
          };
        };
        caisson.children.system-manager.box = lib.caisson.system-manager.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.system-manager;
          configModule.config.system-manager.allowAnyDistro = true;
        };
        caisson.children.terranix.infra = lib.caisson.terranix.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.terranix;
          configModule.config.terraform.required_version = ">= 1.0";
        };
        caisson.children.flake-parts.tools = lib.caisson.flake-parts.mkConfiguration {
          moduleImports = _lib: [ ];
          configModule = {
            perSystem =
              { pkgs, ... }:
              {
                packages.hello = pkgs.runCommand "hello" { } "touch $out";
              };
          };
        };
      };
  };

  # A system-manager configuration that declares a home-manager
  # configuration, whose module writes the `osClass` it is given to a
  # file.
  systemManagerWithHomeManagerTop = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.system-manager.box = lib.caisson.system-manager.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.system-manager;
          configModule =
            { lib, ... }:
            {
              config.system-manager.allowAnyDistro = true;
              config.caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.home-manager;
                configModule =
                  { osClass, ... }:
                  {
                    home.username = "alice";
                    home.homeDirectory = "/home/alice";
                    home.stateVersion = "25.05";
                    home.file.probe.text = osClass;
                  };
              };
            };
        };
      };
  };

  # A structural top configuration with a terranix configuration and a
  # flake-parts configuration, each annotating a check it does not
  # have with `enable = false`: `jsno` beside the default check `json`
  # of the terranix configuration, and `mien` beside the check `mine`
  # under `perSystem` of the flake-parts configuration.
  misnamedDisabledAnnotationTop = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.terranix.infra = lib.caisson.terranix.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.terranix;
          configModule = {
            terraform.required_version = ">= 1.0";
            caisson.checks.jsno.enable = false;
          };
        };
        caisson.children.flake-parts.tools = lib.caisson.flake-parts.mkConfiguration {
          moduleImports = _lib: [ ];
          configModule = {
            perSystem =
              { pkgs, ... }:
              {
                checks.mine = pkgs.runCommand "mine" { } "touch $out";
                caisson.checks.mien.enable = false;
              };
          };
        };
      };
  };

  stubChecksTopWith =
    module:
    let
      lib = checksLib;
    in
    lib.caisson.finalizeTop (
      lib.caisson.integrations.mkModuleConfiguration {
        type = "stub";
        perSystem = true;
        checks =
          { outputs, ... }:
          {
            artifact = {
              derivation = outputs.artifact;
              category = "probe";
              description = "the artifact of the configuration builds";
            };
          };
        checkCategories.probe = {
          description = "a check of the probe integration";
          volatile = true;
        };
        evaluate =
          { lib, manifest }:
          {
            value = lib.evalModules {
              specialArgs = { inherit lib; };
              modules = lib.caisson.integrations.frameworkModules "nixos" { } ++ [ module ];
            };
            outputs.artifact = fixedOutputCheckMarker "stub-artifact-${manifest.system}" { };
          };
      }
    );

  # A NixOS test as `pkgs.testers.runNixOSTest` takes it: the test
  # `probe`, with the node `machine` that logs root in on the console.
  nixosTestModule = {
    name = "probe";
    nodes.machine = {
      services.getty.autologinUser = "root";
    };
    testScript = ''
      machine.wait_for_unit("multi-user.target")
    '';
  };

  # A structural top configuration that declares the test of
  # `nixosTestModule` as the nixos-test configuration `probe`.
  nixosTestTop = checksLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos-test.probe = lib.caisson.nixos-test.mkConfiguration {
          configModule = nixosTestModule;
        };
      };
  };

  # A flake that declares the test of `nixosTestModule` as the
  # nixos-test configuration `probe`, at the top of the flake.
  nixosTestFlake = checksLib.caisson.flake-parts.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos-test.probe = lib.caisson.nixos-test.mkConfiguration {
          configModule = nixosTestModule;
        };
      };
  };

  # A structural top configuration with the NixOS configuration `nas-1`, whose
  # host name is `nas-one`. `nas-1` declares the nixos-test
  # configuration `smoke`. The test names itself after the host name of
  # `nas-1`, which it gets through `nearest.nixos` of its manifest.
  nixosTestInsideNixos = checksLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos.nas-1 = checksNixosConfiguration lib (
          { lib, ... }:
          {
            networking.hostName = "nas-one";
            caisson.children.nixos-test.smoke = lib.caisson.nixos-test.mkConfiguration {
              configModule =
                { lib, ... }:
                {
                  name = lib.caisson-core.evalManifest.nearest.nixos.value.config.networking.hostName;
                  nodes.machine = { };
                  testScript = ''
                    machine.wait_for_unit("multi-user.target")
                  '';
                };
            };
          }
        );
      };
  };

  # A NixOS module that evaluates with no hardware settings beside a
  # facter report: no boot loader and a root file system in memory.
  facterNixosModule = {
    boot.loader.grub.enable = false;
    fileSystems."/" = {
      device = "none";
      fsType = "tmpfs";
    };
    system.stateVersion = "25.05";
  };

  # The outputs of the caisson-facter configuration `probe` of a
  # structural top configuration, with `configModule` as its module.
  facterHardwareOf =
    configModule:
    (hiveLib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.caisson-facter.probe = lib.caisson.caisson-facter.mkConfiguration {
            inherit configModule;
          };
        };
    }).caisson.manifest.children.caisson-facter.probe.outputs;

  # The module of a home-manager configuration for the user `alice`.
  aliceHomeModule = {
    home.username = "alice";
    home.homeDirectory = "/home/alice";
    home.stateVersion = "25.05";
  };

  # A flake-parts top configuration that declares the package `hello`, the
  # NixOS configuration `good`, the home-manager configuration `alice`,
  # the system-manager configuration `box`, and the module `refused`
  # returns for its lib, which declares configurations constructed with
  # an argument caisson refuses.
  refusedArgumentTopWith =
    refused:
    hiveLib.caisson.flake-parts.mkTopConfiguration {
      configModule =
        { lib, ... }:
        {
          imports = [ (refused lib) ];
          systems = [ "x86_64-linux" ];
          caisson.children.nixos.good = lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = minimalNixosBase;
          };
          caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.home-manager;
            configModule = aliceHomeModule;
          };
          caisson.children.system-manager.box = lib.caisson.system-manager.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.system-manager;
            configModule.config.system-manager.allowAnyDistro = true;
          };
          perSystem =
            { pkgs, ... }:
            {
              packages.hello = pkgs.runCommand "hello" { } "touch $out";
            };
        };
    };

  # A flake-parts top configuration whose NixOS configurations each declare
  # the check `smoke` in `caisson.checks`, and whose flake-parts
  # configurations each declare the check `<name>-check` under
  # `perSystem`. The NixOS configuration `good` and the flake-parts
  # configuration `fine` fail nothing. Beside them:
  #
  # - the NixOS configuration `misspelled` defines
  #   `services.opensshh.enable`, an option that does not exist;
  # - the NixOS configuration `refusing` has an assertion that fails;
  # - the NixOS configuration `refused` is constructed with special
  #   arguments that name one caisson supplies;
  # - the flake-parts configuration `sub` defines `misspeled`, an
  #   option that does not exist.
  failingChecksTop = hiveLib.caisson.flake-parts.mkTopConfiguration {
    configModule =
      { lib, ... }:
      let
        smoke =
          { pkgs, ... }:
          {
            caisson.checks.smoke = {
              derivation = pkgs.runCommand "smoke" { } "touch $out";
              category = "build";
            };
          };
        nixos =
          module:
          lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule.imports = [
              minimalNixosBase
              smoke
              module
            ];
          };
        flakeParts =
          name: module:
          lib.caisson.flake-parts.mkConfiguration {
            configModule = {
              imports = [ module ];
              perSystem =
                { pkgs, ... }:
                {
                  checks."${name}-check" = pkgs.runCommand "${name}-check" { } "touch $out";
                };
            };
          };
      in
      {
        systems = [ "x86_64-linux" ];
        caisson.children.nixos = {
          good = nixos { };
          misspelled = nixos { services.opensshh.enable = true; };
          refusing = nixos {
            assertions = [
              {
                assertion = false;
                message = "refusing is refused";
              }
            ];
          };
          refused = lib.caisson.nixos.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule.imports = [
              minimalNixosBase
              smoke
            ];
            ecosystemArgs.specialArgs.lib = lib;
          };
        };
        caisson.children.flake-parts = {
          fine = flakeParts "fine" { };
          sub = flakeParts "sub" { misspeled = 1; };
        };
      };
  };

  # A structural top configuration with configurations that fail when their
  # values are read, beside the NixOS configuration `good`:
  #
  # - the NixOS configuration `typo` defines `services.opensshh.enable`,
  #   an option that does not exist, and declares the home-manager
  #   configuration `alice`;
  # - the NixOS configuration `refusing` declares the home-manager
  #   configuration `bob`, whose assertion fails;
  # - the system-manager configuration `box` has an assertion that
  #   fails.
  failingConfigurationsTop = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      let
        homeManagerConfiguration =
          module:
          lib.caisson.home-manager.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.home-manager;
            configModule = {
              imports = [ module ];
              home.stateVersion = "25.05";
            };
          };
        nixosConfiguration =
          module:
          lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = {
              imports = [
                minimalNixosBase
                module
              ];
            };
          };
      in
      {
        caisson.children.nixos = {
          good = nixosConfiguration { };
          typo = nixosConfiguration {
            services.opensshh.enable = true;
            users.users.alice.isNormalUser = true;
            caisson.children.home-manager.alice = homeManagerConfiguration { };
          };
          refusing = nixosConfiguration {
            users.users.bob.isNormalUser = true;
            caisson.children.home-manager.bob = homeManagerConfiguration {
              assertions = [
                {
                  assertion = false;
                  message = "bob is refused";
                }
              ];
            };
          };
        };
        caisson.children.system-manager.box = lib.caisson.system-manager.mkConfiguration {
          ecosystemSrc = dependencies: dependencies.system-manager;
          configModule = {
            system-manager.allowAnyDistro = true;
            assertions = [
              {
                assertion = false;
                message = "box is refused";
              }
            ];
          };
        };
      };
  };

  # A top configuration of the registered world with the NixOS configuration
  # `good` and, beside it, a configuration of each integration whose
  # module misspells an option, `bogusOption`. Each takes the module
  # registered for its integration.
  misspelledInEveryIntegrationTop = registeredLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      let
        misspelled =
          integration: module:
          lib.caisson.${integration}.mkConfiguration {
            configModule = {
              imports = [ module ];
              bogusOption.x = 1;
            };
          };
        registered = integration: misspelled integration lib.caisson.configs.${integration}.registered;
        refused = {
          assertion = false;
          message = "refused";
        };
        # A configuration of `integration` with its registered module and
        # a module that fails an assertion, under `path` of `assertions`.
        refusing =
          integration: path:
          lib.caisson.${integration}.mkConfiguration {
            configModule = {
              imports = [ lib.caisson.configs.${integration}.registered ];
            }
            // lib.setAttrByPath path [ refused ];
          };
      in
      {
        caisson.children.nixos = {
          good = lib.caisson.nixos.mkConfiguration { configModule = minimalNixosBase; };
          misspelled-nixos = registered "nixos";
          misspelled-nixos-minimal = misspelled "nixos-minimal" minimalNixosBase;
        };
        caisson.children.home-manager = {
          misspelled-home-manager = registered "home-manager";
          misspelled-home-manager-minimal = misspelled "home-manager-minimal" lib.caisson.configs.home-manager.registered;
        };
        caisson.children.hjem = {
          misspelled-hjem = registered "hjem";
          refusing-hjem = refusing "hjem" [ "assertions" ];
        };
        caisson.children.structural.misspelled-structural = registered "structural";
        caisson.children.flake-parts.misspelled-flake-parts = registered "flake-parts";
        caisson.children.caisson-colmena.colmenaHive = registered "caisson-colmena";
        caisson.children.caisson-disko = {
          misspelled-caisson-disko = registered "caisson-disko";
          refusing-caisson-disko = refusing "caisson-disko" [ "assertions" ];
        };
        caisson.children.disko.misspelled-disko = registered "disko";
        caisson.children.caisson-facter.misspelled-caisson-facter = registered "caisson-facter";
        caisson.children.terranix.misspelled-terranix = registered "terranix";
        caisson.children.system-manager.misspelled-system-manager = registered "system-manager";
        caisson.children.treefmt-nix.formatter = registered "treefmt-nix";
        caisson.children.nvf.misspelled-nvf = registered "nvf";
        caisson.children.nixvim = {
          misspelled-nixvim = registered "nixvim";
          refusing-nixvim = refusing "nixvim" [ "assertions" ];
        };
        caisson.children.nemacs.misspelled-nemacs = registered "nemacs";
        caisson.children.nix-topology.topology = registered "nix-topology";
        caisson.children.kubenix.misspelled-kubenix = registered "kubenix";
        caisson.children.nixidy = {
          misspelled-nixidy = registered "nixidy";
          refusing-nixidy = refusing "nixidy" [
            "nixidy"
            "assertions"
          ];
        };
        caisson.children.nixos-test.misspelled-nixos-test = registered "nixos-test";
        caisson.children.nix-unit.misspelled-nix-unit = misspelled "nix-unit" {
          tests = ./misspelled/nix-unit-tests.nix;
        };
        # A NixOS host, which misspells nothing, holding a caisson-microvm
        # configuration and a microvm configuration that each misspell an
        # option.
        caisson.children.nixos.microvm-host = lib.caisson.nixos.mkConfiguration {
          extraModuleImports = lib: [ lib.caisson.modules.nixos."caisson/microvm-host" ];
          configModule =
            { lib, ... }:
            {
              imports = [ minimalNixosBase ];
              caisson.children.caisson-microvm.misspelled-caisson-microvm =
                lib.caisson.caisson-microvm.mkConfiguration
                  {
                    configModule =
                      { lib, ... }:
                      {
                        bogusOption.x = 1;
                        caisson.children.nixos.guest = lib.caisson.nixos.mkConfiguration {
                          configModule = cloudHypervisorGuest;
                        };
                      };
                  };
              caisson.children.nixos.misspelled-microvm = misspelled "microvm" upstreamMicrovmGuest;
            };
        };
      };
  };

  # A top configuration of the registered world with the NixOS configuration
  # `good` and, beside it, configurations whose package set selection
  # fails: a home-manager configuration, a configuration of
  # home-manager's minimal evaluator, a hjem configuration, a terranix
  # configuration, and a nixidy configuration in the top configuration, and a
  # home-manager configuration and a hjem configuration nested in the
  # NixOS configuration `host`.
  failingPkgSetTop = registeredLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      let
        failing =
          integration: constructor:
          lib.caisson.${constructor}.mkConfiguration {
            defaultPkgs = _pkgSets: throw "no package set";
            configModule = lib.caisson.configs.${integration}.registered;
          };
      in
      {
        caisson.children.nixos = {
          good = lib.caisson.nixos.mkConfiguration { configModule = minimalNixosBase; };
          host = lib.caisson.nixos.mkConfiguration {
            configModule = {
              imports = [ minimalNixosBase ];
              caisson.children.home-manager.alice = failing "home-manager" "home-manager";
              caisson.children.hjem.alice = failing "hjem" "hjem";
            };
          };
        };
        caisson.children.home-manager = {
          failing-home-manager = failing "home-manager" "home-manager";
          failing-home-manager-minimal = failing "home-manager" "home-manager-minimal";
        };
        caisson.children.hjem.failing-hjem = failing "hjem" "hjem";
        caisson.children.terranix.failing-terranix = failing "terranix" "terranix";
        caisson.children.nixidy.failing-nixidy = failing "nixidy" "nixidy";
      };
  };

  # The NixOS configuration `good` on the package set `default`, beside
  # the NixOS configuration `on-refusing` on the set of the package
  # config `refusing`, whose assertion fails, and the NixOS
  # configuration `on-misspelled` on the set of the package config
  # `misspelled`, which misspells an option under `caisson.nixpkgs`.
  refusingPackageConfigTop =
    let
      lib = core.mkLib (
        hiveLibArgs
        // {
          pkgSets =
            lib:
            declaresPkgs.pkgSets lib
            // {
              refusing = lib.caisson.nixpkgs.mkConfiguration {
                configModule.assertions = [
                  {
                    assertion = false;
                    message = "the package config is refused";
                  }
                ];
              };
              misspelled = lib.caisson.nixpkgs.mkConfiguration {
                configModule.caisson.nixpkgs.extraOverlay = [ ];
              };
            };
        }
      );
    in
    lib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.nixos = {
            good = lib.caisson.nixos.mkConfiguration { configModule = minimalNixosBase; };
            on-refusing = lib.caisson.nixos.mkConfiguration {
              defaultPkgs = sets: sets.refusing;
              configModule = minimalNixosBase;
            };
            on-misspelled = lib.caisson.nixos.mkConfiguration {
              defaultPkgs = sets: sets.misspelled;
              configModule = minimalNixosBase;
            };
          };
        };
    };

  # The nix-darwin configuration `good` beside a nix-darwin configuration
  # that misspells an option and one whose assertion fails, over the
  # composition of tests/darwin-system.
  failingDarwinTop =
    let
      probe = import ../darwin-system {
        inherit inputs;
        pkgs = darwinPkgs;
      };
    in
    probe.lib.caisson.structural.mkTopConfiguration {
      moduleImports = _lib: [ ];
      configModule =
        { lib, ... }:
        {
          caisson.children.nix-darwin = {
            good = lib.caisson.nix-darwin.mkConfiguration { configModule = probe.baseModule; };
            misspelled = lib.caisson.nix-darwin.mkConfiguration {
              configModule = {
                imports = [ probe.baseModule ];
                bogusOption.x = 1;
              };
            };
            refusing = lib.caisson.nix-darwin.mkConfiguration {
              configModule = {
                imports = [ probe.baseModule ];
                assertions = [
                  {
                    assertion = false;
                    message = "refused";
                  }
                ];
              };
            };
          };
        };
    };

  # The NixOS configuration `good` beside an upstream colmena hive, as
  # the colmena integration takes it, whose node misspells an option.
  misspelledUpstreamHiveTop = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos.good = lib.caisson.nixos.mkConfiguration {
          configModule = minimalNixosBase;
        };
        caisson.children.colmena.colmenaHive = lib.caisson.colmena.mkConfiguration {
          hive = {
            meta.nixpkgs = pkgs;
            alpha = {
              imports = [ minimalNixosBase ];
              bogusOption.x = 1;
            };
          };
        };
      };
  };

  # The NixOS configuration `good` beside a NixOps4 root, as the
  # nixops4 integration takes it, whose member `address` misspells an
  # option.
  misspelledNixops4Top = hiveLib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.children.nixos.good = lib.caisson.nixos.mkConfiguration {
          configModule = minimalNixosBase;
        };
        caisson.children.nixops4.nixops4 = lib.caisson.nixops4.mkConfiguration {
          configModule.imports = [
            nixops4UpstreamRoot
            { members.address.bogusOption.x = 1; }
          ];
        };
      };
  };

  # The registered world, with the module `class-probe`
  # (tests/pinned-world/class-probe) registered and added to the default
  # selection of the class of every integration of the composition.
  # Every configuration of the world takes its default selection, so
  # each exports the `_class` its modules see. Beside the registered
  # configurations are a configuration of each integration the
  # registered world has none of, other than nix-darwin and NixOps4,
  # whose probes compose on another library or are finalized with
  # arguments. The module `checks-probe`
  # (tests/pinned-world/class-probe) is added to the same selections. The package config `class-probe` defines the free-form
  # config value `classProbe` as the `_class` its modules see.
  classProbeLib = core.mkLib (
    hiveLibArgs
    // {
      name = "pinned-world";
      configs = lib: lib.caisson-core.mkModules ./configs;
      modules = lib: lib.caisson-core.mkModules ./class-probe;
      pkgSets =
        lib:
        hiveLibArgs.pkgSets lib
        // {
          class-probe = lib.caisson.nixpkgs.mkConfiguration {
            configModule =
              { _class, ... }:
              {
                classProbe = _class;
              };
          };
        };
    }
  );
  classProbeWorld = classProbeLib.caisson.structural.mkTopConfiguration {
    configModule =
      { lib, ... }:
      {
        imports = [ lib.caisson.configs.structural.pinned-world ];
        caisson.children.home-manager.minimal = lib.caisson.home-manager-minimal.mkConfiguration {
          configModule = lib.caisson.configs.home-manager.registered;
        };
        caisson.children.nix-unit.registered = lib.caisson.nix-unit.mkConfiguration {
          configModule.tests = ./misspelled/nix-unit-tests.nix;
        };
        caisson.children.colmena.colmenaHive = lib.caisson.colmena.mkConfiguration {
          hive = upstreamHive;
        };
        caisson.children.nixos.microvm-host = lib.caisson.nixos.mkConfiguration {
          extraModuleImports = lib: [ lib.caisson.modules.nixos."caisson/microvm-host" ];
          configModule =
            { lib, ... }:
            {
              imports = [ minimalNixosBase ];
              caisson.children.caisson-microvm.pool = lib.caisson.caisson-microvm.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.guest = lib.caisson.nixos.mkConfiguration {
                      configModule = cloudHypervisorGuest;
                    };
                  };
              };
              caisson.children.nixos.upstream = lib.caisson.microvm.mkConfiguration {
                configModule = upstreamMicrovmGuest;
              };
            };
        };
        caisson.forChildren.extraDefaultModuleImports = builtins.listToAttrs (
          builtins.map (integration: {
            name = lib.caisson.${integration}.class;
            value = lib: [
              lib.caisson.modules.generic.class-probe
              lib.caisson.modules.generic.checks-probe
            ];
          }) (lib.caisson.integrations.integrationsOfLib lib)
        );
      };
  };

  # The manifests at the root of the class probe: the top configuration of
  # `classProbeWorld`, a top configuration holding a nix-darwin configuration
  # over the composition of tests/darwin-system, and the root
  # composites of two NixOps4 roots, each finalized as NixOps4
  # finalizes it. Every configuration below them imports the module
  # `class-probe`.
  classProbeRoots =
    let
      # The module `class-probe` as a module, for the configurations
      # that import it themselves.
      probe = import ./class-probe/generic/class-probe { };
      darwin = import ../darwin-system {
        inherit inputs extraDependencies extraEcosystemSrc;
        pkgs = darwinPkgs;
      };
      darwinTop = darwin.lib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.nix-darwin.probe = lib.caisson.nix-darwin.mkConfiguration {
              configModule.imports = [
                darwin.baseModule
                probe
              ];
            };
          };
      };
    in
    [
      classProbeWorld.caisson.manifest
      darwinTop.caisson.manifest
      (nixops4RootManifest (
        nixops4UpstreamTopWith { } [
          nixops4UpstreamRoot
          probe
        ]
      ))
      (nixops4RootManifest (
        nixops4TopWith {
          root = probe;
          resources.probe = probe;
        } { probe = minimalNixosBase; }
      ))
    ];

  # The messages of the failed assertions of the system-manager
  # configuration `box` made with the module `extra`. The system of a
  # system-manager configuration with a failed assertion fails when it
  # is read, so a check of `box` carries the messages as its
  # description, which the check record of the top configuration holds.
  systemManagerFailedAssertionsWith =
    extra:
    let
      top = hiveLib.caisson.structural.mkTopConfiguration {
        moduleImports = _lib: [ ];
        configModule =
          { lib, ... }:
          {
            caisson.children.system-manager.box = lib.caisson.system-manager.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.system-manager;
              configModule =
                { config, ... }:
                {
                  imports = [ extra ];
                  system-manager.allowAnyDistro = true;
                  caisson.checks.failed-assertions = {
                    derivation = pkgs.hello;
                    category = "build";
                    description = builtins.toJSON (
                      builtins.map (assertion: assertion.message) (
                        builtins.filter (assertion: !assertion.assertion) config.assertions
                      )
                    );
                  };
                };
            };
          };
      };
      record = top.caisson.manifest.checkRecord.x86_64-linux;
      name = builtins.head (
        builtins.filter (name: pkgs.lib.hasSuffix "failed-assertions" name) (builtins.attrNames record)
      );
    in
    builtins.fromJSON record.${name}.description;

  results = {

    # Every configuration gives its modules the class of its integration
    # as `_class`, whether caisson calls `evalModules` or the evaluator
    # of the integration does.
    everyIntegrationGivesItsModulesItsClass =
      let
        manifests = builtins.concatMap manifestsOf classProbeRoots;
        seen = builtins.listToAttrs (
          builtins.concatMap (
            manifest:
            let
              classes = builtins.attrNames (
                ((manifest.outputs or { }).exports or { }).modules.class-probe or { }
              );
            in
            if classes == [ ] then
              [ ]
            else
              [
                {
                  name = "${manifest.type}.${toString manifest.name}";
                  value = classes;
                }
              ]
          ) manifests
        );
        classOf = integration: [ classProbeLib.caisson.${integration}.class ];
      in
      seen == {
        "caisson-colmena.registered" = classOf "caisson-colmena";
        "caisson-disko.registered" = classOf "caisson-disko";
        "caisson-facter.registered" = classOf "caisson-facter";
        "caisson-microvm.pool" = classOf "caisson-microvm";
        "caisson-nixops4-composite.nixops4" = classOf "caisson-nixops4-composite";
        "caisson-nixops4-resource.probe" = classOf "caisson-nixops4-resource";
        "colmena.colmenaHive" = classOf "colmena";
        "disko.registered" = classOf "disko";
        "flake-parts.registered" = classOf "flake-parts";
        "hjem.registered" = classOf "hjem";
        "home-manager.minimal" = classOf "home-manager-minimal";
        "home-manager.registered" = classOf "home-manager";
        "kubenix.registered" = classOf "kubenix";
        "nemacs.registered" = classOf "nemacs";
        "nix-darwin.probe" = classOf "nix-darwin";
        "nix-topology.registered" = classOf "nix-topology";
        "nix-unit.registered" = classOf "nix-unit";
        "nixidy.registered" = classOf "nixidy";
        "nixops4.nixops4" = classOf "nixops4";
        "nixos-test.registered" = classOf "nixos-test";
        "nixos.alpha" = classOf "nixos";
        "nixos.beta" = classOf "nixos";
        "nixos.given-an-entry" = classOf "nixos-minimal";
        "nixos.guest" = classOf "nixos";
        "nixos.microvm-host" = classOf "nixos";
        "nixos.minimal" = classOf "nixos-minimal";
        "nixos.registered" = classOf "nixos";
        "nixos.upstream" = classOf "microvm";
        "nixvim.registered" = classOf "nixvim";
        "nvf.registered" = classOf "nvf";
        "structural.registered" = classOf "structural";
        "system-manager.registered" = classOf "system-manager";
        "terranix.registered" = classOf "terranix";
        "treefmt-nix.registered" = classOf "treefmt-nix";
      }
      &&
        classProbeLib.caisson.nixpkgs.pkgSets.class-probe.children.nixpkgs.x86_64-linux.value.config.classProbe
        == classProbeLib.caisson.nixpkgs.class
      # Every integration of the composition, a name under `caisson`
      # with a class and a constructor, has a configuration above, or is
      # nixpkgs, whose package config is probed.
      &&
        builtins.filter (
          name:
          let
            value = classProbeLib.caisson.${name};
          in
          builtins.isAttrs value && value ? class && value ? mkConfiguration
        ) (builtins.attrNames classProbeLib.caisson) == [
          "caisson-colmena"
          "caisson-disko"
          "caisson-facter"
          "caisson-microvm"
          "caisson-nixops4-composite"
          "caisson-nixops4-resource"
          "colmena"
          "disko"
          "flake-parts"
          "hjem"
          "home-manager"
          "home-manager-minimal"
          "kubenix"
          "microvm"
          "nemacs"
          "nix-darwin"
          "nix-topology"
          "nix-unit"
          "nixidy"
          "nixops4"
          "nixos"
          "nixos-minimal"
          "nixos-test"
          "nixpkgs"
          "nixvim"
          "nvf"
          "structural"
          "system-manager"
          "terranix"
          "treefmt-nix"
        ];

    # Every integration refuses an ecosystem source of the wrong kind,
    # for each key it reads, and the refusal stays in the configuration
    # that reads the key. For each key a configuration of the class
    # probe records under `ecosystems`, the class probe is read again
    # with that key given the directory tests/pinned-world/class-probe,
    # which holds the files of no ecosystem and publishes no attribute.
    # Each configuration that reads the key is refused there: its value
    # fails with an error `tryEval` catches, or it sits inside a
    # configuration that is. A source an integration does not check
    # fails with an error of Nix, such as a path that does not exist,
    # which `tryEval` does not catch, and the suite fails with it.
    everyIntegrationRefusesAnEcosystemSourceOfTheWrongKind =
      let
        # Every manifest below `manifest`, each with a path that names
        # it among the configurations of the same roots, and whether
        # listing its child configurations threw. The child
        # configurations of one whose listing threw are not listed.
        entriesOf =
          path: manifest:
          let
            listed = builtins.tryEval (
              let
                children = manifest.children or { };
              in
              builtins.deepSeq (builtins.mapAttrs (
                _: byName:
                builtins.mapAttrs (
                  _: value: if (value._type or null) == "caisson-manifest" then null else builtins.attrNames value
                ) byName
              ) children) children
            );
            childEntries =
              if !listed.success then
                [ ]
              else
                builtins.concatMap (
                  kind:
                  builtins.concatMap (
                    name:
                    let
                      value = listed.value.${kind}.${name};
                    in
                    if (value._type or null) == "caisson-manifest" then
                      entriesOf "${path}/${kind}.${name}" value
                    else
                      builtins.concatMap (system: entriesOf "${path}/${kind}.${name}.${system}" value.${system}) (
                        builtins.attrNames value
                      )
                  ) (builtins.attrNames listed.value.${kind})
                ) (builtins.attrNames listed.value);
          in
          [
            {
              inherit path manifest;
              listingRefused = !listed.success;
            }
          ]
          ++ childEntries;
        rootEntriesOf =
          roots:
          builtins.concatLists (
            builtins.genList (i: entriesOf "${toString i}" (builtins.elemAt roots i)) (builtins.length roots)
          );

        recorded = rootEntriesOf classProbeRoots;
        # The keys the configurations record, but the library's own.
        keys = pkgs.lib.unique (
          builtins.concatMap (
            entry:
            builtins.filter (key: key != "nixpkgs-lib") (builtins.attrNames (entry.manifest.ecosystems or { }))
          ) recorded
        );

        # The class probe with `key` given the source of the wrong kind.
        rootsWithWrongKind =
          key:
          (import ./. {
            inherit inputs pkgs;
            extraDependencies.wrong-kind = ./class-probe;
            extraEcosystemSrc = dependencies: { ${key} = dependencies.wrong-kind; };
          }).classProbeRoots;

        # The paths of the configurations that read `key` and are not
        # refused when it is given the source of the wrong kind.
        unrefusedFor =
          key:
          let
            entries = rootEntriesOf (rootsWithWrongKind key);
            byPath = builtins.listToAttrs (
              builtins.map (entry: {
                name = entry.path;
                value = entry;
              }) entries
            );
            refused = entry: !(builtins.tryEval (builtins.seq entry.manifest.value true)).success;
            # Whether the configuration at `path`, or one it sits
            # inside, is refused.
            refusedAt =
              path:
              if byPath ? ${path} then
                refused byPath.${path}
              else
                let
                  parts = pkgs.lib.splitString "/" path;
                in
                builtins.length parts > 1 && refusedAt (builtins.concatStringsSep "/" (pkgs.lib.init parts));
          in
          builtins.map (entry: entry.path) (
            builtins.filter (
              entry: (entry.manifest.ecosystems or { }) ? ${key} && !refusedAt entry.path
            ) recorded
          );
        unrefused = builtins.listToAttrs (
          builtins.map (key: {
            name = key;
            value = unrefusedFor key;
          }) keys
        );
        # The paths of the configurations that fail with `key` given
        # the source of the wrong kind though they do not read it:
        # their child configurations cannot be listed, or their
        # exports cannot be read.
        widenedFor =
          key:
          builtins.map (entry: entry.path) (
            builtins.filter (
              entry:
              !((entry.manifest.ecosystems or { }) ? ${key})
              && (
                entry.listingRefused
                || !(builtins.tryEval (
                  builtins.deepSeq (((entry.manifest.outputs or { }).exports or { }).modules.class-probe or { }) true
                )).success
              )
            ) (rootEntriesOf (rootsWithWrongKind key))
          );
        widened = builtins.listToAttrs (
          builtins.map (key: {
            name = key;
            value = widenedFor key;
          }) keys
        );
      in
      # Every key the class probe reads is among them.
      includesAll [
        "colmena"
        "disko"
        "flake-parts"
        "hjem"
        "home-manager"
        "kubenix"
        "microvm"
        "nix-darwin"
        "nix-topology"
        "nixidy"
        "nixops4"
        "nixos"
        "nixpkgs"
        "nixvim"
        "nvf"
        "system-manager"
        "terranix"
        "treefmt-nix"
      ] keys
      && builtins.all (paths: paths == [ ]) (builtins.attrValues unrefused)
      && builtins.all (paths: paths == [ ]) (builtins.attrValues widened);

    # Every configuration whose evaluation result has a system reads
    # `caisson.checks`, whether caisson calls `evalModules` or the
    # evaluator of the integration does. The module `checks-probe`
    # declares a check, declares another check and turns it off, and
    # turns off the checks the configuration records without it
    # (tests/pinned-world/class-probe-checks.nix). Each configuration
    # with a system records the three, and the top configuration gathers the
    # check `checks-probe` of each and none of the checks turned off.
    everyIntegrationHonorsCaissonChecks =
      let
        recorded = import ./class-probe-checks.nix;
        # The configurations with a system, other than the top configuration,
        # whose parent is the manifest of the library. A configuration
        # whose evaluation result has no system declares the check
        # `evaluation` alone, for each system in force where it is
        # declared.
        withSystem = builtins.filter (
          manifest:
          (manifest.checks or { }) != { }
          && builtins.attrNames (manifest.checks.x86_64-linux or { }) != [ "evaluation" ]
          && (manifest.parent.type or "lib") != "lib"
        ) (manifestsOf classProbeWorld.caisson.manifest);
        keyOf = manifest: "${manifest.type}.${toString manifest.name}";
        checksOf = manifest: manifest.checks.x86_64-linux;
        honored =
          manifest:
          let
            checks = checksOf manifest;
          in
          checks.checks-probe.enable
          && !checks.checks-probe-off.enable
          && builtins.all (name: !checks.${name}.enable) recorded.${keyOf manifest};
        gathered = builtins.map (entry: entry.from.check) (
          builtins.attrValues classProbeWorld.caisson.manifest.checkRecord.x86_64-linux
        );
        turnedOff = [ "checks-probe-off" ] ++ builtins.concatLists (builtins.attrValues recorded);
      in
      pkgs.lib.unique (builtins.sort builtins.lessThan (builtins.map keyOf withSystem))
      == builtins.attrNames recorded
      && builtins.all honored withSystem
      &&
        builtins.length (builtins.filter (check: check == "checks-probe") gathered)
        == builtins.length withSystem
      && !builtins.any (check: builtins.elem check turnedOff) gathered;

    # A terranix or a nixidy configuration holds the configurations its
    # modules declare. Their evaluators return no options, and caisson
    # reads the configurations from the options under `caisson`, which
    # the integrations pass through the configuration. Each declares
    # the structural configuration `inner`.
    terranixAndNixidyHoldConfigurations =
      let
        inner =
          { lib, ... }:
          {
            caisson.children.structural.inner = lib.caisson.structural.mkConfiguration {
              configModule = { };
            };
          };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.terranix.infra = lib.caisson.terranix.mkConfiguration {
                configModule = {
                  imports = [ inner ];
                  resource.null_resource.infra = { };
                };
              };
              caisson.children.nixidy.apps = lib.caisson.nixidy.mkConfiguration {
                configModule = {
                  imports = [ inner ];
                  nixidy.target.repository = "https://example.com/manifests.git";
                  nixidy.target.branch = "main";
                };
              };
            };
        };
        innerOf =
          manifest:
          builtins.filter (child: child.type == "structural" && child.name == "inner") (
            builtins.tail (manifestsOf manifest)
          );
        parents = builtins.filter (manifest: manifest.type == "terranix" || manifest.type == "nixidy") (
          manifestsOf top.caisson.manifest
        );
        withInner = builtins.filter (manifest: innerOf manifest != [ ]) parents;
      in
      builtins.sort builtins.lessThan (pkgs.lib.unique (builtins.map (manifest: manifest.type) withInner))
      == [
        "nixidy"
        "terranix"
      ];

    # terranix merges `_meta`, the metadata it passes through, as
    # `anything`, and a read through that merge evaluates each value
    # beside the one read. caisson's options pass through `_meta`
    # unmerged, so a terranix configuration evaluates no more of the
    # configurations it holds than a structural configuration does.
    #
    # A package set selection that fails fails the configuration that
    # makes it alone where a terranix configuration holds that
    # configuration. The package set selection of `inner` throws, and
    # the terranix configurations `ok` and `outer` and their checks
    # evaluate.
    aFailingPkgSetSelectionNestedInTerranixFailsItsConfigurationAlone =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.terranix.ok = lib.caisson.terranix.mkConfiguration {
                configModule.resource.null_resource.ok = { };
              };
              caisson.children.terranix.outer = lib.caisson.terranix.mkConfiguration {
                configModule = {
                  resource.null_resource.outer = { };
                  caisson.children.terranix.inner = lib.caisson.terranix.mkConfiguration {
                    defaultPkgs = _pkgSets: throw "no package set";
                    configModule.resource.null_resource.inner = { };
                  };
                };
              };
            };
        };
        checks = top.checks.x86_64-linux;
        fails = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
      in
      builtins.attrNames top.terranixConfigurations == [
        "inner"
        "ok"
        "outer"
      ]
      && builtins.isString top.terranixConfigurations.ok.drvPath
      && builtins.isString top.terranixConfigurations.outer.drvPath
      && fails top.terranixConfigurations.inner.drvPath
      && builtins.isString checks."ok/json".drvPath
      && builtins.isString checks."outer/json".drvPath
      && fails checks."outer/inner/json".drvPath;

    # `caisson.forChildren.defaultPkgs` of a terranix configuration
    # selects the package set of the configurations it holds, and the
    # selected set is the set itself: a read of one of its packages
    # evaluates no other package.
    terranixForChildrenDefaultPkgsSelectsTheSetOfItsChildren =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.terranix.outer = lib.caisson.terranix.mkConfiguration {
                configModule = {
                  caisson.forChildren.defaultPkgs = pkgSets: pkgSets.default;
                  caisson.children.terranix.inner = lib.caisson.terranix.mkConfiguration {
                    configModule =
                      { pkgs, ... }:
                      {
                        output.probe.value = pkgs.pinnedWorldProbe;
                      };
                  };
                };
              };
            };
        };
      in
      top.terranixConfigurations.inner.passthru.config.output.probe.value
      == "the set the composition declares";

    # terranix configurations nest to any depth: twelve levels, each
    # holding the next, in a composition that declares no
    # home-manager, so the composed library's `hm` throws where it is
    # read. The innermost configuration evaluates, and each level has
    # its check `json`.
    terranixConfigurationsNestTwelveLevelsDeep =
      let
        lib = core.mkLib (
          hiveLibArgs
          // {
            dependencies = { inherit (inputs) nixpkgs terranix; };
          }
        );
        levels = 12;
        chain =
          lib: depth:
          if depth == 0 then
            { resource.null_resource.leaf = { }; }
          else
            {
              caisson.children.terranix."t${toString depth}" = lib.caisson.terranix.mkConfiguration {
                configModule = { lib, ... }: chain lib (depth - 1);
              };
            };
        top = lib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule = { lib, ... }: chain lib levels;
        };
        checks = top.checks.x86_64-linux;
      in
      !(builtins.tryEval lib.hm).success
      && builtins.length (builtins.attrNames top.terranixConfigurations) == levels
      && top.terranixConfigurations.t1.passthru.config.resource.null_resource ? leaf
      &&
        builtins.length (builtins.filter (pkgs.lib.hasSuffix "json") (builtins.attrNames checks)) == levels
      && checks ? "t11/t10/t9/t8/t7/t6/t5/t4/t3/t2/t1/json"
      && builtins.all (name: builtins.isString checks.${name}.drvPath) (builtins.attrNames checks);

    # Each NixOS module caisson registers evaluates with what it
    # imports. The modules are read from the registry, as a flake that
    # lists caisson in `projects` has them.
    aNixosModuleImportsWhatDeclaresItsCaissonOptions =
      let
        evaluates =
          registry: name:
          builtins.isString
            (nixosSystemFromOnly registry."caisson/${name}").config.system.build.toplevel.drvPath;
      in
      evaluates hiveLib.caisson.modules.nixos "default"
      && builtins.all (evaluates hiveLib.caisson.modules.generic) [
        "home-manager-activation"
        "activation-marker"
      ];

    # A user who is not on caisson imports a module from the `modules`
    # output of a caisson flake into a NixOS configuration that
    # `nixosSystem` of nixpkgs evaluates. That NixOS configuration is
    # evaluated on the library of nixpkgs.
    #
    # The flake `publisher` registers the module from
    # tests/pinned-world/modules and publishes it as
    # `modules.nixos.published`. The NixOS configuration builds, and the
    # file that the module writes shows two things. The module read the
    # library of `publisher` through `closure-lib`. The `lib` that
    # `nixosSystem` gave the module has no `caisson`.
    aPublishedModuleEvaluatesUnderPlainNixosSystem =
      let
        publisher =
          (core.mkLib (
            hiveLibArgs
            // {
              name = "publisher";
              modules = lib: lib.caisson-core.mkModules ./modules;
            }
          )).caisson.flake-parts.mkTopConfiguration
            { configModule = { }; };
        evaluated = inputs.nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [
            minimalNixosBase
            publisher.modules.nixos.published
          ];
        };
        written = builtins.fromJSON evaluated.config.environment.etc."pinned-world/published.json".text;
      in
      !(inputs.nixpkgs.lib ? caisson)
      && builtins.attrNames publisher.modules.nixos == [ "published" ]
      &&
        written == {
          definedIn = "publisher";
          evaluatorLibHasCaisson = false;
        }
      && builtins.isString evaluated.config.system.build.toplevel.drvPath;

    # A NixOS configuration whose module collection comes from the
    # nixpkgs flake gets what `nixosSystem` of that flake adds: the
    # version and revision of the flake, `nixpkgs` in the flake
    # registry and `nixpkgs=flake:nixpkgs` in `nix.nixPath`. It builds
    # the system `nixosSystem` builds from the same module. A guest of
    # the microvm integration and a guest nested in a caisson-microvm
    # configuration get the same version and registry.
    aNixosConfigurationFromAFlakeGetsWhatNixosSystemAdds =
      let
        module = {
          imports = [ minimalNixosBase ];
          networking.hostName = "probe";
        };
        configured =
          (hiveLib.caisson.nixos.mkTopConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = module;
          }).config;
        upstream =
          (inputs.nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            modules = [ module ];
          }).config;
        settingsOf = config: {
          inherit (config.system.nixos) version revision;
          registry = config.nix.registry.nixpkgs.to;
          inherit (config.nix) nixPath;
          source = config.nixpkgs.flake.source;
        };
        guests = builtins.map (name: microvmHostTop.nixosConfigurations.${name}.config) [
          "upstream"
          "a"
        ];
      in
      settingsOf configured == settingsOf upstream
      && upstream.system.nixos.revision == inputs.nixpkgs.rev
      && builtins.elem "nixpkgs=flake:nixpkgs" configured.nix.nixPath
      && configured.system.build.toplevel.drvPath == upstream.system.build.toplevel.drvPath
      && builtins.all (
        guest:
        guest.system.nixos.version == upstream.system.nixos.version
        && guest.nix.registry.nixpkgs.to == upstream.nix.registry.nixpkgs.to
      ) guests;

    # A NixOS configuration whose module collection comes from a source
    # that is not a flake, a fetched tree as npins hands one over or a
    # store path, gets nothing `nixosSystem` adds from a flake: it is
    # the configuration eval-config evaluates from the same module, with
    # no revision, no flake registry entry and the `nix.nixPath` of
    # channels.
    aNixosConfigurationFromASourceThatIsNotAFlakeGetsNothingFromAFlake =
      let
        module = {
          imports = [ minimalNixosBase ];
          networking.hostName = "probe";
        };
        configuredFrom =
          ecosystemSrc:
          (hiveLib.caisson.nixos.mkTopConfiguration {
            inherit ecosystemSrc;
            configModule = module;
          }).config;
        upstream =
          (import "${inputs.nixpkgs}/nixos/lib/eval-config.nix" {
            system = "x86_64-linux";
            modules = [ module ];
          }).config;
        sameAsUpstream =
          config:
          config.nixpkgs.flake.source == null
          && config.system.nixos.revision == null
          && !(config.nix.registry ? nixpkgs)
          && config.nix.nixPath == upstream.nix.nixPath
          && config.system.nixos.version == upstream.system.nixos.version
          && config.system.build.toplevel.drvPath == upstream.system.build.toplevel.drvPath;
      in
      upstream.nixpkgs.flake.source == null
      && sameAsUpstream (
        configuredFrom (dependencies: {
          inherit (dependencies.nixpkgs) outPath;
        })
      )
      && sameAsUpstream (configuredFrom (dependencies: dependencies.nixpkgs.outPath));

    composesTheCaissonLibrary =
      builtins.attrNames composed.lib.caisson == builtins.sort builtins.lessThan (
        addedCaissonNames ++ builtins.attrNames composed.lib.caisson-core
      )
      && includesAll expectedCoreNames (builtins.attrNames composed.lib.caisson-core)
      &&
        composed.meta.order == coreNames
        ++ [
          "caisson/nixpkgs-lib"
          "caisson/framework"
          "caisson/integrations"
          "caisson/flake-parts"
          "caisson/tooling"
          "caisson/nixpkgs"
          "caisson/nixos"
          "caisson/nixos-minimal"
          "caisson/nixos-test"
          "caisson/home-manager"
          "caisson/hjem"
          "caisson/caisson-colmena"
          "caisson/colmena"
          "caisson/caisson-disko"
          "caisson/disko"
          "caisson/caisson-facter"
          "caisson/caisson-microvm"
          "caisson/microvm"
          "caisson/caisson-nixops4-resource"
          "caisson/caisson-nixops4-composite"
          "caisson/nixops4"
          "caisson/nix-darwin"
          "caisson/terranix"
          "caisson/system-manager"
          "caisson/treefmt-nix"
          "caisson/nvf"
          "caisson/nixvim"
          "caisson/nemacs"
          "caisson/nix-topology"
          "caisson/kubenix"
          "caisson/nixidy"
          "caisson/structural"
        ];

    baseLibraryBehaves =
      composed.lib.concatStringsSep "," [
        "a"
        "b"
      ] == "a,b"
      && composed.lib ? evalModules
      && composed.lib ? mkOption;

    # The module system of the composed library comes from the declared
    # world, not from the pin of the flake that built the exported
    # overlays. In the checks of caisson the declared world takes
    # nixpkgs-lib from the flake.lock of caisson, since that pin shadows
    # the nixpkgs-lib of eval-data-dirs/flake-pins/dev-dependencies, so
    # the two are the same tree there. The drift workflow advances that
    # pin in flake.lock, so the probe runs against today's nixpkgs-lib.
    composedLibraryIsTheDeclaredNixpkgsLib =
      (builtins.unsafeGetAttrPos "evalModules" composed.lib.modules).file
      == "${inputs.nixpkgs-lib}/lib/modules.nix";

    flakePartsLibReexported = composed.lib ? flake-parts;

    polyfillOverTheRealBase =
      let
        polyfill = {
          key = "pinned-world.polyfill";
          imports = [ registered."caisson/nixpkgs-lib" ];
          overlay = _final: prev: {
            compatProbe = prev.compatProbe or (x: "probe-${prev.concatStringsSep "-" x}");
          };
        };
        r = compose {
          entries = builtins.map (name: registered.${name}) coreNames ++ [ polyfill ];
        };
      in
      r.lib.compatProbe [
        "a"
        "b"
      ] == "probe-a-b"
      && r.lib ? caisson-core;

    baseReplacementLastWins =
      let
        stub = {
          key = "caisson/nixpkgs-lib";
          imports = [ ];
          overlay = _final: _prev: { stubMarker = true; };
        };
        r = compose {
          entries = builtins.map (name: registered.${name}) coreNames ++ [
            registered."caisson/flake-parts"
            stub
          ];
        };
      in
      r.lib.stubMarker or false
      && !(r.lib ? evalModules)
      &&
        r.meta.order == coreNames
        ++ [
          "caisson/nixpkgs-lib"
          "caisson/framework"
          "caisson/integrations"
          "caisson/flake-parts"
        ];

    keylessPatchSeesComposedWorld =
      let
        anon = {
          key = null;
          imports = [ ];
          overlay = _final: prev: { sawCaisson = prev.caisson-core ? mkLib; };
        };
        r = compose {
          entries = [ anon ] ++ builtins.map (name: registered.${name}) coreNames;
        };
      in
      r.lib.sawCaisson;

    resolverFindsRealSource =
      resolve {
        name = "nixpkgs-lib";
        dependencies = { inherit (inputs) nixpkgs-lib; };
      } == inputs.nixpkgs-lib;

    integrationNamespacesPresent = builtins.all (ns: composed.lib.caisson ? ${ns}) [
      "nixpkgs"
      "nixos"
      "nixos-minimal"
      "home-manager"
      "hjem"
      "caisson-colmena"
      "colmena"
      "caisson-disko"
      "disko"
      "caisson-facter"
      "caisson-microvm"
      "microvm"
      "caisson-nixops4-composite"
      "caisson-nixops4-resource"
      "nixops4"
      "nix-darwin"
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

    minimalNixosSystemEvaluates =
      let
        system = hiveLib.caisson.nixos-minimal.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          # The minimal evaluator imports no nixpkgs module, so the
          # package set is passed as the `pkgs` module argument.
          configModule =
            { lib, pkgs, ... }:
            {
              options.probePkgs = lib.mkOption { type = lib.types.raw; };
              config.probePkgs = pkgs;
            };
        };
      in
      system.config.probePkgs ? hello;

    # A NixOS configuration of the minimal evaluator evaluated alone, as
    # a top configuration, and the same configuration nested in a
    # structural configuration have the same evaluation result: its
    # options hold the same values, here a package of the package set it
    # runs on and the system of that set.
    aMinimalNixosConfigurationInsideAParentHasTheSameEvaluationResult =
      let
        probeArgs = {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule =
            { lib, pkgs, ... }:
            {
              options.probe = lib.mkOption { type = lib.types.raw; };
              config.probe = {
                hello = pkgs.hello.drvPath;
                system = pkgs.stdenv.hostPlatform.system;
              };
            };
        };
        alone = hiveLib.caisson.nixos-minimal.mkTopConfiguration probeArgs;
        insideStructural =
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.probe = lib.caisson.nixos-minimal.mkConfiguration probeArgs;
              };
          }).nixosConfigurations.probe;
      in
      insideStructural.config.probe == alone.config.probe;

    ecosystemSrcValidationThrows =
      let
        throws = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
      in
      throws
        (hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                ecosystemSrc = dependencies: { };
                configModule = { };
              };
            };
        }).colmenaHive
      &&
        throws
          (hiveLib.caisson.terranix.mkTopConfiguration {
            ecosystemSrc = dependencies: { };
            configModule = { };
          }).drvPath
      &&
        throws
          (hiveLib.caisson.system-manager.mkTopConfiguration {
            ecosystemSrc = dependencies: { };
            configModule = { };
          }).drvPath;

    homeConfigurationEvaluatesEndToEnd =
      let
        # A home-manager configuration takes its system and its
        # package set from the composition, and a top configuration is read as the
        # home-manager CLI reads it: the evaluated home-manager
        # configuration.
        homeManagerConfiguration = hiveLib.caisson.home-manager.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.home-manager;
          configModule =
            { ... }:
            {
              home.username = "probe";
              home.homeDirectory = "/home/probe";
              home.stateVersion = "25.05";
            };
        };
      in
      builtins.isString homeManagerConfiguration.activationPackage.drvPath
      && homeManagerConfiguration.config.home.username == "probe"
      # The home-manager configuration runs on the package set the
      # composition declares.
      && homeManagerConfiguration.pkgs.pinnedWorldProbe == "the set the composition declares"
      # The home-manager command of the home-manager configuration
      # comes from the home-manager source the home-manager
      # configuration was evaluated with.
      &&
        homeManagerConfiguration.config.programs.home-manager.path == builtins.toString inputs.home-manager;

    # Two home-manager configurations nested in a NixOS
    # configuration, evaluated with the real home-manager over the real
    # NixOS. The NixOS configuration declares the account of the first
    # home-manager configuration and not the account of the second, as
    # with an account that systemd-homed manages.
    #
    # Each home-manager configuration is given the Nix of the NixOS
    # configuration, and each builds an activation package, which forces
    # home-manager's whole module tree with the `config` of the NixOS
    # configuration handed in as `osConfig`. The first home-manager
    # configuration takes its home directory and its user ID from the
    # account. The second home-manager configuration sets its home
    # directory itself.
    homeManagerConfigurationsInsideANixosConfigurationAreGivenIt =
      let
        nixosConfig = nixosConfigurationWithHomeManagerConfigurations.nixosConfigurations.probe.config;
        declared = nixosConfigurationWithHomeManagerConfigurations.homeConfigurations."declared@probe";
        undeclared = nixosConfigurationWithHomeManagerConfigurations.homeConfigurations."undeclared@probe";
        hasTheProgram =
          homeManagerConfiguration:
          builtins.elem homeManagerConfiguration.config.programs.home-manager.package homeManagerConfiguration.config.home.packages;
      in
      builtins.isString declared.activationPackage.drvPath
      && builtins.isString undeclared.activationPackage.drvPath
      && declared.config.home.homeDirectory == "/home/declared"
      && declared.config.home.uid == 1001
      && undeclared.config.home.homeDirectory == "/home/undeclared"
      && undeclared.config.home.uid == null
      && declared.config.nix.package == nixosConfig.nix.package
      && undeclared.config.nix.package == nixosConfig.nix.package
      && declared.config.submoduleSupport.enable
      && undeclared.config.submoduleSupport.enable
      && hasTheProgram declared
      && hasTheProgram undeclared;

    # A home-manager configuration nested in a system-manager
    # configuration is given the class of the system-manager
    # integration as `osClass`, as one nested in a NixOS configuration
    # is given `nixos`.
    homeManagerInsideSystemManagerIsGivenItsClass =
      systemManagerWithHomeManagerTop.homeConfigurations."alice@box".config.home.file.probe.text
      == "systemManager";

    # A home-manager configuration whose user has no account in
    # `users.users` and that sets its home directory itself is refused
    # when the NixOS configuration does not list the user in
    # `caisson.home-manager.activation.usersDeclaredElsewhere`. The
    # home-manager configuration evaluates, and the refusal is an
    # assertion of the NixOS configuration that names the option.
    homeManagerConfigurationsWithoutAnAccountNeedTheListing =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixpkgs;
                configModule =
                  { lib, ... }:
                  {
                    imports = [ minimalNixosBase ];
                    caisson.children.home-manager.unlisted = lib.caisson.home-manager.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.home-manager;
                      configModule = {
                        home.stateVersion = "25.05";
                        home.homeDirectory = "/home/unlisted";
                      };
                    };
                  };
              };
            };
        };
        refused = builtins.filter (
          assertion: !assertion.assertion
        ) top.nixosConfigurations.probe.config.assertions;
        message = (builtins.head refused).message;
      in
      builtins.isString top.homeConfigurations."unlisted@probe".activationPackage.drvPath
      && builtins.length refused == 1
      && pkgs.lib.hasInfix "the home-manager configuration `unlisted` is for the user `unlisted`" message
      && pkgs.lib.hasInfix "caisson.home-manager.activation.usersDeclaredElsewhere" message
      && pkgs.lib.hasPrefix "caisson's `home-manager-activation` NixOS module: " message;

    # A home-manager configuration whose user has no account in
    # `users.users` and that leaves its home directory unset fails the
    # assertions of home-manager, which read `home.homeDirectory`. The
    # NixOS configuration refuses it with the assertion of caisson all the
    # same: reading the assertions of the NixOS configuration reads no
    # evaluated option of the home-manager configuration, so the
    # assertions of home-manager are not checked.
    homeManagerConfigurationsWithoutAnAccountOrAHomeDirectoryAreRefusedByTheNixosConfiguration =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixpkgs;
                configModule =
                  { lib, ... }:
                  {
                    imports = [ minimalNixosBase ];
                    caisson.children.home-manager.unlisted = lib.caisson.home-manager.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.home-manager;
                      configModule.home.stateVersion = "25.05";
                    };
                  };
              };
            };
        };
        refused = builtins.filter (
          assertion: !assertion.assertion
        ) top.nixosConfigurations.probe.config.assertions;
        message = (builtins.head refused).message;
      in
      builtins.length refused == 1
      && pkgs.lib.hasInfix "the home-manager configuration `unlisted` is for the user `unlisted`" message;

    # The manifest a top configuration publishes holds the export record, an entry
    # for each name the top configuration publishes, keyed as the outputs are. The
    # name path of an entry, followed from that manifest through
    # `children`, leads to the configuration published under the name.
    # The home-manager integration names a home-manager configuration
    # after the NixOS configuration it is inside, and the entry holds
    # the sentence the integration wrote for that, and the position in
    # the file of the integration where it gives its `exportsTo`, in
    # the project `caisson`. An entry of a compatibility output holds
    # the same name path and the path in `configurations` that its
    # value is derived from.
    exportRecordLeadsToWhatIsPublished =
      let
        flake = nixosConfigurationWithHomeManagerConfigurations;
        top = flake.caisson.manifest;
        record = top.exportRecord;
        follow = builtins.foldl' (manifest: segment: manifest.children.${segment.type}.${segment.name}) top;
        declared = record.configurations.home-manager."declared@probe";
        probe = record.configurations.nixos.probe;
        inIntegration =
          integration: position:
          position.project == "caisson"
          && position.file == "lib-overlays/${integration}/default.nix"
          && builtins.isInt position.line;
      in
      builtins.attrNames record == [
        "configurations"
        "homeConfigurations"
        "nixosConfigurations"
      ]
      &&
        builtins.attrNames record.configurations.home-manager == [
          "declared@probe"
          "undeclared@probe"
        ]
      &&
        builtins.attrNames record.homeConfigurations == [
          "declared@probe"
          "undeclared@probe"
        ]
      &&
        record.homeConfigurations."declared@probe" == {
          inherit (declared) from;
          derivedFrom = [
            "configurations"
            "home-manager"
            "declared@probe"
          ];
        }
      &&
        flake.configurations.home-manager."declared@probe".activationPackage.drvPath
        == flake.homeConfigurations."declared@probe".activationPackage.drvPath
      &&
        flake.configurations.nixos.probe.config.system.build.toplevel.drvPath
        == flake.nixosConfigurations.probe.config.system.build.toplevel.drvPath
      &&
        (follow declared.from.namePath).outputs.standaloneActivationPackage.drvPath
        == nixosConfigurationWithHomeManagerConfigurations.homeConfigurations."declared@probe".activationPackage.drvPath
      &&
        (follow probe.from.namePath).value.config.system.build.toplevel.drvPath
        == nixosConfigurationWithHomeManagerConfigurations.nixosConfigurations.probe.config.system.build.toplevel.drvPath
      &&
        declared.notes
        == [ "named declared@probe from its name and the name of the NixOS configuration it is under" ]
      && probe.notes == [ ]
      && builtins.length declared.code == 1
      && inIntegration "home-manager" (builtins.head declared.code)
      && builtins.length probe.code == 1
      && inIntegration "nixos" (builtins.head probe.code);

    # The history of a NixOS configuration records what eval-config
    # received, as `declaration` events of its manifest: NixOS' module
    # list as a single event, the framework module of caisson, the
    # modules selected from the registry by their registry keys, the
    # module of the configuration, the module that hands it the
    # package set, the module that adds what `nixosSystem` adds from the
    # nixpkgs flake, and the module that refuses the `nixpkgs` options
    # that configure a package set. The history of a home-manager configuration nested
    # in it begins with the history of the manifest of the result of the
    # childless evaluation of the NixOS configuration.
    aNixosConfigurationRecordsWhatItsEvaluatorReceived =
      let
        probe =
          nixosConfigurationWithHomeManagerConfigurations.caisson.manifest.children.system.x86_64-linux.children.nixos.probe;
        path = [
          {
            type = "system";
            name = "x86_64-linux";
          }
          {
            type = "nixos";
            name = "probe";
          }
        ];
        ofProbe = builtins.filter (event: event.manifest == path) probe.history;
        declared = probe.children.system.x86_64-linux.children.home-manager.declared;
        prefix = builtins.length probe.childlessManifest.history;
        identity = event: {
          inherit (event)
            manifest
            operation
            index
            key
            ;
        };
      in
      builtins.map (event: event.key) ofProbe == [
        "nixos"
        "caisson.nixos"
        "modules.nixos.caisson/core"
        "modules.nixos.caisson/default"
        "inline/4"
        "caisson.nixos.pkgSet"
        "caisson.nixos.flakeSource"
        "caisson.nixos.nixpkgsOptions"
      ]
      && builtins.all (event: event.operation == "declaration" && event.type == "nixos") ofProbe
      && builtins.map (event: event.index) ofProbe == pkgs.lib.range 0 7
      &&
        (builtins.head ofProbe).origin == {
          project = "nixpkgs";
          file = "nixos/modules/module-list.nix";
        }
      &&
        (builtins.elemAt ofProbe 1).origin == {
          project = "caisson";
          file = "modules/nixos/core";
        }
      &&
        builtins.map identity (pkgs.lib.take prefix declared.history)
        == builtins.map identity probe.childlessManifest.history
      && builtins.length declared.history > prefix;

    # Every module caisson adds to a configuration is keyed, so the
    # history of the evaluation result names it. The suite walks every
    # manifest of the top configurations of the pinned world below, from the top
    # down through `children`, which holds a configuration of every
    # integration. An `inline/<index>` event is a module a
    # configuration was given as a value, and the only such events are
    # the modules the suite passes as `configModule` itself, each listed
    # here by the configuration it was passed to.
    #
    # The registered world declares a configuration of each
    # integration and gives none of them a module. Each records the
    # module registered for its integration under its name as
    # `configs.<integration>.<name>`, with the project of the composition and the file of the
    # registered configuration, and none records an `inline/<index>`
    # event.
    everyModuleCaissonAddsIsNamed =
      let
        darwin = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        hjem = import ../hjem-system { inherit inputs pkgs; };
        declarationsOf =
          top:
          builtins.filter (event: event.operation == "declaration") (
            builtins.concatMap (manifest: manifest.history) (manifestsOf top.caisson.manifest)
          );
        placeOf =
          event:
          if event.manifest == [ ] then
            "top"
          else
            builtins.concatStringsSep " / " (
              builtins.map (segment: "${segment.type} ${segment.name}") event.manifest
            );
        # The `inline/<index>` events of a top configuration, each as the place of
        # the configuration that records it and its key, once.
        inlineOf =
          top:
          builtins.sort builtins.lessThan (
            pkgs.lib.unique (
              builtins.map (event: "${placeOf event}: ${event.key}") (
                builtins.filter (event: pkgs.lib.hasPrefix "inline/" event.key) (declarationsOf top)
              )
            )
          );
        expected = builtins.mapAttrs (_: builtins.sort builtins.lessThan) {
          registered = [ ];
          nixosConfigurationWithHomeManagerConfigurations = [
            "top: inline/2"
            "system x86_64-linux / nixos probe: inline/4"
            "system x86_64-linux / nixos probe / system x86_64-linux / home-manager declared: inline/4"
            "system x86_64-linux / nixos probe / system x86_64-linux / home-manager undeclared: inline/4"
          ];
          upstreamHive = [ "top: inline/2" ];
          colmena = [
            "top: inline/2"
            "caisson-colmena colmenaHive: inline/4"
            "caisson-colmena colmenaHive / system x86_64-linux / nixos probe-node: inline/5"
          ];
          caissonDisko = [
            "top: inline/2"
            "caisson-disko nas-1: inline/5"
            "caisson-disko nas-1 / system x86_64-linux / nixos nas-1: inline/5"
          ];
          disko = [
            "top: inline/2"
            "disko nas-1: inline/4"
          ];
          darwin = [
            "top: inline/2"
            "system aarch64-darwin / nix-darwin probe: inline/3"
            "system aarch64-darwin / nix-darwin family: inline/3"
            "system aarch64-darwin / nix-darwin family / system aarch64-darwin / home-manager probe: inline/4"
            "system aarch64-darwin / nix-darwin family / system aarch64-darwin / hjem probe: inline/6"
          ];
          hjem = [
            "top: inline/2"
            "system x86_64-linux / nixos probe-nixos: inline/4"
            "system x86_64-linux / nixos probe-nixos / system x86_64-linux / hjem probe: inline/7"
          ];
          microvm = [
            "top: inline/2"
            "system x86_64-linux / nixos host: inline/5"
            "system x86_64-linux / nixos host / caisson-microvm pool: inline/4"
            "system x86_64-linux / nixos host / caisson-microvm pool / system x86_64-linux / nixos a: inline/5"
            "system x86_64-linux / nixos host / caisson-microvm pool / system x86_64-linux / nixos b: inline/5"
            "system x86_64-linux / nixos host / caisson-microvm pool / system x86_64-linux / nixos c: inline/4"
            "system x86_64-linux / nixos host / system x86_64-linux / nixos upstream: inline/4"
          ];
        };
        recorded = {
          registered = inlineOf registeredWorld;
          nixosConfigurationWithHomeManagerConfigurations = inlineOf nixosConfigurationWithHomeManagerConfigurations;
          upstreamHive = inlineOf upstreamHiveTop;
          colmena = inlineOf (colmenaTop {
            probe-node = minimalNixosBase;
          });
          caissonDisko = inlineOf (layoutTop {
            integration = "caisson-disko";
            layout = luksLvmLayout;
            nixosModule = diskoNixosBase;
          });
          disko = inlineOf (layoutTop {
            integration = "disko";
            layout = luksLvmLayout;
          });
          darwin = inlineOf darwin.top;
          hjem = inlineOf hjem.top;
          microvm = inlineOf microvmHostTop;
        };
        # The registered configurations of the registered world, as
        # its `configs.` declaration events record them.
        fromRegistry = pkgs.lib.unique (
          builtins.map (event: { inherit (event) key origin; }) (
            builtins.filter (event: pkgs.lib.hasPrefix "configs." event.key) (declarationsOf registeredWorld)
          )
        );
        registeredAs = integration: name: {
          key = "configs.${integration}.${name}";
          origin = {
            project = "pinned-world";
            file = "tests/pinned-world/configs/${integration}/${name}";
          };
        };
        sortByKey = builtins.sort (a: b: a.key < b.key);
      in
      recorded == expected
      &&
        sortByKey fromRegistry == sortByKey (
          [
            (registeredAs "structural" "pinned-world")
            (registeredAs "nixos-minimal" "minimal")
          ]
          ++ builtins.map (integration: registeredAs integration "registered") [
            "nixos"
            "home-manager"
            "hjem"
            "structural"
            "flake-parts"
            "caisson-colmena"
            "caisson-disko"
            "disko"
            "caisson-facter"
            "terranix"
            "system-manager"
            "treefmt-nix"
            "nvf"
            "nixvim"
            "nemacs"
            "nix-topology"
            "kubenix"
            "nixidy"
            "nixos-test"
          ]
        )
      # The configuration given the entry registered as `minimal`
      # records that entry, not an inline module.
      &&
        pkgs.lib.unique (
          builtins.map (event: event.key) (
            builtins.filter (
              event:
              pkgs.lib.hasPrefix "configs." event.key
              && placeOf event == "system x86_64-linux / nixos given-an-entry"
            ) (declarationsOf registeredWorld)
          )
        ) == [ "configs.nixos-minimal.minimal" ];

    # Each configuration records how it selected its modules. The top configuration
    # above the NixOS configuration gives `moduleImports`, which
    # replaces the default, and the record holds where it gave it. The
    # NixOS configuration takes the default of its class, the entries
    # named `default`. The home-manager configuration nested in the
    # NixOS configuration takes the default of its class too. That
    # default has what the NixOS configuration adds for its child
    # home-manager configurations, with the name path of the NixOS
    # configuration and the file of caisson that adds it.
    selectionsRecordHowModulesWereChosen =
      let
        top = nixosConfigurationWithHomeManagerConfigurations.caisson.manifest;
        probe = top.children.system.x86_64-linux.children.nixos.probe;
        declared = probe.children.system.x86_64-linux.children.home-manager.declared;
        probePath = [
          {
            type = "system";
            name = "x86_64-linux";
          }
          {
            type = "nixos";
            name = "probe";
          }
        ];
      in
      top.moduleImports.act == "reset"
      && top.moduleImports.selected == [ ]
      && top.moduleImports.position.project == "caisson"
      && top.moduleImports.position.file == "tests/pinned-world/default.nix"
      && builtins.isInt top.moduleImports.position.line
      &&
        probe.moduleImports == {
          act = "default";
          position = null;
          default = [
            {
              key = "modules.nixos.caisson/default";
              level = null;
              file = null;
              project = null;
            }
          ];
          excluded = [ ];
          selected = [ "modules.nixos.caisson/default" ];
        }
      && declared.moduleImports.act == "default"
      &&
        declared.moduleImports.selected == [
          "modules.homeManager.caisson/default"
          "modules.homeManager.caisson/nixos-parent"
        ]
      &&
        builtins.elemAt declared.moduleImports.default 1 == {
          key = "modules.homeManager.caisson/nixos-parent";
          level = probePath;
          file = "modules/nixos/default/caisson";
          project = "caisson";
          direct = true;
        };

    # `lib.caisson.integrations.selectionAccountOf` gives the record a
    # manifest holds under `moduleImports`: here for the NixOS
    # configuration that takes its class default, and for one that
    # gives `moduleImports`.
    selectionAccountOfGivesTheRecord =
      let
        top = nixosConfigurationWithHomeManagerConfigurations.caisson.manifest;
        probe = top.children.system.x86_64-linux.children.nixos.probe;
        accountOf =
          args:
          hiveLib.caisson.integrations.selectionAccountOf
            {
              class = "nixos";
              inherit args;
            }
            {
              lib = hiveLib;
              manifest = probe;
            };
        reset = accountOf { moduleImports = _lib: [ ]; };
      in
      accountOf { } == probe.moduleImports
      && reset.act == "reset"
      && reset.selected == [ ]
      && pkgs.lib.hasSuffix "tests/pinned-world/default.nix" reset.position.file;

    # Each module that adds to the default of a class is recorded with
    # its own file: `nixos-parent` with the file of caisson's `default`
    # NixOS module that adds it, and `gaming` with the file of the
    # NixOS module `gaming`.
    eachAdditionRecordsTheFileThatAddsIt =
      let
        top = nixosConfigurationWithTwoAdditions;
        probe = top.caisson.manifest.children.system.x86_64-linux.children.nixos.probe;
        declared = probe.children.system.x86_64-linux.children.home-manager.declared;
        level = [
          {
            type = "system";
            name = "x86_64-linux";
          }
          {
            type = "nixos";
            name = "probe";
          }
        ];
      in
      top.homeConfigurations."declared@probe".config.home.file.gaming.text == "from gaming"
      &&
        builtins.tail declared.moduleImports.default == [
          {
            key = "modules.homeManager.gaming";
            inherit level;
            file = "tests/pinned-world/added-defaults/nixos/gaming";
            project = "caisson";
          }
          {
            key = "modules.homeManager.caisson/nixos-parent";
            inherit level;
            file = "modules/nixos/default/caisson";
            project = "caisson";
            direct = true;
          }
        ];

    # The entries of two projects that declare no name stay apart: each
    # is keyed by the name the reader lists its project under, and a
    # configuration that selects both imports both.
    entriesOfUnnamedProjectsStayApart =
      builtins.sort builtins.lessThan reexportedModules.readerOfTheUnnamed.probe == [
        "first"
        "second"
      ];

    # A module of the registry is keyed by the project that registered
    # it, with the name that project declares, or the name it is listed
    # under where it declares none. `mkLib` refuses to list two projects
    # with the same such name unless they come from the same source, and
    # a listed project with the name of the reader. The modules of the
    # same project listed under two names share their keys, and a
    # configuration that selects the module under both names imports it
    # once.
    projectsThatShareANameAreRefused =
      let
        inherit (reexportedModules)
          readerOfTheSameNamed
          readerOfTheTwiceListed
          readerNamedAsItsProject
          readerOfTheUnnamedUnderATakenName
          ;
        refused = top: !(builtins.tryEval (builtins.deepSeq top.probe true)).success;
      in
      refused readerOfTheSameNamed
      && refused readerNamedAsItsProject
      && refused readerOfTheUnnamedUnderATakenName
      && readerOfTheTwiceListed.probe == [ "first" ];

    # A project that declares no name keys its modules by the name it is
    # listed under. `mkLib` refuses such a project listed under two names
    # from the same source, whose module would otherwise be imported once
    # for each name.
    anUnnamedProjectListedTwiceIsRefused =
      !(builtins.tryEval (builtins.deepSeq reexportedModules.readerOfTheUnnamedTwice.probe true)).success;

    # A flake that exports an entry of a project it lists under another
    # name exports the inner module of the entry, keyed
    # `registered.modules.flake.shared@listed`. The reader reads it as
    # `reexporting/motd`, wrapping that module, and the outer key names
    # `listed` as the project. A configuration that selects the module
    # as `listed/shared` and as `reexporting/motd` imports it once.
    aRenamedReexportIsImportedOnce =
      let
        inherit (reexportedModules) readerLib readerOfTheRenamed;
        entry = readerLib.caisson.modules.flake."reexporting/motd";
      in
      (builtins.head entry.imports).key == "registered.modules.flake.shared@listed"
      && entry.key == "modules.flake.reexporting/motd@listed"
      && readerOfTheRenamed.probe == [ "shared" ]
      &&
        builtins.tail (core.manifestOf readerOfTheRenamed).moduleImports.selected == [
          "modules.flake.listed/shared"
          "modules.flake.reexporting/motd"
        ];

    # A flake that re-exports an entry of a project it lists hands out
    # the entry of the project that registered it. The reader reads the
    # entry as `listed/shared` and as `reexporting/renamed/shared`, and
    # both wrap a module keyed `registered.modules.flake.shared@listed`,
    # with the name the project `listed` declares, whatever name the
    # re-exporting flake lists it under. A configuration that selects
    # the entry along both paths imports the module once. Its selection
    # record names both entries it selected. A configuration that
    # selects the entry from the library of `listed` records it as
    # `listed/shared`, the entry of the reader with the fewest `/`
    # that wraps the module.
    reexportedModulesAreImportedOnce =
      let
        inherit (reexportedModules) readerLib reader readerOfTheLibrary;
        registry = readerLib.caisson.modules.flake;
        innerKeyOf = name: (builtins.head registry.${name}.imports).key;
      in
      innerKeyOf "listed/shared" == "registered.modules.flake.shared@listed"
      && innerKeyOf "reexporting/renamed/shared" == "registered.modules.flake.shared@listed"
      && reader.probe == [ "shared" ]
      &&
        builtins.tail (core.manifestOf reader).moduleImports.selected == [
          "modules.flake.listed/shared"
          "modules.flake.reexporting/renamed/shared"
        ]
      && readerOfTheLibrary.probe == [ "shared" ]
      &&
        builtins.tail (core.manifestOf readerOfTheLibrary).moduleImports.selected == [
          "modules.flake.listed/shared"
        ];

    # A selection record names each module by its key in the registry
    # of the configuration that holds the record. caisson's `default`
    # NixOS module adds `nixos-parent` from the library of caisson, and
    # the composition reads that module as `caisson/nixos-parent`. The
    # composition also registers a module named `nixos-parent`, which
    # no configuration selects, and the record of the home-manager
    # configuration does not name it. `extra` is from a library the
    # composition does not list, and the record names it by the key of
    # the module that the entry of that library wraps,
    # `registered.modules.homeManager.extra@elsewhere`, which names no
    # entry of the registry of the composition. The
    # registry entries and the declaration events of the home-manager
    # configuration are keyed the same way.
    selectionsKeyModulesByTheRegistryOfTheReader =
      let
        top = nixosConfigurationWithACollidingName;
        probe = top.caisson.manifest.children.system.x86_64-linux.children.nixos.probe;
        declared = probe.children.system.x86_64-linux.children.home-manager.declared;
        level = [
          {
            type = "system";
            name = "x86_64-linux";
          }
          {
            type = "nixos";
            name = "probe";
          }
        ];
        home = top.homeConfigurations."declared@probe".config.home.file;
        entries = declared.registryEntries;
        declarations = builtins.map (event: event.key) (
          builtins.filter (event: event.operation == "declaration") declared.history
        );
      in
      declared.moduleImports.selected == [
        "modules.homeManager.caisson/default"
        "registered.modules.homeManager.extra@elsewhere"
        "modules.homeManager.caisson/nixos-parent"
      ]
      &&
        builtins.map (entry: entry.key) declared.moduleImports.default == [
          "modules.homeManager.caisson/default"
          "registered.modules.homeManager.extra@elsewhere"
          "modules.homeManager.caisson/nixos-parent"
        ]
      &&
        builtins.elemAt declared.moduleImports.default 2 == {
          key = "modules.homeManager.caisson/nixos-parent";
          inherit level;
          file = "modules/nixos/default/caisson";
          project = "caisson";
          direct = true;
        }
      && home.extra.text == "from elsewhere"
      && !(home ? local-nixos-parent)
      && entries ? "modules.homeManager.caisson/nixos-parent"
      && entries."modules.homeManager.caisson/nixos-parent".project == "caisson"
      && !(entries ? "modules.homeManager.nixos-parent")
      && entries ? "registered.modules.homeManager.extra@elsewhere"
      # The declaration events name the modules by the same keys.
      && builtins.elem "modules.homeManager.caisson/nixos-parent" declarations
      && builtins.elem "registered.modules.homeManager.extra@elsewhere" declarations
      && !(builtins.elem "modules.homeManager.nixos-parent" declarations)
      && !(builtins.elem "modules.homeManager.extra" declarations);

    # Each configuration records where each part of the stack it used
    # came from. Every configuration here is evaluated on the library
    # of the nixpkgs pin, through the `defaultEcosystemSrc` of the
    # composition. The NixOS configuration selects its module
    # collection with its `ecosystemSrc`, and the home-manager
    # configuration nested in it selects home-manager the same way. The
    # top configuration resolves no ecosystem beside the library.
    ecosystemsRecordWhereEachPartCameFrom =
      let
        top = nixosConfigurationWithHomeManagerConfigurations.caisson.manifest;
        probe = top.children.system.x86_64-linux.children.nixos.probe;
        declared = probe.children.system.x86_64-linux.children.home-manager.declared;
        library = {
          from = "defaultEcosystemSrc";
          source = "nixpkgs";
        };
      in
      top.ecosystems == {
        nixpkgs-lib = library;
      }
      &&
        probe.ecosystems == {
          nixpkgs-lib = library;
          nixos = {
            from = "ecosystemSrc";
            source = "nixpkgs";
          };
        }
      &&
        declared.ecosystems == {
          nixpkgs-lib = library;
          home-manager = {
            from = "ecosystemSrc";
            source = "home-manager";
          };
        };

    # The configurations of the shared probe top configurations record where each
    # ecosystem they resolved came from. `hiveLib` pins colmena and
    # disko under those names and selects nothing for them, so a colmena
    # configuration and a disko configuration of either integration
    # take the pinned source of that name. A NixOS configuration nested in
    # them takes its module collection from the `nixos` of the `defaultEcosystemSrc`
    # of the composition. The darwin composition pins nix-darwin,
    # nixpkgs, home-manager and hjem under those names. The hjem
    # composition pins hjem
    # and selects its module collection as `hiveLib` does.
    ecosystemsRecordWhereEachIntegrationsPartsCameFrom =
      let
        pinned = source: {
          from = "dependencies";
          inherit source;
        };
        library = {
          from = "defaultEcosystemSrc";
          source = "nixpkgs";
        };
        colmena =
          (colmenaTop { probe-node = minimalNixosBase; })
          .caisson.manifest.children.caisson-colmena.colmenaHive;
        node = colmena.children.system.x86_64-linux.children.nixos.probe-node;
        upstreamColmena = upstreamHiveTop.caisson.manifest.children.colmena.colmenaHive;
        caissonDisko = layoutManifest "caisson-disko" (layoutTop {
          integration = "caisson-disko";
          layout = luksLvmLayout;
        });
        disko = layoutManifest "disko" (layoutTop {
          integration = "disko";
          layout = luksLvmLayout;
        });
        darwin = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        family = darwin.familyManifest;
        familyChildren = family.children.system.${darwin.system}.children;
        hjem = import ../hjem-system { inherit inputs pkgs; };
      in
      colmena.ecosystems == {
        nixpkgs-lib = library;
        colmena = pinned "colmena";
      }
      && node.ecosystems.nixos == library
      && upstreamColmena.ecosystems.colmena == pinned "colmena"
      &&
        caissonDisko.ecosystems == {
          nixpkgs-lib = library;
          disko = pinned "disko";
        }
      && disko.ecosystems.disko == pinned "disko"
      &&
        family.ecosystems == {
          nixpkgs-lib = library;
          nix-darwin = pinned "nix-darwin";
          nixpkgs = pinned "nixpkgs";
        }
      && familyChildren.home-manager.probe.ecosystems.home-manager == pinned "home-manager"
      && familyChildren.hjem.probe.ecosystems.hjem == pinned "hjem"
      && hjem.standalone.caisson.manifest.ecosystems.hjem == pinned "hjem"
      && hjem.inner.ecosystems.hjem == pinned "hjem"
      && hjem.nixosManifest.ecosystems.nixos == library;

    # A selector that renames and drops configurations, with a note
    # saying so: the export record holds the published names alone,
    # each with the name path by the names the configurations are
    # declared under, the note, and the file that defines the
    # selector before the position of the `exportsTo` of the NixOS
    # integration. The selector is in a module imported from a
    # directory, and the record names the `default.nix` of the
    # directory, with no line number, since the selector is a function.
    # Both files are in the source of caisson, which the library lists
    # as the project `caisson`, and each position names that project.
    exportRecordFollowsTheSelector =
      let
        nixosConfiguration =
          lib:
          lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = minimalNixosBase;
          };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              imports = [ ./export-selector ];
              caisson.children.nixos = {
                nas-1 = nixosConfiguration lib;
                lab-3 = nixosConfiguration lib;
              };
            };
        };
        entry = top.caisson.manifest.exportRecord.configurations.nixos.office-nas-1;
      in
      builtins.attrNames top.nixosConfigurations == [ "office-nas-1" ]
      && builtins.attrNames top.configurations.nixos == [ "office-nas-1" ]
      && builtins.attrNames top.caisson.manifest.exportRecord.nixosConfigurations == [ "office-nas-1" ]
      &&
        top.caisson.manifest.exportRecord.nixosConfigurations.office-nas-1 == {
          inherit (entry) from;
          derivedFrom = [
            "configurations"
            "nixos"
            "office-nas-1"
          ];
        }
      &&
        entry.from.namePath == [
          {
            type = "system";
            name = "x86_64-linux";
          }
          {
            type = "nixos";
            name = "nas-1";
          }
        ]
      &&
        entry.notes
        == [ "office NixOS configurations take the site prefix; lab NixOS configurations stay unpublished" ]
      && builtins.length entry.code == 2
      &&
        builtins.elemAt entry.code 0 == {
          project = "caisson";
          file = "tests/pinned-world/export-selector/default.nix";
          line = null;
        }
      && (builtins.elemAt entry.code 1).project == "caisson"
      && (builtins.elemAt entry.code 1).file == "lib-overlays/nixos/default.nix"
      && builtins.isInt (builtins.elemAt entry.code 1).line;

    # The same NixOS configuration activates the home-manager
    # configurations that it declares. It writes a system unit for the
    # home-manager configuration whose account it declares, which runs
    # as that user, and a user unit for the other home-manager
    # configuration, which runs only for that user. The script of each
    # unit runs the `activate` program of the activation package of its
    # home-manager configuration. The system of the NixOS configuration
    # evaluates with the units in it, which also checks the assertions
    # of the NixOS configuration.
    aNixosConfigurationActivatesTheHomeManagerConfigurationsInsideIt =
      let
        nixosConfig = nixosConfigurationWithHomeManagerConfigurations.nixosConfigurations.probe.config;
        declared = nixosConfigurationWithHomeManagerConfigurations.homeConfigurations."declared@probe";
        undeclared = nixosConfigurationWithHomeManagerConfigurations.homeConfigurations."undeclared@probe";
        systemUnit = nixosConfig.systemd.services.home-manager-declared;
        userUnit = nixosConfig.systemd.user.services.home-manager-undeclared;
        # The script of the unit runs `activate` of the activation
        # package of the home-manager configuration: the string
        # context of the script records that it refers to the
        # activation package, and the script runs an `activate`.
        runs =
          unit: homeManagerConfiguration:
          let
            script = unit.serviceConfig.ExecStart.text;
          in
          builtins.elem homeManagerConfiguration.config.home.activationPackage.drvPath (
            builtins.attrNames (builtins.getContext script)
          )
          && pkgs.lib.hasInfix "/activate" script;
      in
      systemUnit.serviceConfig.User == "declared"
      && systemUnit.unitConfig.RequiresMountsFor == "/home/declared"
      && runs systemUnit declared
      && !(runs systemUnit undeclared)
      && userUnit.unitConfig.ConditionUser == "undeclared"
      && runs userUnit undeclared
      && !(runs userUnit declared)
      && !(nixosConfig.systemd.services ? home-manager-undeclared)
      && !(nixosConfig.systemd.user.services ? home-manager-declared)
      && builtins.isString nixosConfig.system.build.toplevel.drvPath;

    # A home-manager configuration that leaves `caisson.useUserPackages`
    # unset installs its packages itself: home-manager's option
    # `submoduleSupport.externalPackageInstall` is false, the profile of
    # the packages is `~/.nix-profile`, the `activate` script installs
    # `home.path` into it, and the profile adapter says that the
    # activation sets both profiles. The NixOS configuration adds no
    # packages to the account, builds no `/etc/profiles/per-user/<user>`,
    # and links no `/etc/profile.d`.
    aHomeManagerConfigurationInstallsItsPackagesByDefault =
      let
        nixosConfig = nixosConfigurationWithHomeManagerConfigurations.nixosConfigurations.probe.config;
        homeManagerConfigurations =
          nixosConfigurationWithHomeManagerConfigurations.caisson.manifest.children.system.x86_64-linux.children.nixos.probe.children.system.x86_64-linux.children.home-manager;
        installsItsPackages =
          name: directory:
          let
            manifest = homeManagerConfigurations.${name};
            config = manifest.value.config;
            adapter = manifest.activation.profileAdapter manifest;
            inherit (manifest.outputs) activationPackage;
          in
          !config.submoduleSupport.externalPackageInstall
          && config.home.profileDirectory == "${directory}/.nix-profile"
          && pkgs.lib.hasInfix "INSTALL_CMD_ACTUAL" config.home.activation.installPackages.data
          && adapter.activate == "${activationPackage}/activate"
          &&
            adapter.profiles.generations.path
            == "\${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/home-manager"
          && adapter.profiles.generations.holds.drvPath == activationPackage.drvPath
          && adapter.profiles.generations.setBy == "activation"
          && adapter.profiles.packages.path == "${directory}/.nix-profile"
          && adapter.profiles.packages.holds.drvPath == config.home.path.drvPath
          && adapter.profiles.packages.setBy == "activation";
      in
      installsItsPackages "declared" "/home/declared"
      && installsItsPackages "undeclared" "/home/undeclared"
      && nixosConfig.users.users.declared.packages == [ ]
      && !(nixosConfig.environment.etc ? "profiles/per-user/declared")
      && !(nixosConfig.environment.etc ? "profiles/per-user/undeclared")
      && !(builtins.elem "/etc/profile.d" nixosConfig.environment.pathsToLink);

    # A home-manager configuration that sets `caisson.useUserPackages`
    # leaves its packages to the NixOS configuration. home-manager's
    # option `submoduleSupport.externalPackageInstall` is true, so the
    # profile of the packages is `/etc/profiles/per-user/<user>`, and the
    # `activate` script removes `home-manager-path` from the profile in
    # the home directory instead of installing it. The NixOS
    # configuration adds `home.path` to the packages of the account it
    # declares, builds
    # `/etc/profiles/per-user/<user>` from `home.path` for the user
    # declared elsewhere, and links `/etc/profile.d`. The home-manager
    # configuration beside them that leaves the option unset installs
    # its packages itself, and the units of all three are as without the
    # option.
    aNixosConfigurationInstallsThePackagesOfAHomeManagerConfigurationThatSetsUseUserPackages =
      let
        nixosConfig = nixosConfigurationWithUserPackages.nixosConfigurations.probe.config;
        homeManagerConfigurations =
          nixosConfigurationWithUserPackages.caisson.manifest.children.system.x86_64-linux.children.nixos.probe.children.system.x86_64-linux.children.home-manager;
        configOf = name: homeManagerConfigurations.${name}.value.config;
        adapterOf =
          name: homeManagerConfigurations.${name}.activation.profileAdapter homeManagerConfigurations.${name};
        drvPaths = builtins.map (package: package.drvPath);
        installedByTheNixosConfiguration =
          name:
          let
            config = configOf name;
            adapter = adapterOf name;
            step = config.home.activation.installPackages.data;
          in
          config.submoduleSupport.externalPackageInstall
          && config.home.profileDirectory == "/etc/profiles/per-user/${name}"
          && pkgs.lib.hasInfix "nixProfileRemove home-manager-path" step
          && !(pkgs.lib.hasInfix "INSTALL_CMD" step)
          && adapter.profiles.packages.path == "/etc/profiles/per-user/${name}"
          && adapter.profiles.packages.holds.drvPath == config.home.path.drvPath
          && adapter.profiles.packages.setBy == "systemConfiguration"
          && adapter.profiles.generations.setBy == "activation";
      in
      installedByTheNixosConfiguration "declared"
      && installedByTheNixosConfiguration "undeclared"
      && (adapterOf "plain").profiles.packages.setBy == "activation"
      && (configOf "plain").home.profileDirectory == "/home/plain/.nix-profile"
      && drvPaths nixosConfig.users.users.declared.packages == [ (configOf "declared").home.path.drvPath ]
      && nixosConfig.users.users.plain.packages == [ ]
      && !(nixosConfig.users.users ? undeclared)
      && nixosConfig.environment.etc ? "profiles/per-user/declared"
      &&
        drvPaths nixosConfig.environment.etc."profiles/per-user/undeclared".source.paths == [
          (configOf "undeclared").home.path.drvPath
        ]
      && !(nixosConfig.environment.etc ? "profiles/per-user/plain")
      && builtins.elem "/etc/profile.d" nixosConfig.environment.pathsToLink
      && nixosConfig.systemd.services ? home-manager-declared
      && nixosConfig.systemd.services ? home-manager-plain
      && nixosConfig.systemd.user.services ? home-manager-undeclared;

    # The home-manager configuration published as
    # `homeConfigurations."<user>@<host>"`, which a standalone
    # `home-manager switch` builds, is the home-manager configuration
    # the NixOS configuration activates: its activation package runs the
    # activation package that the unit of the NixOS configuration runs,
    # with the option set as without it. The marker of the NixOS configuration records
    # the digest of the `home.path` it
    # installed for each home-manager configuration that sets
    # `caisson.useUserPackages`, by the name of the marker file of that
    # home-manager configuration, and the drift step of that
    # home-manager configuration compares it with the `home.path` of
    # that home-manager configuration. The home-manager configuration
    # that leaves the option unset has no entry and no such comparison.
    aHomeManagerConfigurationThatSetsUseUserPackagesIsTheSameStandalone =
      let
        nixosConfig = nixosConfigurationWithUserPackages.nixosConfigurations.probe.config;
        homeManagerConfigurations =
          nixosConfigurationWithUserPackages.caisson.manifest.children.system.x86_64-linux.children.nixos.probe.children.system.x86_64-linux.children.home-manager;
        published = name: nixosConfigurationWithUserPackages.homeConfigurations."${name}@probe";
        unitRuns =
          unit: name:
          builtins.elem (published name).config.home.activationPackage.drvPath (
            builtins.attrNames (builtins.getContext unit.serviceConfig.ExecStart.text)
          );
        record = builtins.fromJSON nixosConfig.environment.etc."caisson/marker.json".text;
        digestOf = name: builtins.hashString "sha256" (toString (published name).config.home.path);
        step = name: (published name).activationPackage.activate.text;
      in
      (published "declared").activationPackage.drvPath
      == homeManagerConfigurations.declared.outputs.standaloneActivationPackage.drvPath
      && pkgs.lib.hasInfix (builtins.unsafeDiscardStringContext "exec ${homeManagerConfigurations.declared.outputs.activationPackage}/activate") (
        builtins.unsafeDiscardStringContext (step "declared")
      )
      && unitRuns nixosConfig.systemd.services.home-manager-declared "declared"
      && unitRuns nixosConfig.systemd.user.services.home-manager-undeclared "undeclared"
      && unitRuns nixosConfig.systemd.services.home-manager-plain "plain"
      &&
        builtins.attrNames record == [
          "identity"
          "profiles"
        ]
      &&
        record.profiles == {
          "home-manager-declared.json".packages = digestOf "declared";
          "home-manager-undeclared.json".packages = digestOf "undeclared";
        }
      && pkgs.lib.hasInfix "home-manager-declared.json" (step "declared")
      && pkgs.lib.hasInfix (digestOf "declared") (step "declared")
      && !(pkgs.lib.hasInfix ".profiles[$key][$name]" (step "plain"));

    # The same NixOS configuration writes the file
    # `/etc/caisson/marker.json`. The file holds the digest of the
    # system that the result of the childless evaluation of the NixOS
    # configuration builds.
    #
    # The system that the NixOS configuration builds has the units of
    # the home-manager configurations in it. So the digest in the file
    # is the digest of the system of the childless evaluation, and not
    # of the system that the NixOS configuration builds.
    #
    # Each home-manager configuration computes the same digest. The
    # standalone activation of each home-manager configuration, which
    # `home-manager switch` runs, compares that digest with the file
    # before it activates the home-manager configuration. Its `activate`
    # must therefore contain the digest and the path of the file.
    aNixosConfigurationRecordsWhatItsHomeManagerConfigurationsCompareAgainst =
      let
        nixosConfig = nixosConfigurationWithHomeManagerConfigurations.nixosConfigurations.probe.config;
        homeManagerConfigurations = [
          nixosConfigurationWithHomeManagerConfigurations.homeConfigurations."declared@probe"
          nixosConfigurationWithHomeManagerConfigurations.homeConfigurations."undeclared@probe"
        ];
        record = builtins.fromJSON nixosConfig.environment.etc."caisson/marker.json".text;
        digest = record.identity;
        childless =
          nixosConfigurationWithHomeManagerConfigurations.caisson.manifest.children.system.x86_64-linux.children.nixos.probe.childlessManifest.outputs.toplevel;
        comparesAgainstIt =
          homeManagerConfiguration:
          let
            step = homeManagerConfiguration.activationPackage.activate.text;
          in
          pkgs.lib.hasInfix digest step && pkgs.lib.hasInfix "/etc/caisson/marker.json" step;
      in
      builtins.attrNames record == [ "identity" ]
      && digest == builtins.hashString "sha256" childless.outPath
      && digest != builtins.hashString "sha256" nixosConfig.system.build.toplevel.outPath
      && builtins.all comparesAgainstIt homeManagerConfigurations;

    # The activation that a NixOS configuration runs for a configuration
    # nested in it checks nothing, and so it does not depend on the
    # childless evaluation of the NixOS configuration. Two versions of
    # the NixOS configuration that differ in a file of the NixOS
    # configuration alone have different systems, so their childless
    # evaluations differ too. The home-manager configuration and the nvf
    # configuration nested in them read nothing of that file: the
    # activation the NixOS configuration runs is the same derivation in
    # both versions, and the standalone activation, which embeds the
    # digest of the childless evaluation, differs.
    anActivationTheParentRunsChecksNothing =
      let
        versionOf =
          version:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.nixpkgs;
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ minimalNixosBase ];
                      environment.etc."probe/version".text = version;
                      users.users.alice = {
                        isNormalUser = true;
                        home = "/home/alice";
                      };
                      caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
                        ecosystemSrc = dependencies: dependencies.home-manager;
                        configModule.home.stateVersion = "25.05";
                      };
                      caisson.children.nvf.editor = lib.caisson.nvf.mkConfiguration {
                        ecosystemSrc = dependencies: dependencies.nvf;
                        configModule.vim.viAlias = true;
                      };
                    };
                };
              };
          };
        childrenOf =
          version:
          (versionOf version)
          .caisson.manifest.children.system.x86_64-linux.children.nixos.probe.children.system.x86_64-linux.children;
        alice = version: (childrenOf version).home-manager.alice.outputs;
        editor = version: (childrenOf version).nvf.editor.outputs;
        system = version: (versionOf version).nixosConfigurations.probe.config.system.build.toplevel;
      in
      (system "v1").drvPath != (system "v2").drvPath
      && (alice "v1").activationPackage.drvPath == (alice "v2").activationPackage.drvPath
      &&
        (alice "v1").standaloneActivationPackage.drvPath != (alice "v2").standaloneActivationPackage.drvPath
      && (editor "v1").activationPackage.drvPath == (editor "v2").activationPackage.drvPath
      &&
        (editor "v1").standaloneActivationPackage.drvPath != (editor "v2")
        .standaloneActivationPackage.drvPath
      && !(pkgs.lib.hasInfix "_caissonMarker" (editor "v1").activationPackage.text)
      && pkgs.lib.hasInfix "/etc/caisson/marker.json" (editor "v1")
      .standaloneActivationPackage.activate.text;

    # Only the configuration where an activation starts checks for
    # drift, against each configuration with an activation above it, up
    # to the first that stands alone.
    #
    # Here a NixOS configuration `outer` holds a NixOS configuration
    # `inner`, which holds the home-manager configuration `alice`, which
    # holds the nvf configuration `editor`.
    #
    # - The standalone activation of `editor` checks the marker of
    #   `alice` and the marker of `inner`, since `inner` can change
    #   `editor` through `caisson.forChildren` without changing `alice`.
    #   It checks nothing of `outer`, since `inner` stands alone.
    # - The standalone activation of `alice` checks `inner` alone, and
    #   activates `editor` without a check.
    # - `inner` and `alice` write their markers, and `outer` writes
    #   none.
    onlyWhereAnActivationStartsChecksForDrift =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.outer = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixpkgs;
                configModule =
                  { lib, ... }:
                  {
                    imports = [ minimalNixosBase ];
                    caisson.children.nixos.inner = lib.caisson.nixos.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.nixpkgs;
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ minimalNixosBase ];
                          users.users.alice = {
                            isNormalUser = true;
                            home = "/home/alice";
                          };
                          caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
                            ecosystemSrc = dependencies: dependencies.home-manager;
                            configModule =
                              { lib, ... }:
                              {
                                home.stateVersion = "25.05";
                                caisson.children.nvf.editor = lib.caisson.nvf.mkConfiguration {
                                  ecosystemSrc = dependencies: dependencies.nvf;
                                  configModule.vim.viAlias = true;
                                };
                              };
                          };
                        };
                    };
                  };
              };
            };
        };
        outer = top.caisson.manifest.children.system.x86_64-linux.children.nixos.outer;
        inner = outer.children.system.x86_64-linux.children.nixos.inner;
        alice = inner.children.system.x86_64-linux.children.home-manager.alice;
        editor = alice.children.system.x86_64-linux.children.nvf.editor;
        placesChecked =
          manifest:
          builtins.map (ancestor: "${ancestor.type}/${ancestor.name}") (
            hiveLib.caisson.integrations.checkedAncestorsOf manifest
          );
        aliceMarker = "$HOME/.local/state/caisson/markers/home-manager-alice.json";
        editorCheck = editor.outputs.standaloneActivationPackage.activate.text;
        aliceCheck = alice.outputs.standaloneActivationPackage.activate.text;
      in
      placesChecked editor == [
        "home-manager/alice"
        "nixos/inner"
      ]
      && placesChecked alice == [ "nixos/inner" ]
      && placesChecked inner == [ ]
      && pkgs.lib.hasInfix aliceMarker editorCheck
      && pkgs.lib.hasInfix "/etc/caisson/marker.json" editorCheck
      && pkgs.lib.hasInfix "/etc/caisson/marker.json" aliceCheck
      && !(pkgs.lib.hasInfix aliceMarker aliceCheck)
      && !(pkgs.lib.hasInfix "_caissonMarker" editor.outputs.activationPackage.text)
      && inner.value.config.environment.etc ? "caisson/marker.json"
      && alice.value.config.home.activation ? caissonActivationMarker
      && !(outer.value.config.environment.etc ? "caisson/marker.json");

    # A hjem configuration nested in a NixOS configuration is published
    # with its standalone activation as `caisson.activationPackage`. Its
    # `activate` checks the marker of the NixOS configuration, runs
    # `hjem standalone switch` with the manifest and the packages of the
    # hjem configuration, and then activates the profile nested in the
    # hjem configuration, without a check. The NixOS configuration writes
    # its marker for it. The standalone activation runs the activation
    # of the hjem configuration after the check. hjem's CLI serializes
    # the published value, and the activation stays out of what it
    # reads. A hjem configuration that is a top configuration publishes its
    # activation, which checks nothing.
    aHjemConfigurationHasAStandaloneActivation =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        top = probe.lib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.probe-nixos = lib.caisson.nixos.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    imports = [ probe.baseModule ];
                    caisson.children.hjem.probe = lib.caisson.hjem.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ probe.user ];
                          caisson.children.nvf.editor = lib.caisson.nvf.mkConfiguration {
                            ecosystemSrc = dependencies: dependencies.nvf;
                            configModule.vim.viAlias = true;
                          };
                        };
                    };
                  };
              };
            };
        };
        published = top.hjemConfigurations.probe;
        hjem =
          top.caisson.manifest.children.system.x86_64-linux.children.nixos.probe-nixos.children.system.x86_64-linux.children.hjem.probe;
        editor = hjem.children.system.x86_64-linux.children.nvf.editor;
        check = published.caisson.activationPackage.activate.text;
        activate = hjem.outputs.activationPackage.text;
        discard = builtins.unsafeDiscardStringContext;
        hasIn = text: needle: pkgs.lib.hasInfix (discard needle) (discard text);
        has = hasIn activate;
        standalone = probe.standalone.caisson.activationPackage;
      in
      published.caisson.activationPackage.drvPath == hjem.outputs.standaloneActivationPackage.drvPath
      && hasIn check "/etc/caisson/marker.json"
      && hasIn check "exec ${hjem.outputs.activationPackage}/activate"
      && has "standalone switch --config"
      && has "${editor.outputs.activationPackage}/activate"
      && !(has "${editor.outputs.standaloneActivationPackage}/activate")
      && top.nixosConfigurations.probe-nixos.config.environment.etc ? "caisson/marker.json"
      && !(
        builtins.getContext (builtins.toJSON published)
          ? ${discard published.caisson.activationPackage.drvPath}
      )
      && standalone.drvPath == probe.standalone.caisson.manifest.outputs.activationPackage.drvPath
      && pkgs.lib.hasInfix "standalone switch --config" standalone.text;

    # An nvf, a nixvim, and a nemacs configuration nested in a NixOS
    # configuration are each published with the standalone activation of
    # its profile as `activationPackage`, which checks the marker of the
    # NixOS configuration, and with the profile as `profile`. A top
    # configuration of each has the same two attributes, and its activation checks
    # nothing.
    aProfileIsPublishedWithItsStandaloneActivation =
      let
        nvfArgs = {
          ecosystemSrc = dependencies: dependencies.nvf;
          configModule.vim.viAlias = true;
        };
        nixvimArgs = {
          ecosystemSrc = dependencies: dependencies.nixvim;
          configModule.opts.number = true;
        };
        nemacsArgs = {
          configModule.bundles.hello.enable = true;
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.workstation = lib.caisson.nixos.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    imports = [ minimalNixosBase ];
                    caisson.children.nvf.editor = lib.caisson.nvf.mkConfiguration nvfArgs;
                    caisson.children.nixvim.editor = lib.caisson.nixvim.mkConfiguration nixvimArgs;
                    caisson.children.nemacs.editor = lib.caisson.nemacs.mkConfiguration nemacsArgs;
                  };
              };
            };
        };
        children =
          top.caisson.manifest.children.system.x86_64-linux.children.nixos.workstation.children.system.x86_64-linux.children;
        nestedIsPublished =
          integration: published:
          let
            inherit (children.${integration}.editor) outputs;
          in
          published.activationPackage.drvPath == outputs.standaloneActivationPackage.drvPath
          && published.profile == outputs.profile
          && pkgs.lib.hasInfix "/etc/caisson/marker.json" published.activationPackage.activate.text;
        topIsPublished =
          alone:
          alone ? profile
          && builtins.isString alone.activationPackage.drvPath
          && !(pkgs.lib.hasInfix "_caissonMarker" alone.activationPackage.text);
      in
      nestedIsPublished "nvf" top.configurations.nvf.editor
      && nestedIsPublished "nixvim" top.nixvimConfigurations.x86_64-linux.editor
      && nestedIsPublished "nemacs" top.configurations.nemacs.editor
      && top.nixosConfigurations.workstation.config.environment.etc ? "caisson/marker.json"
      && topIsPublished (hiveLib.caisson.nvf.mkTopConfiguration nvfArgs)
      && topIsPublished (hiveLib.caisson.nixvim.mkTopConfiguration nixvimArgs)
      && topIsPublished (hiveLib.caisson.nemacs.mkTopConfiguration nemacsArgs);

    # A configuration that the top configuration does not publish can only be
    # activated by an activation that starts above it, so it checks for
    # no drift, and its parent writes no marker for it. A NixOS
    # configuration that is the top configuration publishes none of the
    # configurations nested in it: here a home-manager, a hjem, and an
    # nvf configuration. Their standalone activations are their
    # activations, and the NixOS configuration writes no marker. The
    # same configurations under a structural top configuration are published,
    # check for drift, and get the marker
    # (`aNixosConfigurationRecordsWhatItsHomeManagerConfigurationsCompareAgainst`,
    # `aHjemConfigurationHasAStandaloneActivation`,
    # `aProfileIsPublishedWithItsStandaloneActivation`).
    aConfigurationTheTopDoesNotPublishChecksForNoDrift =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        nixosTop = probe.lib.caisson.nixos.mkTopConfiguration {
          configModule =
            { lib, ... }:
            {
              imports = [ probe.baseModule ];
              caisson.children.home-manager.probe = lib.caisson.home-manager.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.home-manager;
                configModule.home.stateVersion = "25.05";
              };
              caisson.children.hjem.probe = lib.caisson.hjem.mkConfiguration {
                configModule = probe.user;
              };
              caisson.children.nvf.editor = lib.caisson.nvf.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nvf;
                configModule.vim.viAlias = true;
              };
            };
        };
        inherit (nixosTop) config;
        childOf = integration: name: config.caisson.children.${integration}.${name}.x86_64-linux;
        checksNothing =
          manifest:
          hiveLib.caisson.integrations.checkedAncestorsOf manifest == [ ]
          &&
            manifest.outputs.standaloneActivationPackage.drvPath == manifest.outputs.activationPackage.drvPath;
      in
      !(config.environment.etc ? "caisson/marker.json")
      && config.systemd.services ? home-manager-probe
      && checksNothing (childOf "home-manager" "probe")
      && checksNothing (childOf "nvf" "editor")
      && checksNothing (childOf "hjem" "probe");

    # A NixOS configuration can be evaluated alone, with
    # `mkTopConfiguration`, or nested in a parent configuration under
    # `caisson.children.nixos`. The parent here gives the
    # configurations nested in it nothing. The NixOS configuration must then have the same
    # evaluation result in each position: its system is the same
    # derivation.
    #
    # A structural configuration and a flake-parts configuration each
    # declare the NixOS configuration as `probe`. Each parent
    # publishes it as `nixosConfigurations.probe`.
    aNixosConfigurationInsideAParentHasTheSameEvaluationResult =
      let
        probeArgs = {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule = {
            imports = [ minimalNixosBase ];
            networking.hostName = "probe";
          };
        };
        declaresTheProbe =
          { lib, ... }:
          {
            caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration probeArgs;
          };
        alone = hiveLib.caisson.nixos.mkTopConfiguration probeArgs;
        insideStructural =
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule = declaresTheProbe;
          }).nixosConfigurations.probe;
        insideFlake =
          (hiveLib.caisson.flake-parts.mkTopConfiguration {
            configModule = declaresTheProbe;
          }).nixosConfigurations.probe;
        systemOf = configuration: configuration.config.system.build.toplevel.drvPath;
      in
      systemOf insideStructural == systemOf alone && systemOf insideFlake == systemOf alone;

    # A flake publishes its manifest as the output `caisson.manifest`,
    # as a structural top configuration does, with the export record of what it
    # publishes. The name path of the record's entry for the NixOS
    # configuration, followed from that manifest through `children`,
    # leads to the NixOS configuration the flake publishes.
    aFlakePublishesItsManifestWithTheExportRecord =
      let
        flake = hiveLib.caisson.flake-parts.mkTopConfiguration {
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixpkgs;
                configModule = minimalNixosBase;
              };
            };
        };
        top = flake.caisson.manifest;
        entry = top.exportRecord.nixosConfigurations.probe;
        reached = builtins.foldl' (
          manifest: segment: manifest.children.${segment.type}.${segment.name}
        ) top entry.from.namePath;
      in
      top.type == "flake-parts"
      &&
        reached.value.config.system.build.toplevel.drvPath
        == flake.nixosConfigurations.probe.config.system.build.toplevel.drvPath;

    # A `lib.caisson.mkLib` call with no `conventions` that leaves
    # `pkgSets` out has the package config `default`, built from the
    # source resolved under the `nixpkgs` key with the package overlays
    # named `default` applied. A NixOS configuration runs on its set, and so does the
    # `perSystem` of a flake-parts configuration. A call that passes
    # `pkgSets = null` and no `conventions` has no package configs.
    # A call that resolves no `nixpkgs` source has no package configs.
    aMkLibCallThatLeavesPkgSetsOutHasTheDefault =
      let
        lib = inputs.caisson.lib.caisson.mkLib {
          dependencies = { inherit (inputs) nixpkgs flake-parts; };
          name = "implied";
          systems = [ "x86_64-linux" ];
          projects = _dependencies: { caisson = inputs.caisson; };
          defaultEcosystemSrc = dependencies: {
            nixpkgs-lib = dependencies.nixpkgs;
            nixos = dependencies.nixpkgs;
          };
          pkgOverlays = _lib: {
            default.overlay = _final: _prev: { pinnedWorldProbe = "the set of the implied config"; };
          };
        };
        flake = lib.caisson.flake-parts.mkTopConfiguration {
          configModule =
            { lib, ... }:
            {
              perSystem =
                { pkgs, ... }:
                {
                  legacyPackages.probe = pkgs.pinnedWorldProbe;
                };
              caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                configModule = minimalNixosBase;
              };
            };
        };
        withoutNixpkgs = inputs.caisson.lib.caisson.mkLib {
          dependencies = { inherit (inputs) nixpkgs-lib; };
          projects = _dependencies: { caisson = inputs.caisson; };
        };
        withNull = inputs.caisson.lib.caisson.mkLib {
          dependencies = { inherit (inputs) nixpkgs; };
          systems = [ "x86_64-linux" ];
          projects = _dependencies: { caisson = inputs.caisson; };
          defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
          pkgSets = null;
        };
      in
      builtins.attrNames lib.caisson-core.libManifest.pkgSets == [ "default" ]
      && withNull.caisson-core.libManifest.pkgSets == { }
      && flake.legacyPackages.x86_64-linux.probe == "the set of the implied config"
      && flake.nixosConfigurations.probe.pkgs.pinnedWorldProbe == "the set of the implied config"
      && withoutNixpkgs.caisson-core.libManifest.pkgSets == { };

    # A `lib.caisson.mkLib` call that leaves `projects` out lists
    # caisson, the dependency named `caisson`. The library has the
    # integrations of caisson, and its registries hold the entries of
    # caisson keyed `caisson/<name>`.
    aMkLibCallThatLeavesProjectsOutListsCaisson =
      let
        lib = inputs.caisson.lib.caisson.mkLib {
          dependencies = { inherit (inputs) nixpkgs-lib caisson; };
        };
        manifest = lib.caisson-core.libManifest;
      in
      lib ? caisson
      && lib.caisson ? nixos
      && lib.caisson ? flake-parts
      && builtins.attrNames manifest.projects == [ "caisson" ]
      && manifest.libOverlays ? "caisson/nixos"
      && lib.caisson.modules.nixos ? "caisson/default";

    # A call that gives `projects = dependencies: { inherit (dependencies) caisson; }`
    # gives the same library as a call that leaves `projects` out.
    aMkLibCallThatListsCaissonAloneMatchesTheDefault =
      let
        args = {
          dependencies = { inherit (inputs) nixpkgs-lib caisson; };
        };
        omitted = inputs.caisson.lib.caisson.mkLib args;
        given = inputs.caisson.lib.caisson.mkLib (
          args
          // {
            projects = dependencies: { inherit (dependencies) caisson; };
          }
        );
        registriesOf = lib: {
          projects = builtins.attrNames lib.caisson-core.libManifest.projects;
          libOverlays = builtins.attrNames lib.caisson-core.libManifest.libOverlays;
          modules = builtins.mapAttrs (_: builtins.attrNames) (lib.caisson.modules or { });
          names = builtins.attrNames (lib.caisson or { });
        };
      in
      registriesOf omitted == registriesOf given;

    # A call that gives `projects` lists the projects it returns and no
    # others: a call that lists `acme` alone does not list caisson, and
    # registers the same entries through `lib.caisson.mkLib` as through
    # caisson-core's `mkLib`.
    aMkLibCallThatGivesProjectsListsThoseAlone =
      let
        args = {
          dependencies = {
            inherit (inputs) nixpkgs-lib caisson;
            acme.evalDataDirs.ssh-keys.admins = ./conventions/with-package-configs/eval-data-dirs/ssh-keys/admins;
          };
          projects = dependencies: { inherit (dependencies) acme; };
        };
        throughCaisson = inputs.caisson.lib.caisson.mkLib args;
        throughCore = core.mkLib args;
        registriesOf = lib: {
          projects = builtins.attrNames lib.caisson-core.libManifest.projects;
          libOverlays = builtins.attrNames lib.caisson-core.libManifest.libOverlays;
          evalDataDirs = lib.caisson-core.libManifest.evalDataDirs;
        };
      in
      registriesOf throughCaisson == registriesOf throughCore
      && (registriesOf throughCaisson).projects == [ "acme" ]
      && !(throughCaisson.caisson-core.libManifest.libOverlays ? "caisson/nixos")
      && (registriesOf throughCaisson).evalDataDirs.ssh-keys ? "acme/admins";

    # `lib.caisson.conventions path` gives each mkLib argument that the
    # layout settles, and each gives the registrations and package
    # configs the call site written by hand gives: the same keys, and a
    # package config for each configuration under configs/nixpkgs.
    # A package config that ends up with no systems is refused when its
    # systems are read: when the mkLib call declares no systems, when it
    # declares an empty list, and when the module of the package config
    # sets an empty list. A package config with systems reads them.
    packageConfigsWithoutSystemsAreRefused =
      let
        throws = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
        systemsOf =
          libArgs: configModule:
          (inputs.caisson.lib.caisson.mkLib (
            libArgs
            // {
              pkgSets = lib: { probe = lib.caisson.nixpkgs.mkConfiguration { inherit configModule; }; };
            }
          )).caisson-core.libManifest.pkgSets.probe.systems;
      in
      systemsOf conventionsLibArgs { } == [ "x86_64-linux" ]
      && throws (systemsOf (builtins.removeAttrs conventionsLibArgs [ "systems" ]) { })
      && throws (systemsOf (conventionsLibArgs // { systems = [ ]; }) { })
      && throws (systemsOf conventionsLibArgs { caisson.nixpkgs.systems = [ ]; });

    # The lib manifest records the names of the namespaces of the lib,
    # `lib.caisson` among them since caisson is a listed project, and a
    # package config and each of its package sets record them for the
    # lib the package config is declared under.
    libAndPackageSetManifestsRecordNamespaces =
      let
        composed = inputs.caisson.lib.caisson.mkLib (
          conventionsLibArgs
          // {
            pkgSets = lib: { probe = lib.caisson.nixpkgs.mkConfiguration { configModule = { }; }; };
          }
        );
        libManifest = composed.caisson-core.libManifest;
        packageConfig = libManifest.pkgSets.probe;
        packageSet = packageConfig.children.nixpkgs.x86_64-linux;
        # The namespaces a manifest records, empty where it records none.
        namespacesOf = manifest: manifest.namespaces or { };
      in
      (namespacesOf libManifest).caisson or { } ? integrations
      && builtins.elem "mkLib" ((namespacesOf libManifest).caisson-core or [ ])
      && ((namespacesOf packageConfig).caisson-core or [ ]) != [ ]
      && ((namespacesOf packageSet).caisson-core or [ ]) != [ ]
      && builtins.elem "namespacesOf" ((namespacesOf packageSet).caisson.integrations or [ ]);

    # A definition under `caisson` in a package config that no option
    # declares is refused, though `config.nix` of nixpkgs takes any
    # other undeclared name as a free-form config value. One misspelled
    # option is refused, and so are two. The config handed to nixpkgs
    # holds `allowUnfree` and a free-form name that `config.nix` does
    # not declare. The overlay that `extraOverlays` names is applied.
    packageConfigsRefuseUndeclaredCaissonOptions =
      let
        throws = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
        probeOf =
          configModule:
          (inputs.caisson.lib.caisson.mkLib (
            conventionsLibArgs
            // {
              pkgOverlays = _lib: {
                marker.overlay = _final: _prev: { pinnedWorldMarker = "applied"; };
              };
              pkgSets = lib: { probe = lib.caisson.nixpkgs.mkConfiguration { inherit configModule; }; };
            }
          )).caisson-core.libManifest.pkgSets.probe;
        spelled = probeOf (
          { lib, ... }:
          {
            caisson.nixpkgs.extraOverlays = [ lib.caisson.pkgOverlays.marker ];
            allowUnfree = true;
            pinnedWorldFreeForm = "kept";
          }
        );
      in
      spelled.systems == [ "x86_64-linux" ]
      && spelled.config.allowUnfree
      && spelled.config.pinnedWorldFreeForm == "kept"
      && !(spelled.config ? caisson)
      && spelled.children.nixpkgs.x86_64-linux.value.pinnedWorldMarker == "applied"
      &&
        throws
          (probeOf (
            { lib, ... }:
            {
              caisson.nixpkgs.extraOverlay = [ lib.caisson.pkgOverlays.marker ];
            }
          )).systems
      &&
        throws
          (probeOf (
            { lib, ... }:
            {
              caisson.nixpkgs.extraOverlay = [ lib.caisson.pkgOverlays.marker ];
              caisson.nixpkgs.system = [ "x86_64-linux" ];
            }
          )).systems
      && throws (probeOf { caisson.overlays = [ ]; }).systems;

    conventionsGivesTheHandForms =
      let
        root = ./conventions/with-package-configs;
        conventions = inputs.caisson.lib.caisson.conventions root;
        byConventions = inputs.caisson.lib.caisson.mkLib (
          conventionsLibArgs
          // {
            root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
            conventions = inputs.caisson.lib.caisson.conventions;
          }
        );
        byHand = inputs.caisson.lib.caisson.mkLib (
          conventionsLibArgs
          // {
            root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
            modules = lib: lib.caisson.mkModules (root + "/modules");
            configs = lib: lib.caisson.mkModules (root + "/configs");
            libOverlays = lib: lib.caisson.mkLibOverlays (root + "/lib-overlays");
            pkgOverlays = lib: lib.caisson.mkPkgOverlays (root + "/pkg-overlays");
            evalDataDirs = lib: lib.caisson.mkEvalDataDirs (root + "/eval-data-dirs");
            sourceDirs = lib: lib.caisson.mkSourceDirs (root + "/source-dirs");
            pkgSets = lib: lib.caisson.nixpkgs.mkConfigurations { };
            packages = lib: lib.caisson.mkPackages (root + "/packages");
          }
        );
        registered = conventionsRegistriesOf byConventions;
      in
      builtins.attrNames conventions == [
        "configs"
        "evalDataDirs"
        "libOverlays"
        "modules"
        "packages"
        "pkgOverlays"
        "pkgSets"
        "sourceDirs"
      ]
      && registered == conventionsRegistriesOf byHand
      && registered.evalDataDirs.ssh-keys.admins == root + "/eval-data-dirs/ssh-keys/admins"
      && registered.sourceDirs.rust-crates.app == root + "/source-dirs/rust-crates/app"
      && byConventions.caisson.evalDataDirs == registered.evalDataDirs
      && byConventions.caisson.sourceDirs == registered.sourceDirs
      && registered.modules == { nixos = [ "conventions" ]; }
      && registered.configs == { nixpkgs = [ "probe" ]; }
      && registered.pkgSets == [ "probe" ]
      && byConventions.fromConventions
      && byConventions.caisson.root.path == root;

    # A registered NixOS configuration written without the closure
    # layer (`{ config, lib, ... }: { … }`) is refused with a `throw`
    # when the top configuration that declares it is read, and not with
    # Nix's missing-argument error, which `nix eval` reports as an
    # attribute the flake does not provide and `builtins.tryEval`
    # does not catch. The same configuration with the closure layer,
    # `closed`, evaluates.
    configWithoutTheClosureLayerIsRefused =
      let
        lib = core.mkLib (
          hiveLibArgs
          // {
            name = "no-closure";
            configs = lib: lib.caisson-core.mkModules ./no-closure;
          }
        );
        topWith =
          name:
          lib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.${name} = lib.caisson.nixos.mkConfiguration { };
              };
          };
        evaluates = top: (builtins.tryEval (builtins.deepSeq (builtins.attrNames top) true)).success;
      in
      !(evaluates (topWith "plain"))
      && evaluates (topWith "closed")
      && (topWith "closed").nixosConfigurations.closed.config.system.stateVersion == "25.05";

    # Where configs/nixpkgs registers nothing, the `pkgSets` of
    # `conventions` gives the package config `default`, with the
    # package overlays named `default` applied.
    conventionsWithoutPackageConfigsHasTheImpliedDefault =
      let
        root = ./conventions/without-package-configs;
        conventions = inputs.caisson.lib.caisson.conventions root;
        lib = inputs.caisson.lib.caisson.mkLib (
          conventionsLibArgs
          // {
            root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
          }
        );
        flake = lib.caisson.flake-parts.mkTopConfiguration {
          configModule = {
            perSystem =
              { pkgs, ... }:
              {
                legacyPackages.probe = pkgs.pinnedWorldProbe;
              };
          };
        };
      in
      builtins.attrNames (conventions.pkgSets lib) == [ "default" ]
      && builtins.attrNames lib.caisson-core.libManifest.pkgSets == [ "default" ]
      && flake.legacyPackages.x86_64-linux.probe == "the set of the implied config";

    # A mkLib call that registers more than the layout settles gives the
    # arguments it extends, and `conventions` gives the rest. Each
    # argument reads the directory under the root's path from the
    # library it receives: `lib.caisson.root.path`, in the core library
    # that `libOverlays` receives as in the bootstrap library that
    # `modules` receives, and `lib.caisson-core.libManifest.root.path`
    # in either.
    conventionsExtendThroughTheRootPath =
      let
        root = ./conventions/with-package-configs;
        lib = inputs.caisson.lib.caisson.mkLib (
          conventionsLibArgs
          // {
            root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
            libOverlays =
              lib:
              lib.caisson-core.mkLibOverlays (lib.caisson.root.path + "/lib-overlays")
              // {
                extra = lib.caisson-core.mkLibOverlay ./conventions/extra-overlay;
              };
            modules =
              lib:
              lib.caisson-core.mkModules (lib.caisson-core.libManifest.root.path + "/modules")
              // {
                structural.extra = lib.caisson.structural.mkModule ./conventions/extra;
              };
            pkgSets =
              lib:
              lib.caisson.nixpkgs.mkConfigurations { }
              // {
                extra = lib.caisson.nixpkgs.mkConfiguration { configModule = { }; };
              };
            extraLibOverlayImports = lib: [ lib.caisson-core.libManifest.libOverlays.extra ];
          }
        );
        registered = conventionsRegistriesOf lib;
      in
      registered.modules == {
        nixos = [ "conventions" ];
        structural = [ "extra" ];
      }
      && registered.configs == { nixpkgs = [ "probe" ]; }
      &&
        registered.pkgSets == [
          "extra"
          "probe"
        ]
      && lib.fromConventions
      && lib.fromExtraOverlay;

    # `conventions` written for another version of caisson: a field it
    # does not give is no registration, so it declares no package config
    # where it gives no `pkgSets`; a field that names no argument of
    # mkLib is ignored.
    conventionsSkew =
      let
        root = ./conventions/with-package-configs;
        lib = inputs.caisson.lib.caisson.mkLib (
          conventionsLibArgs
          // {
            root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
            conventions = path: {
              modules = lib: lib.caisson.mkModules (path + "/modules");
              aRegistryOfALaterVersion = throw "an unknown field was read";
            };
          }
        );
        registered = conventionsRegistriesOf lib;
      in
      registered.modules == {
        nixos = [ "conventions" ];
      }
      && registered.configs == { }
      && registered.pkgSets == [ ];

    # A call that gives a root with a path and leaves `conventions` out
    # registers what `lib.caisson.conventions` gives for the root's
    # path.
    conventionsDefaultWithARoot =
      let
        root = ./conventions/with-package-configs;
        rootArgs = conventionsLibArgs // {
          root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
        };
        byDefault = inputs.caisson.lib.caisson.mkLib rootArgs;
        byConventions = inputs.caisson.lib.caisson.mkLib (
          rootArgs // { conventions = inputs.caisson.lib.caisson.conventions; }
        );
        registered = conventionsRegistriesOf byDefault;
      in
      registered == conventionsRegistriesOf byConventions
      && registered.modules == { nixos = [ "conventions" ]; }
      && registered.configs == { nixpkgs = [ "probe" ]; }
      && registered.pkgSets == [ "probe" ]
      && byDefault.fromConventions;

    # A call that gives `conventions = lib.caisson.conventions` registers
    # the same package configs through `lib.caisson.mkLib` as through
    # caisson-core's `mkLib`: `default` for a root that registers
    # nothing under configs/nixpkgs, and one package config for each
    # configuration registered there.
    explicitConventionsGiveTheSamePackageConfigsThroughEitherMkLib =
      let
        namesThrough =
          mkLib: root:
          builtins.attrNames
            (mkLib (
              conventionsLibArgs
              // {
                root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
                conventions = inputs.caisson.lib.caisson.conventions;
              }
            )).caisson-core.libManifest.pkgSets;
        through = root: {
          caisson = namesThrough inputs.caisson.lib.caisson.mkLib root;
          core = namesThrough core.mkLib root;
        };
      in
      through ./conventions/without-package-configs == {
        caisson = [ "default" ];
        core = [ "default" ];
      }
      &&
        through ./conventions/with-package-configs == {
          caisson = [ "probe" ];
          core = [ "probe" ];
        };

    # A call with no root gets no `conventions`, and neither does a call
    # whose root has a null path: each evaluates, registers nothing from
    # a directory, and has the package config `default`.
    conventionsNoDefaultWithoutARoot =
      let
        unrooted = conventionsRegistriesOf (inputs.caisson.lib.caisson.mkLib conventionsLibArgs);
        pathless = conventionsRegistriesOf (
          inputs.caisson.lib.caisson.mkLib (
            conventionsLibArgs
            // {
              root = inputs.caisson.lib.caisson.roots.mkRoot {
                outPath = ./conventions/with-package-configs;
              } null;
            }
          )
        );
        empty = registered: registered.modules == { } && registered.configs == { };
      in
      empty unrooted
      && unrooted.pkgSets == [ "default" ]
      && empty pathless
      && pathless.pkgSets == [ "default" ];

    # `conventions = null` turns the default off: a call with a root
    # registers nothing from the directories under its path and has
    # the package config `default`.
    conventionsNullRegistersNothing =
      let
        root = ./conventions/with-package-configs;
        registered = conventionsRegistriesOf (
          inputs.caisson.lib.caisson.mkLib (
            conventionsLibArgs
            // {
              root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
              conventions = null;
            }
          )
        );
      in
      registered.modules == { }
      && registered.configs == { }
      && registered.libOverlays == [ ]
      && registered.pkgOverlays == [ ]
      && !(registered.evalDataDirs ? ssh-keys)
      && !(registered.sourceDirs ? rust-crates)
      && registered.pkgSets == [ "default" ];

    # A `conventions` the call gives wins over the default: a function
    # that gives `modules` alone registers no configuration and no
    # package config.
    conventionsGivenWinsOverTheDefault =
      let
        root = ./conventions/with-package-configs;
        registered = conventionsRegistriesOf (
          inputs.caisson.lib.caisson.mkLib (
            conventionsLibArgs
            // {
              root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
              conventions = path: {
                modules = lib: lib.caisson.mkModules (path + "/modules");
              };
            }
          )
        );
      in
      registered.modules == {
        nixos = [ "conventions" ];
      }
      && registered.configs == { }
      && registered.pkgSets == [ ];

    # A registry argument the call gives wins over the field of the
    # default `conventions`, and the default gives the rest.
    conventionsRegistryArgumentWinsOverTheDefault =
      let
        root = ./conventions/with-package-configs;
        registered = conventionsRegistriesOf (
          inputs.caisson.lib.caisson.mkLib (
            conventionsLibArgs
            // {
              root = inputs.caisson.lib.caisson.roots.mkRoot { outPath = root; } root;
              modules = lib: {
                structural.extra = lib.caisson.structural.mkModule ./conventions/extra;
              };
            }
          )
        );
      in
      registered.modules == {
        structural = [ "extra" ];
      }
      && registered.configs == { nixpkgs = [ "probe" ]; }
      && registered.pkgSets == [ "probe" ];

    # A structural top configuration exports the data directories its
    # composition registers itself: `caisson.evalDataDirs.exported` and
    # `caisson.sourceDirs.exported` keep the local entries by default.
    # A composition that lists the project reads each exported entry
    # under `<kind>.<project>/<name>`, as it reads an exported module,
    # and an entry the producer took from a project it lists leaves
    # only when a selector names it. A selector that returns nothing
    # exports nothing.
    dataDirsExportToListingProjects =
      let
        root = ./conventions/with-package-configs;
        producerLib = inputs.caisson.lib.caisson.mkLib (
          conventionsLibArgs
          // {
            name = "producer";
            projects = _dependencies: {
              caisson = inputs.caisson;
              upstream = {
                evalDataDirs.ssh-keys.upstream-admins = root + "/eval-data-dirs/ssh-keys/admins";
              };
            };
            evalDataDirs = lib: lib.caisson.mkEvalDataDirs (root + "/eval-data-dirs");
            sourceDirs = lib: lib.caisson.mkSourceDirs (root + "/source-dirs");
          }
        );
        producerWith =
          configModule:
          producerLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            inherit configModule;
          };
        producer = producerWith { };
        consumerOf =
          top:
          inputs.caisson.lib.caisson.mkLib (
            conventionsLibArgs
            // {
              name = "consumer";
              projects = _dependencies: {
                caisson = inputs.caisson;
                producer = top;
              };
            }
          );
        consumer = consumerOf producer;
        silent = consumerOf (producerWith {
          caisson.evalDataDirs.exported = _: { };
          caisson.sourceDirs.export.enabled = false;
        });
      in
      producer.evalDataDirs == {
        ssh-keys.admins = root + "/eval-data-dirs/ssh-keys/admins";
      }
      && builtins.attrNames producer.sourceDirs.rust-crates == [ "app" ]
      &&
        consumer.caisson.evalDataDirs == {
          ssh-keys."producer/admins" = root + "/eval-data-dirs/ssh-keys/admins";
        }
      && consumer.caisson.sourceDirs.rust-crates."producer/app" == producer.sourceDirs.rust-crates.app
      && consumer.caisson-core.libManifest.evalDataDirProjects.ssh-keys."producer/admins" == "producer"
      && silent.caisson.evalDataDirs == { }
      && silent.caisson.sourceDirs == { };

    # The NixOS integration records what `nixos-rebuild` reads from a
    # configuration: the system, the VM, the VM with a boot loader,
    # and the images. Each is a reference into `config.system.build`
    # of the real NixOS. The system and both VMs are derivations, and
    # NixOS offers at least one image.
    aNixosConfigurationRecordsItsSystemItsVmsAndItsImages =
      let
        outputs = nixosEvaluationLib.caisson.evalManifest.childlessManifest.outputs;
      in
      builtins.isString outputs.toplevel.drvPath
      && builtins.isString outputs.vm.drvPath
      && builtins.isString outputs.vmWithBootLoader.drvPath
      && builtins.isAttrs outputs.images
      && outputs.images != { };

    # The same for a home-manager configuration. A home-manager
    # configuration evaluated alone and the same home-manager
    # configuration nested in a structural configuration build
    # the same activation package.
    #
    # A home-manager configuration nested in a NixOS
    # configuration is given the home directory, the user ID and the
    # Nix package of the NixOS configuration, by modules that the NixOS
    # configuration passes to its home-manager configurations by
    # default. A home-manager configuration that passes `moduleImports`
    # selects its modules itself and gets none of them. The activation
    # package that the NixOS configuration runs for such a home-manager
    # configuration must be the same as that of the home-manager
    # configuration evaluated alone. What the top configuration publishes for
    # it is the standalone activation, which checks the marker of the
    # NixOS configuration first.
    aHomeManagerConfigurationInsideAParentIsTheSameHomeManagerConfiguration =
      let
        homeManagerConfiguration = {
          ecosystemSrc = dependencies: dependencies.home-manager;
          configModule = {
            home.username = "probe";
            home.homeDirectory = "/home/probe";
            home.stateVersion = "25.05";
          };
        };
        alone = hiveLib.caisson.home-manager.mkTopConfiguration homeManagerConfiguration;
        insideStructural =
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.home-manager.probe = lib.caisson.home-manager.mkConfiguration homeManagerConfiguration;
              };
          }).homeConfigurations.probe;
        insideNixos =
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.parent = lib.caisson.nixos.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.nixpkgs;
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ minimalNixosBase ];
                      users.users.probe = {
                        isNormalUser = true;
                        home = "/home/probe";
                      };
                      caisson.children.home-manager.probe = lib.caisson.home-manager.mkConfiguration (
                        homeManagerConfiguration // { moduleImports = _lib: [ ]; }
                      );
                    };
                };
              };
          }).homeConfigurations."probe@parent";
        activationOf = configuration: configuration.activationPackage.drvPath;
      in
      activationOf insideStructural == activationOf alone
      && insideNixos.config.home.activationPackage.drvPath == activationOf alone;

    # A structural configuration, which builds nothing, exports the
    # registry entries its selectors choose when it is evaluated alone.
    # Nested in a parent structural configuration, it exports none of
    # them to the parent, which exports the registry entries its own
    # selectors choose.
    aStructuralConfigurationInsideAParentExportsNoRegistryEntry =
      let
        selects = {
          caisson.libOverlays.exported = overlays: { inherit (overlays) "caisson/structural"; };
        };
        alone = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule = selects;
        };
        parent = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.libOverlays.exported = _overlays: { };
              caisson.children.structural.inner = lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule = selects;
              };
            };
        };
      in
      builtins.attrNames alone.libOverlays == [ "caisson/structural" ] && parent.libOverlays == { };

    # The same for a flake. A flake-parts configuration can be the
    # top configuration of a flake, or it can be nested in a parent
    # configuration under `caisson.children.flake-parts`. A
    # nested flake publishes its NixOS configurations through its
    # parent.
    #
    # The flake here declares a NixOS configuration. The flake is
    # evaluated alone, nested in a flake-parts configuration, and nested
    # in a structural configuration. The parents give the configurations
    # nested in them nothing. Each of these top configurations publishes the NixOS configuration as
    # `nixosConfigurations.probe`, and its system is the same
    # derivation in each.
    aFlakeInsideAParentPublishesTheSameNixosConfiguration =
      let
        flake = {
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixpkgs;
                configModule = {
                  imports = [ minimalNixosBase ];
                  networking.hostName = "probe";
                };
              };
            };
        };
        declaresTheFlake =
          { lib, ... }:
          {
            caisson.children.flake-parts.inner = lib.caisson.flake-parts.mkConfiguration flake;
          };
        alone = hiveLib.caisson.flake-parts.mkTopConfiguration flake;
        insideFlake = hiveLib.caisson.flake-parts.mkTopConfiguration {
          configModule = declaresTheFlake;
        };
        insideStructural = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule = declaresTheFlake;
        };
        systemOf = top: top.nixosConfigurations.probe.config.system.build.toplevel.drvPath;
      in
      builtins.attrNames insideFlake.nixosConfigurations == [ "probe" ]
      && builtins.attrNames insideStructural.nixosConfigurations == [ "probe" ]
      && systemOf insideFlake == systemOf alone
      && systemOf insideStructural == systemOf alone;

    # An integration declares `top` when a configuration of it can be
    # a top configuration, and only then has `mkTopConfiguration`. A colmena
    # configuration and a disko configuration are always nested in a
    # parent configuration, so their integrations declare no `top`.
    onlyAnIntegrationDeclaringTopHasMkTopConfiguration =
      hiveLib.caisson.nixos ? mkTopConfiguration
      && hiveLib.caisson.nix-darwin ? mkTopConfiguration
      && hiveLib.caisson.home-manager ? mkTopConfiguration
      && hiveLib.caisson.hjem ? mkTopConfiguration
      && hiveLib.caisson.structural ? mkTopConfiguration
      && hiveLib.caisson.flake-parts ? mkTopConfiguration
      && !(hiveLib.caisson.caisson-colmena ? mkTopConfiguration)
      && !(hiveLib.caisson.caisson-disko ? mkTopConfiguration)
      && !(hiveLib.caisson.disko ? mkTopConfiguration);

    # A colmena configuration with the attribute name `colmenaHive`,
    # nested in a top configuration, fills the `colmenaHive` output of the
    # top configuration. The nodes of the hive are the NixOS configurations
    # that the colmena configuration declares. The top configuration also publishes them
    # as `nixosConfigurations`, so the node of the hive and the
    # published NixOS configuration are the same evaluation result.
    colmenaHiveEvaluatesEndToEnd =
      let
        top = colmenaTop {
          probe-node = {
            imports = [ minimalNixosBase ];
            networking.hostName = "probe";
            deployment.targetHost = "probe";
          };
        };
        hive = top.colmenaHive;
        node = top.nixosConfigurations.probe-node;
      in
      hive.__schema == (inputs.colmena.lib.makeHive { }).__schema
      && hive.toplevel.probe-node.drvPath == node.config.system.build.toplevel.drvPath
      && hive.deploymentConfig.probe-node.targetHost == "probe"
      && hive.metaConfig.allowApplyAll == false
      && builtins.attrNames (hive.evalSelectedDrvPaths [ "probe-node" ]) == [ "probe-node" ];

    # A node is the NixOS configuration nixos.mkConfiguration builds from
    # the same module, with colmena's deployment options declared by
    # default: the deployment module leaves the system untouched. A
    # `targetHost` the node leaves unset is the node's host name.
    colmenaNodesAreNixosConfigurations =
      let
        nixosModule = {
          imports = [ minimalNixosBase ];
          networking.hostName = "probe";
        };
        top = colmenaTop { probe = nixosModule; };
        node = top.colmenaHive.nodes.probe;
        system = hiveLib.caisson.nixos.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule = nixosModule;
        };
      in
      node.config.system.build.toplevel.drvPath == system.config.system.build.toplevel.drvPath
      && node.options ? deployment
      && node.config.deployment.targetHost == "probe"
      && top.colmenaHive.deploymentConfig.probe.targetHost == "probe"
      && node.pkgs.hello.drvPath == pkgs.hello.drvPath;

    # A node's `colmena-deployment` NixOS module imports colmena's
    # modules from the colmena source that the caisson-colmena
    # configuration selects with `ecosystemSrc`, the source that builds
    # the hive. Here that source is colmena with a `deploymentOptions`
    # module that also declares the `marked` option, and the node has
    # that option.
    colmenaNodesImportTheSourceOfTheirColmenaConfiguration =
      let
        upstream = inputs.colmena.nixosModules.deploymentOptions;
        marked = inputs.colmena // {
          nixosModules = inputs.colmena.nixosModules // {
            deploymentOptions = pkgs.lib.setFunctionArgs (args: {
              imports = [ (upstream args) ];
              options.marked = pkgs.lib.mkOption {
                type = pkgs.lib.types.bool;
                default = true;
              };
            }) (pkgs.lib.functionArgs upstream);
          };
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                ecosystemSrc = _dependencies: marked;
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                      configModule = minimalNixosBase;
                    };
                  };
              };
            };
        };
        node = top.colmenaHive.nodes.probe;
      in
      node.options ? marked && node.config.marked;

    # The `targetHost` of a node defaults to its
    # `networking.fqdnOrHostName`. A node named with dots has its whole
    # name, a node with a domain has its host name and domain, and the
    # nodes `web` that the structural configurations `a` and `b` each
    # declare, published as `a/web` and `b/web`, have their host name
    # `web`. A node that sets `targetHost` to `null` keeps it, which
    # leaves the node to local deployment.
    colmenaTargetHostIsTheHostName =
      let
        nodeBase = {
          imports = [ minimalNixosBase ];
        };
        group =
          lib:
          lib.caisson.structural.mkConfiguration {
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.web = lib.caisson.nixos.mkConfiguration {
                  configModule = nodeBase;
                };
              };
          };
        hive =
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      caisson.children.structural = {
                        a = group lib;
                        b = group lib;
                      };
                      caisson.children.nixos = {
                        "db.example.org" = lib.caisson.nixos.mkConfiguration { configModule = nodeBase; };
                        cache = lib.caisson.nixos.mkConfiguration {
                          configModule = nodeBase // {
                            networking.domain = "example.net";
                          };
                        };
                        local = lib.caisson.nixos.mkConfiguration {
                          configModule = nodeBase // {
                            deployment.targetHost = null;
                          };
                        };
                      };
                    };
                };
              };
          }).colmenaHive;
      in
      builtins.mapAttrs (_: deployment: deployment.targetHost) hive.deploymentConfig == {
        "a/web" = "web";
        "b/web" = "web";
        "db.example.org" = "db.example.org";
        cache = "cache.example.net";
        local = null;
      };

    # A node without colmena's deployment options is refused when the
    # hive reads it. A NixOS configuration that selects its modules
    # itself leaves out the deployment module.
    colmenaRefusesNodesWithoutDeployment =
      !(builtins.tryEval
        (colmenaTopWith { moduleImports = _lib: [ ]; } { plain = minimalNixosBase; })
        .colmenaHive.nodes.plain
      ).success;

    # Node names colmena's flat hive reserved (meta, defaults, network)
    # are ordinary names here. A node is an evaluated NixOS
    # configuration, so its module takes its host name from its
    # definitions rather than from a `name` argument.
    colmenaNodesAreNamedFreely =
      let
        hive =
          (colmenaTop (
            builtins.mapAttrs
              (hostName: peer: {
                imports = [ minimalNixosBase ];
                networking.hostName = hostName;
                deployment.targetHost = peer;
                deployment.tags = [ peer ];
              })
              {
                meta = "defaults";
                defaults = "network";
                network = "meta";
              }
          )).colmenaHive;
      in
      builtins.attrNames hive.deploymentConfig == [
        "defaults"
        "meta"
        "network"
      ]
      && hive.deploymentConfig.meta.targetHost == "defaults"
      && hive.nodes.network.config.networking.hostName == "network"
      && builtins.attrNames (hive.evalSelected [ "meta" ]) == [ "meta" ];

    # Names colmena's `--on` filter cannot express are refused at hive
    # evaluation.
    colmenaRefusesUnaddressableNames =
      let
        refused =
          nodeName:
          !(builtins.tryEval (colmenaTop { ${nodeName} = minimalNixosBase; }).colmenaHive.nodes).success;
      in
      refused "a,b" && refused "@tagged" && refused "";

    # A node is a single evaluation result. A NixOS configuration
    # nested in a colmena configuration whose children are
    # evaluated for two systems has an evaluation result for each
    # system, and the hive refuses it. The top configuration still publishes each
    # evaluation result as a NixOS configuration, and each evaluates,
    # so it is the hive that refuses them. When the children of the
    # colmena configuration are evaluated for a single system, the same
    # top configuration has a single node.
    colmenaRefusesNodesEvaluatedMoreThanOnce =
      let
        systems = [
          "x86_64-linux"
          "aarch64-linux"
        ];
        twoSystemsLib = core.mkLib {
          dependencies = { inherit (inputs) nixpkgs colmena; };
          inherit systems;
          projects = _dependencies: { caisson = inputs.caisson; };
          defaultEcosystemSrc = dependencies: {
            nixpkgs-lib = dependencies.nixpkgs;
            nixos = dependencies.nixpkgs;
          };
          pkgSets = _lib: {
            default =
              { name, parent }:
              {
                _type = "caisson-manifest";
                type = "nixpkgs";
                inherit name parent;
                children.nixpkgs = pkgs.lib.genAttrs systems (system: {
                  _type = "caisson-manifest";
                  type = "nixpkgs";
                  name = system;
                  value = import inputs.nixpkgs { inherit system; };
                });
              };
          };
        };
        topFor =
          childSystems:
          twoSystemsLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      caisson.forChildren.systems = childSystems;
                      caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                        configModule = minimalNixosBase;
                      };
                    };
                };
              };
          };
        both = topFor systems;
        one = topFor [ "x86_64-linux" ];
      in
      builtins.attrNames both.nixosConfigurations == [
        "aarch64-linux/probe"
        "x86_64-linux/probe"
      ]
      && both.nixosConfigurations."aarch64-linux/probe".pkgs.stdenv.hostPlatform.system == "aarch64-linux"
      && both.nixosConfigurations."x86_64-linux/probe".pkgs.stdenv.hostPlatform.system == "x86_64-linux"
      && !(builtins.tryEval (builtins.attrNames both.colmenaHive.nodes)).success
      && builtins.attrNames one.colmenaHive.nodes == [ "probe" ];

    # colmena's command refuses a hive whose schema version it does not
    # read. The hive asserts its schema against the schema of the
    # `makeHive` of the colmena source it is evaluated with, so a colmena
    # whose schema has moved refuses the hive when it is evaluated. The
    # colmena here is the pinned colmena with the schema of its
    # `makeHive` changed.
    colmenaRefusesAColmenaWithAnotherSchema =
      let
        movedSchema = inputs.colmena // {
          lib = inputs.colmena.lib // {
            makeHive = hive: inputs.colmena.lib.makeHive hive // { __schema = "v0.0"; };
          };
        };
        topWith =
          ecosystemSrc:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                  ecosystemSrc = _dependencies: ecosystemSrc;
                  configModule =
                    { lib, ... }:
                    {
                      caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                        configModule = minimalNixosBase;
                      };
                    };
                };
              };
          };
      in
      (topWith inputs.colmena).colmenaHive.__schema == (inputs.colmena.lib.makeHive { }).__schema
      && !(builtins.tryEval (topWith movedSchema).colmenaHive).success;

    # `colmena eval` calls the hive's `introspect` with a function of
    # `{ lib, pkgs, nodes }`. The hive hands it the composed library,
    # the nodes, and the package set the selection applying to the
    # colmena configuration picks for its system. A colmena
    # configuration constructed without a `system` has no system, so it
    # takes the system of the evaluating machine, which this pure
    # evaluation lacks: the hive still hands over the library and the
    # nodes, and refuses when the function reads `pkgs`. A colmena
    # configuration constructed with a `system` hands over the set for
    # that system without the evaluating machine, its nodes are
    # evaluated for it, and a system outside the systems in force where
    # it is declared is refused.
    colmenaIntrospectHandsOverTheNodes =
      let
        probe = {
          imports = [ minimalNixosBase ];
          networking.hostName = "probe";
        };
        topWith =
          extra:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration (
                  {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                          configModule = probe;
                        };
                      };
                  }
                  // extra
                );
              };
          };
        withoutTop = topWith { };
        withoutPkgs = withoutTop.colmenaHive;
        withSystemTop = topWith { system = "x86_64-linux"; };
        withSystemDeclared = withSystemTop.colmenaHive;
        readProbe = { pkgs, ... }: pkgs.pinnedWorldProbe;
        readNodeSystems =
          { nodes, ... }: builtins.mapAttrs (_: node: node.pkgs.stdenv.hostPlatform.system) nodes;
        outsideDeclared = (topWith { system = "riscv64-linux"; }).colmenaHive;
        readNodes =
          { lib, nodes, ... }:
          lib ? caisson-core
          && builtins.mapAttrs (_: node: node.config.networking.hostName) nodes == { probe = "probe"; };
        readPkgs = { pkgs, ... }: pkgs.hello.drvPath;
        # The set for a colmena configuration that has a system.
        withSystem = hiveLib.caisson.caisson-colmena.introspectPkgsOf {
          system = "x86_64-linux";
          inherit (hiveLib.caisson-core.libManifest) pkgSets;
        };
      in
      withoutPkgs.introspect readNodes
      && !(builtins.tryEval (withoutPkgs.introspect readPkgs)).success
      && withSystem.pinnedWorldProbe == "the set the composition declares"
      && withSystemDeclared.introspect readNodes
      && withSystemDeclared.introspect readProbe == "the set the composition declares"
      && withSystemDeclared.introspect readNodeSystems == { probe = "x86_64-linux"; }
      && withSystemTop.caisson.manifest.children.caisson-colmena.colmenaHive.system == "x86_64-linux"
      && !(withoutTop.caisson.manifest.children.caisson-colmena.colmenaHive ? system)
      && withSystemTop.nixosConfigurations.probe.config.networking.hostName == "probe"
      && !(builtins.tryEval (builtins.deepSeq outsideDeclared.introspect true)).success;

    # A configuration whose evaluation result has no system, such as a
    # colmena configuration constructed without a `system`, has the
    # check `evaluation` for each system in force where it is declared,
    # and its `caisson.checks` annotate that check there:
    # `enable = false` turns it off, and a `description` replaces its
    # description. An entry with a `derivation` is listed under its
    # name and fails there. The checks of the NixOS configuration
    # `good` beside it and of the top configuration evaluate in each case.
    checksOfAConfigurationWithoutSystem =
      let
        topWith =
          colmenaModule:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                  configModule = colmenaModule;
                };
                caisson.children.nixos.good = lib.caisson.nixos.mkConfiguration {
                  configModule = minimalNixosBase;
                };
              };
          };
        checksOf = top: top.checks.x86_64-linux;
        evaluates = top: name: (builtins.tryEval (checksOf top).${name}.drvPath).success;
        othersEvaluate = top: evaluates top "registries" && evaluates top "toplevel";
        plain = topWith { };
        off = topWith { caisson.checks.evaluation.enable = false; };
        described = topWith { caisson.checks.evaluation.description = "the hive evaluates"; };
        declared = topWith {
          caisson.checks.smoke = {
            derivation = pkgs.hello;
            category = "build";
          };
        };
      in
      builtins.attrNames (checksOf plain) == [
        "evaluation"
        "registries"
        "toplevel"
      ]
      && evaluates plain "evaluation"
      && othersEvaluate plain
      &&
        builtins.attrNames (checksOf off) == [
          "registries"
          "toplevel"
        ]
      && othersEvaluate off
      &&
        described.caisson.manifest.checkRecord.x86_64-linux.evaluation.description == "the hive evaluates"
      &&
        builtins.attrNames (checksOf declared) == [
          "registries"
          "smoke"
          "toplevel"
        ]
      && !(evaluates declared "smoke")
      && othersEvaluate declared;

    # A structural configuration groups NixOS configurations so the
    # group can be declared wherever NixOS configurations are, as a
    # unit. The same group of NixOS configurations is declared under a
    # structural top configuration and inside a colmena configuration: each NixOS
    # configuration has the same evaluation result in both places, the
    # top configuration publishes the NixOS configurations under their names, and the
    # colmena configuration finds its nodes through the group, under
    # the same names.
    structuralGroupsNixosConfigurationsForReuse =
      let
        group =
          lib:
          lib.caisson.structural.mkConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos = lib.genAttrs [ "host-1" "host-2" ] (
                  hostName:
                  lib.caisson.nixos.mkConfiguration {
                    configModule = {
                      imports = [ minimalNixosBase ];
                      networking.hostName = hostName;
                    };
                  }
                );
              };
          };
        plain = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.structural.hosts = group lib;
            };
        };
        deployed = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.structural.hosts = group lib;
                  };
              };
            };
        };
        drvOf = evaluated: evaluated.config.system.build.toplevel.drvPath;
        hive = deployed.colmenaHive;
      in
      builtins.attrNames plain.nixosConfigurations == [
        "host-1"
        "host-2"
      ]
      &&
        builtins.attrNames hive.nodes == [
          "host-1"
          "host-2"
        ]
      && drvOf plain.nixosConfigurations.host-1 == drvOf hive.nodes.host-1
      && hive.nodes.host-2.config.networking.hostName == "host-2"
      && hive.deploymentConfig.host-1.targetHost == "host-1"
      && drvOf deployed.nixosConfigurations.host-2 == drvOf hive.nodes.host-2;

    # Structural configurations nested in a colmena configuration group its
    # NixOS configurations, and each group gives its NixOS
    # configurations modules, which is what colmena's `defaults` and
    # per-node modules are for. Two groups add different modules to the
    # default of the NixOS configurations that each group declares: the
    # NixOS configurations a, b and c get the first, d and e the
    # second. Each module also tags its NixOS configurations with the
    # name of the group, so `colmena apply --on @first` selects the
    # first group. Every node gets the module and the tag of its group
    # and not the other, and every NixOS configuration is a node of the
    # hive.
    structuralGroupsInsideColmenaGiveTheirNixosConfigurationsModules =
      let
        groupModule = groupName: {
          environment.etc.group-name.text = groupName;
          deployment.tags = [ groupName ];
        };
        # The module of each group, registered as `group-first` and
        # `group-second`, since a default holds registry entries alone.
        groupsLib = core.mkLib (
          hiveLibArgs
          // {
            modules = lib: {
              nixos = builtins.listToAttrs (
                builtins.map
                  (groupName: {
                    name = "group-${groupName}";
                    value = lib.caisson-core.mkModule "nixos" ({ ... }: groupModule groupName);
                  })
                  [
                    "first"
                    "second"
                  ]
              );
            };
          }
        );
        group =
          lib: groupName: hostNames:
          lib.caisson.structural.mkConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.forChildren.extraDefaultModuleImports.nixos = lib: [
                  lib.caisson.modules.nixos."group-${groupName}"
                ];
                caisson.children.nixos = lib.genAttrs hostNames (
                  hostName:
                  lib.caisson.nixos.mkConfiguration {
                    configModule = {
                      imports = [ minimalNixosBase ];
                      networking.hostName = hostName;
                    };
                  }
                );
              };
          };
        hive =
          (groupsLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      caisson.children.structural = {
                        first = group lib "first" [
                          "a"
                          "b"
                          "c"
                        ];
                        second = group lib "second" [
                          "d"
                          "e"
                        ];
                      };
                    };
                };
              };
          }).colmenaHive;
        nodeNames = [
          "a"
          "b"
          "c"
          "d"
          "e"
        ];
        groupOf = nodeName: hive.nodes.${nodeName}.config.environment.etc.group-name.text;
        tagged =
          tag: builtins.filter (nodeName: builtins.elem tag hive.deploymentConfig.${nodeName}.tags) nodeNames;
      in
      builtins.attrNames hive.nodes == nodeNames
      &&
        builtins.map groupOf nodeNames == [
          "first"
          "first"
          "first"
          "second"
          "second"
        ]
      &&
        tagged "first" == [
          "a"
          "b"
          "c"
        ]
      &&
        tagged "second" == [
          "d"
          "e"
        ];

    # The upstream-compatible colmena integration takes a hive in the
    # format colmena reads. Each node is a caisson NixOS configuration
    # built as colmena builds it: the `defaults` of the hive and the
    # modules of the node, with `name`, `nodes`, `meta.specialArgs` and
    # `meta.nodeSpecialArgs` as special arguments, running on
    # `meta.nixpkgs`, and `deployment.targetHost` defaulting to the
    # name of the node. A node reads another through `nodes`, and the
    # top configuration publishes the nodes as NixOS configurations.
    colmenaUpstreamHiveEvaluates =
      let
        top = upstreamHiveTop;
        hive = top.colmenaHive;
        etc = node: hive.nodes.${node}.config.environment.etc;
      in
      builtins.attrNames hive.nodes == [
        "alpha"
        "beta"
      ]
      && (etc "alpha").shared.text == "everywhere"
      && (etc "alpha").peer.text == "beta"
      && (etc "beta").only.text == "beta"
      && hive.nodes.alpha.config.deployment.targetHost == "alpha"
      && hive.deploymentConfig.beta.targetHost == "beta"
      && hive.metaConfig.allowApplyAll == false
      && hive.nodes.alpha.pkgs.hello.drvPath == pkgs.hello.drvPath
      && top.nixosConfigurations.beta.config.networking.hostName == "beta";

    # A NixOS host name has no dots, and colmena takes node names with
    # dots. The host name of a node named with dots defaults to the
    # first label of the name, and its domain to the rest.
    # `deployment.targetHost` still defaults to the whole name. A node
    # that sets its host name and domain keeps them, and a node named
    # without dots has the name as its host name and no domain.
    colmenaUpstreamHiveSplitsDottedNodeNames =
      let
        hive =
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.colmena.colmenaHive = lib.caisson.colmena.mkConfiguration {
                  hive = {
                    meta.nixpkgs = pkgs;
                    defaults.imports = [ minimalNixosBase ];
                    "db.example.org" = { };
                    "web.example.org" = {
                      networking.hostName = "www";
                      networking.domain = "example.net";
                    };
                    cache = { };
                  };
                };
              };
          }).colmenaHive;
        networking = node: {
          inherit (hive.nodes.${node}.config.networking) hostName domain;
        };
      in
      networking "db.example.org" == {
        hostName = "db";
        domain = "example.org";
      }
      &&
        networking "web.example.org" == {
          hostName = "www";
          domain = "example.net";
        }
      &&
        networking "cache" == {
          hostName = "cache";
          domain = null;
        }
      && hive.deploymentConfig."db.example.org".targetHost == "db.example.org"
      && builtins.isString hive.toplevel."db.example.org".drvPath;

    # A hive that names no `meta.nixpkgs` hands `colmena eval` the set
    # for the `system` of the colmena configuration, without the
    # evaluating machine. Without a `system` it refuses when the
    # expression reads `pkgs` in this pure evaluation.
    colmenaUpstreamHiveTakesTheSystem =
      let
        hiveWith =
          extra:
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.colmena.colmenaHive = lib.caisson.colmena.mkConfiguration (
                  {
                    hive = {
                      probe = {
                        imports = [ minimalNixosBase ];
                        networking.hostName = "probe";
                      };
                    };
                  }
                  // extra
                );
              };
          }).colmenaHive;
        readProbe = { pkgs, ... }: pkgs.pinnedWorldProbe;
      in
      (hiveWith { system = "x86_64-linux"; }).introspect readProbe == "the set the composition declares"
      && !(builtins.tryEval ((hiveWith { }).introspect readProbe)).success;

    # `nodes` holds every node of the hive, so two nodes read each other
    # through it, as in colmena. The colmena configuration builds it in
    # its full evaluation and hands it to each node as a special
    # argument, so no node gets the full evaluation of the colmena
    # configuration as `crossChildLevel`.
    colmenaUpstreamNodesReadEachOther =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.colmena.colmenaHive = lib.caisson.colmena.mkConfiguration {
                system = "x86_64-linux";
                hive = {
                  defaults =
                    { name, ... }:
                    {
                      imports = [ minimalNixosBase ];
                      networking.hostName = name;
                    };
                  alpha =
                    { nodes, ... }:
                    {
                      environment.etc.peer.text = nodes.beta.config.networking.hostName;
                      environment.etc.peer-names.text = builtins.concatStringsSep "," (builtins.attrNames nodes);
                    };
                  beta =
                    { nodes, ... }:
                    {
                      environment.etc.peer.text = nodes.alpha.config.networking.hostName;
                    };
                };
              };
            };
        };
        etc = node: top.colmenaHive.nodes.${node}.config.environment.etc;
        colmena = top.caisson.manifest.children.colmena.colmenaHive;
        nodeManifests = builtins.attrValues colmena.children.system.x86_64-linux.children.nixos;
      in
      (etc "alpha").peer.text == "beta"
      && (etc "alpha").peer-names.text == "alpha,beta"
      && (etc "beta").peer.text == "alpha"
      && builtins.length nodeManifests == 2
      && builtins.all (
        node: node.crossChildLevel == null && node.crossChildLevelPath == null
      ) nodeManifests;

    # `unsafeCrossChildReferences.nixos = false` turns off a true that
    # it beats. A structural configuration that sets it to false through
    # `caisson.forChildren` beneath a top configuration that sets it to true
    # the same way leaves its NixOS configurations without the full
    # evaluation of the top configuration, and a NixOS configuration outside
    # it keeps that evaluation. A false through
    # `caisson.forDirectChildren` beats a true through
    # `caisson.forNearestChildren`.
    crossChildReferencesFalseTurnsOff =
      let
        nixosConfiguration =
          lib:
          lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = minimalNixosBase;
          };
        topWith =
          module:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                imports = [ (module lib) ];
              };
          };
        nearer = topWith (lib: {
          caisson.forChildren.unsafeCrossChildReferences.nixos = true;
          caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.forChildren.unsafeCrossChildReferences.nixos = false;
                caisson.children.nixos.inside = nixosConfiguration lib;
              };
          };
          caisson.children.nixos.outside = nixosConfiguration lib;
        });
        direct = topWith (lib: {
          caisson.forNearestChildren.unsafeCrossChildReferences.nixos = true;
          caisson.forDirectChildren.unsafeCrossChildReferences.nixos = false;
          caisson.children.nixos.host = nixosConfiguration lib;
        });
        nearerManifest = nearer.caisson.manifest;
        inside =
          nearerManifest.children.structural.group.children.system.x86_64-linux.children.nixos.inside;
        outside = nearerManifest.children.system.x86_64-linux.children.nixos.outside;
        host = direct.caisson.manifest.children.system.x86_64-linux.children.nixos.host;
      in
      inside.crossChildLevel == null
      && inside.crossChildLevelPath == null
      && outside.crossChildLevelPath == [ ]
      && !outside.crossChildLevel.childless
      && host.crossChildLevel == null
      && host.crossChildLevelPath == null;

    # The root composite, declared under the name `nixops4`, fills the
    # `nixops4` of the top configuration, the root NixOps4's command reads. A resource holding a
    # NixOS configuration becomes, through the NixOS adapter, an `exec`
    # resource of NixOps4's `local` provider that copies the toplevel of
    # that configuration and runs its `bin/apply switch` over SSH, to
    # the name of the resource as the host when nothing sets one. The
    # toplevel contains the `bin/apply` the `nixops4-apply` module
    # builds.
    nixops4RootEvaluatesEndToEnd =
      let
        top = nixops4TopWith {
          resources.probe.ssh.hostPublicKey = nixops4HostKey;
        } { probe = minimalNixosBase; };
        export = nixops4Export top.nixops4;
        resource = export.members.probe.resource;
        args = resource.inputs.args;
        evaluated =
          (nixops4RootManifest top).children.caisson-nixops4-resource.probe.value.config.nixos.configuration;
      in
      top.nixops4._type == "nixops4Component"
      && builtins.attrNames export.members == [ "probe" ]
      && resource.type == "exec"
      && resource.inputs.executable == pkgs.lib.getExe pkgs.bash
      && builtins.elemAt args 2 == "root@probe"
      && builtins.elemAt args 3 == "${evaluated.config.system.build.toplevel}"
      && pkgs.lib.hasInfix "$1/bin/apply switch" (builtins.elemAt args 1)
      && pkgs.lib.hasInfix "$out/bin/apply" evaluated.config.system.activatableSystemBuilderCommands
      && pkgs.lib.hasInfix nixops4HostKey (
        builtins.readFile (
          builtins.head (builtins.match ".*UserKnownHostsFile=([^ ]*) .*" (builtins.elemAt args 1))
        )
      );

    # The NixOS adapter deploys the NixOS configuration that belongs to
    # a resource. Here the resource declares a structural group, and the
    # group declares `probe`. `probe` declares the NixOS configuration
    # `image`, which the resource does not deploy. `probe`
    # gets the `nixops4-apply` module through the structural group, and
    # `image` does not.
    nixops4ResourceDeploysTheNixosConfigurationThatBelongsToIt =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-nixops4-composite.nixops4 = nixops4Composite lib (
                { lib, ... }:
                {
                  caisson.children.caisson-nixops4-resource.probe =
                    lib.caisson.caisson-nixops4-resource.mkConfiguration
                      {
                        configModule =
                          { lib, ... }:
                          {
                            ssh.hostPublicKey = nixops4HostKey;
                            caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                              configModule =
                                { lib, ... }:
                                {
                                  caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                                    configModule =
                                      { lib, ... }:
                                      {
                                        imports = [ minimalNixosBase ];
                                        caisson.children.nixos.image = lib.caisson.nixos.mkConfiguration {
                                          configModule = minimalNixosBase;
                                        };
                                      };
                                  };
                                };
                            };
                          };
                      };
                }
              );
            };
        };
        resource = (nixops4Export top.nixops4).members.probe.resource;
        args = resource.inputs.args;
        member = (nixops4RootManifest top).children.caisson-nixops4-resource.probe;
        probe = member.children.structural.group.children.system.x86_64-linux.children.nixos.probe;
        image = probe.children.system.x86_64-linux.children.nixos.image;
        builds = nixos: nixos.value.config.system.activatableSystemBuilderCommands;
      in
      resource.type == "exec"
      && builtins.elemAt args 2 == "root@probe"
      && builtins.elemAt args 3 == "${probe.outputs.toplevel}"
      &&
        member.value.config.nixos.configuration.config.system.build.toplevel.drvPath
        == probe.outputs.toplevel.drvPath
      && pkgs.lib.hasInfix "$out/bin/apply" (builds probe)
      && !(pkgs.lib.hasInfix "$out/bin/apply" (builds image));

    # The component modules of NixOps4 that a composite and a resource
    # evaluate are recorded as modules of the NixOps4 source, keyed
    # `nixops4` with their files in it, as the modules of hjem and
    # nixvim are.
    nixops4ComponentModulesAreModulesOfTheNixops4Source =
      let
        top = nixops4TopWith {
          resources.probe.ssh.hostPublicKey = nixops4HostKey;
        } { probe = minimalNixosBase; };
        root = nixops4RootManifest top;
        member = root.children.caisson-nixops4-resource.probe;
        componentEventsOf =
          manifest:
          builtins.sort builtins.lessThan (
            pkgs.lib.unique (
              builtins.map
                (event: "${toString event.key} ${toString event.origin.project}: ${toString event.origin.file}")
                (
                  builtins.filter (
                    event:
                    event.operation == "declaration"
                    && pkgs.lib.hasInfix "nix/component/" (toString (event.origin.file or ""))
                  ) manifest.history
                )
            )
          );
        expected = [
          "nixops4 nixops4: nix/component/provider-declarations.nix"
          "nixops4 nixops4: nix/component/provider-values.nix"
          "nixops4 nixops4: nix/component/resource.nix"
        ];
      in
      componentEventsOf root == expected && componentEventsOf member == expected;

    # The NixOS adapter takes NixOps4's `local` provider from the
    # NixOps4 source the resource selects with `ecosystemSrc`. Here that
    # source has a `local` provider whose executable is `/marked`.
    nixops4AdapterTakesTheProviderOfTheSelectedSource =
      let
        local = inputs.nixops4.modules.nixops4Provider.local;
        marked = inputs.nixops4 // {
          modules = inputs.nixops4.modules // {
            nixops4Provider = inputs.nixops4.modules.nixops4Provider // {
              local = {
                imports = [ local ];
                executable = pkgs.lib.mkForce "/marked";
              };
            };
          };
        };
        top = nixops4TopWith {
          resources.probe = {
            ssh.hostPublicKey = nixops4HostKey;
          };
        } { probe = minimalNixosBase; };
        markedTop = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-nixops4-composite.nixops4 =
                lib.caisson.caisson-nixops4-composite.mkConfiguration
                  {
                    configModule =
                      { lib, ... }:
                      {
                        caisson.children.caisson-nixops4-resource.probe =
                          lib.caisson.caisson-nixops4-resource.mkConfiguration
                            {
                              ecosystemSrc = _dependencies: marked;
                              configModule =
                                { lib, ... }:
                                {
                                  ssh.hostPublicKey = nixops4HostKey;
                                  caisson.children.nixos.probe = lib.caisson.nixos.mkConfiguration {
                                    configModule = minimalNixosBase;
                                  };
                                };
                            };
                      };
                  };
            };
        };
        executableOf =
          top:
          (nixops4RootManifest top)
          .children.caisson-nixops4-resource.probe.value.config.providers.local.executable;
      in
      executableOf markedTop == "/marked" && executableOf top != "/marked";

    # A composite wires a resource to the outputs of another member
    # through `members`, and NixOps4 evaluates the root again with the
    # outputs it learns. The SSH settings change the command line as
    # they do in nixops4-nixos.
    nixops4ResourceReadsSiblingOutputs =
      let
        top = nixops4TopWith {
          root = nixops4AddressRoot;
          wiring = members: {
            probe = {
              ssh.host = members.address.outputs.stdout;
              ssh.hostPublicKey = nixops4HostKey;
              ssh.user = "deploy";
              ssh.opts = "-p 2222";
              copy.substituteOnDestination = false;
            };
          };
        } { probe = minimalNixosBase; };
        export = nixops4Export top.nixops4;
        args = export.members.probe.resource.inputs.args;
        script = builtins.elemAt args 1;
      in
      builtins.attrNames export.members == [
        "address"
        "probe"
      ]
      && builtins.elemAt args 2 == "deploy@stub"
      && pkgs.lib.hasInfix "sudo $1/bin/apply switch" script
      && pkgs.lib.hasInfix "'-p 2222'" script
      && !(pkgs.lib.hasInfix "--substitute-on-destination" script);

    # The shell that runs the deployment comes from the package set
    # caisson selects for the resource, inherited from the root
    # composite, for the deploying system: here a selection whose
    # `bash` is another shell.
    nixops4DeploysWithTheSelectedPackageSet =
      let
        top = nixops4TopWith {
          resources.probe.ssh.hostPublicKey = nixops4HostKey;
          defaultPkgs = pkgSets: pkgSets.default // { bash = pkgSets.default.dash; };
        } { probe = minimalNixosBase; };
      in
      (nixops4Export top.nixops4).members.probe.resource.inputs.executable == pkgs.lib.getExe pkgs.dash;

    # Composite and resource are two classes: a composite has no `type`
    # and a resource no `members`, and setting either is an error where
    # it is set rather than a member silently dropped.
    nixops4CompositeAndResourceAreTwoClasses =
      let
        evaluates = top: (builtins.tryEval (builtins.deepSeq (nixops4Export top.nixops4) true)).success;
        resourceTop =
          extra:
          nixops4TopWith {
            resources.probe = {
              ssh.hostPublicKey = nixops4HostKey;
            }
            // extra;
          } { probe = minimalNixosBase; };
      in
      evaluates (nixops4TopWith { } { })
      && !(evaluates (nixops4TopWith { root.type = "exec"; } { }))
      && evaluates (resourceTop { })
      && !(evaluates (resourceTop {
        members.extra = { };
      }));

    # The root composite is a deferred configuration declared at the
    # top configuration: the manifest of the top configuration holds its entry, and
    # the configurations nested in the root composite are not evaluated
    # at flake time. Finalized, its manifest names the
    # args it takes: the deploying system and the outputs of its
    # resources, which are not cacheable unless a resource lists them.
    # Each manifest records where its args came from, not their values.
    nixops4RootIsDeferred =
      let
        top = nixops4TopWith {
          resources.probe = {
            ssh.hostPublicKey = nixops4HostKey;
            cacheableOutputs = [ "stdout" ];
          };
        } { probe = minimalNixosBase; };
        entry = nixops4Entry top;
        root = nixops4RootManifest top;
        needed = root.argsNeeded;
      in
      core.isDeferred entry
      && entry.type == "caisson-nixops4-composite"
      && entry.parent.childless
      &&
        nixops4ArgPathsOf needed == [
          [
            "outputValues"
            "probe"
            "stdout"
          ]
          [ "resourceProviderSystem" ]
        ]
      && needed.outputValues.probe.stdout.cacheable
      && needed.resourceProviderSystem.cacheable
      &&
        root.argsSource [
          "outputValues"
          "probe"
          "stdout"
        ] == "the probe"
      &&
        root.children.caisson-nixops4-resource.probe.argsSource [
          "outputValues"
          "stdout"
        ] == "the composite at the root";

    # An output NixOps4 has not passed fails where it is read, with the
    # text `caisson-deferred: needs outputValues.address.stdout`, and
    # the members that do not read it evaluate.
    nixops4MissingOutputFailsWhereRead =
      let
        top = nixops4TopWith {
          root = nixops4AddressRoot;
          wiring = members: {
            probe = {
              ssh.host = members.address.outputs.stdout;
              ssh.hostPublicKey = nixops4HostKey;
            };
          };
        } { probe = minimalNixosBase; };
        export = top.nixops4.rootFunction {
          resourceProviderSystem = "x86_64-linux";
          outputValues.probe.stdout = "stub";
        };
      in
      export.members.address.resource.type == "exec"
      && !(builtins.tryEval (builtins.elemAt export.members.probe.resource.inputs.args 2)).success;

    # A resource whose type depends on the output of another member
    # names its outputs once that output is known. Given the
    # output, it evaluates, with the type the output selects. Without
    # it, the outputs of the other members are still named.
    nixops4TypeDependsOnAnotherOutput =
      let
        top = nixops4TopWith {
          root =
            { lib, members, ... }:
            {
              imports = [ nixops4AddressRoot ];
              caisson.children.caisson-nixops4-resource.dependent =
                lib.caisson.caisson-nixops4-resource.mkConfiguration
                  {
                    configModule =
                      { providers, ... }:
                      let
                        file = members.address.outputs.stdout == "file";
                      in
                      {
                        providers.local = inputs.nixops4.modules.nixops4Provider.local;
                        type = if file then providers.local.file else providers.local.exec;
                        inputs =
                          if file then
                            {
                              name = "/run/probe";
                              contents = "";
                            }
                          else
                            { executable = "/bin/true"; };
                      };
                  };
            };
        } { };
        exportWith =
          stdout:
          top.nixops4.rootFunction {
            resourceProviderSystem = "x86_64-linux";
            outputValues = {
              address = { inherit stdout; };
              dependent = { };
            };
          };
        withoutOutputs = (nixops4Entry top).finalize {
          args.resourceProviderSystem = "x86_64-linux";
          argsSource = _: "the probe";
        };
      in
      (exportWith "file").members.dependent.resource.type == "file"
      && (exportWith "file").members.dependent.resource.outputsSkeleton == { }
      && builtins.attrNames (exportWith "exec").members.dependent.resource.outputsSkeleton == [ "stdout" ]
      && builtins.attrNames withoutOutputs.argsNeeded.outputValues.address == [ "stdout" ]
      && !(builtins.tryEval withoutOutputs.argsNeeded.outputValues.dependent).success;

    # The `members` argument of a native composite holds, for each
    # member, its outputs and its member path, from the args and the
    # names the members are declared under. A member's config is not
    # reachable through it.
    nixops4NativeMembersHoldOutputsAndPaths =
      let
        top = nixops4TopWith {
          root =
            { lib, members, ... }:
            {
              imports = [ nixops4AddressRoot ];
              options.seen = lib.mkOption { type = lib.types.raw; };
              config.seen = members;
            };
        } { };
        seen = (nixops4RootManifest top).value.config.seen;
      in
      builtins.attrNames seen.address == [
        "absoluteMemberPath"
        "outputs"
      ]
      && seen.address.absoluteMemberPath == [ "address" ]
      && seen.address.outputs.stdout == "stub";

    # A root that holds a tracked resource gives a program, built for
    # the system of the tool that asks, that reads the outputs NixOps4
    # recorded. The program finds the state resources from the `state`
    # option of each resource. A root with no tracked resource gives
    # none. The export of a state resource says that it provides state,
    # as NixOps4's resource module writes it from the resource type.
    nixops4RootDiscoversRecordedOutputs =
      let
        stateful = nixops4TopWith {
          root =
            { lib, ... }:
            {
              caisson.children.caisson-nixops4-resource.state =
                lib.caisson.caisson-nixops4-resource.mkConfiguration
                  {
                    configModule =
                      { providers, ... }:
                      {
                        providers.local = inputs.nixops4.modules.nixops4Provider.local;
                        type = providers.local.state_file;
                        inputs.name = "state.json";
                      };
                  };
            };
          resources.probe.ssh.hostPublicKey = nixops4HostKey;
          wiring = members: { probe.state = members.state; };
        } { probe = minimalNixosBase; };
        root = nixops4RootManifest stateful;
        discover = root.discoverArgs { system = "x86_64-linux"; };
      in
      (nixops4RootManifest (nixops4TopWith { } { })).discoverArgs { system = "x86_64-linux"; } == null
      && root.outputs.stateResources == [ [ "state" ] ]
      && (nixops4Export stateful.nixops4).members.probe.resource.state == [ "state" ]
      && (nixops4Export stateful.nixops4).members.state.resource.providesState
      && !(nixops4Export stateful.nixops4).members.probe.resource.providesState
      && discover.name == "caisson-nixops4-discover"
      && discover.system == "x86_64-linux";

    # A deferred configuration of another tool beside a
    # NixOps4 root in one flake has a separate entry, publication,
    # args and discovery program, and each entry finalizes without the
    # other.
    nixops4BesideAnotherDeferredTool =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              imports = [ (lib.caisson.integrations.childrenModuleFor [ "greeter" ]) ];
              caisson.children.greeter.hello = greeterConfiguration lib;
              caisson.children.caisson-nixops4-composite.nixops4 =
                lib.caisson.caisson-nixops4-composite.mkConfiguration
                  { configModule = nixops4AddressRoot; };
            };
        };
        greeter = top.caisson.manifest.children.greeter.hello;
        greeted = greeter.finalize {
          args.who = "caisson";
          argsSource = _: "the probe";
        };
      in
      core.isDeferred greeter
      && greeter.type == "greeter"
      && top.configurations.greeter.hello "world" == "hello world"
      &&
        builtins.attrNames top.configurations == [
          "caisson-nixops4-composite"
          "greeter"
        ]
      && !(top ? greetings)
      &&
        (nixops4Export top.configurations.caisson-nixops4-composite.nixops4).members.address.resource.type
        == "exec"
      &&
        top.caisson.manifest.exportRecord.nixops4.derivedFrom == [
          "configurations"
          "caisson-nixops4-composite"
          "nixops4"
        ]
      && greeted.outputs.greeting == "hello caisson"
      && greeted.argsNeeded.who.cacheable
      && (greeted.discoverArgs { system = "x86_64-linux"; }).name == "greeter-discover"
      && (nixops4RootManifest top).discoverArgs { system = "x86_64-linux"; } == null
      && (nixops4Export top.nixops4).members.address.resource.type == "exec";

    # A provider is evaluated inside the component that declares it.
    # `getProviders` evaluates the root without outputs and builds the
    # providers the root declares, as NixOps4's `getProviders` does.
    nixops4ProvidersBuildWithoutOutputs =
      let
        top = nixops4TopWith {
          root.providers.local = inputs.nixops4.modules.nixops4Provider.local;
        } { };
        built = top.nixops4.getProviders { system = "x86_64-linux"; };
      in
      pkgs.lib.isDerivation built && pkgs.lib.hasPrefix "nixops-root-providers" built.name;

    # The upstream-compatible integration takes root modules as a
    # NixOps4 user writes them, `_class` included, and NixOps4 reads
    # the same export from it: a member that sets `type` is a resource,
    # any other a composite, to any depth. A member reads another
    # member's outputs through `members`.
    nixops4UpstreamRootEvaluates =
      let
        top = nixops4UpstreamTopWith { } [ nixops4UpstreamRoot ];
        export = nixops4Export top.nixops4;
        probe = export.members.probe.resource;
      in
      top.nixops4._type == "nixops4Component"
      &&
        builtins.attrNames export.members == [
          "address"
          "group"
          "probe"
        ]
      && export.members.address.resource.type == "exec"
      && builtins.attrNames export.members.group.members == [ "inner" ]
      && export.members.group.members.inner.resource.inputs.executable == "/bin/false"
      && builtins.elemAt probe.inputs.args 2 == "root@stub";

    # A member that imports nixops4-nixos gets its `nixos.module`
    # evaluated as a caisson NixOS configuration nested in the member, with the
    # `bin/apply` NixOps4 runs, and builds the system `nixosSystem`
    # builds from the same module and the `apply` module nixops4-nixos
    # adds, as nixops4-nixos calls `nixosSystem`, named
    # for the member as caisson names it. The shell comes from the
    # package set caisson selects.
    nixops4UpstreamNixosIsACaissonConfiguration =
      let
        top = nixops4UpstreamTopWith { } [ nixops4UpstreamRoot ];
        probe = (nixops4Export top.nixops4).members.probe.resource;
        member = (nixops4RootManifest top).children.caisson-nixops4-resource.probe;
        nixosManifest = member.children.system.x86_64-linux.children.nixos.probe;
        upstream = inputs.nixpkgs.lib.nixosSystem {
          modules = [
            minimalNixosBase
            inputs.nixops4-nixos.modules.nixos.apply
            {
              nixpkgs.pkgs = pkgs;
              networking.hostName = "probe";
            }
          ];
        };
      in
      nixosManifest.type == "nixos"
      && probe.inputs.executable == pkgs.lib.getExe pkgs.bash
      && builtins.elemAt probe.inputs.args 3 == "${nixosManifest.value.config.system.build.toplevel}"
      && pkgs.lib.hasInfix "$out/bin/apply" nixosManifest.value.config.system.activatableSystemBuilderCommands
      &&
        nixosManifest.value.config.system.build.toplevel.drvPath
        == upstream.config.system.build.toplevel.drvPath;

    # The shell of a nixops4-nixos member comes from the package set
    # caisson selects for the nixops4 configuration, not from the
    # nixpkgs of nixops4-nixos: here a selection whose `bash` is
    # another shell.
    nixops4UpstreamDeploysWithTheSelectedPackageSet =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixops4.nixops4 = lib.caisson.nixops4.mkConfiguration {
                configModule = nixops4UpstreamRoot;
                defaultPkgs = pkgSets: pkgSets.default // { bash = pkgSets.default.dash; };
              };
            };
        };
      in
      (nixops4Export top.nixops4).members.probe.resource.inputs.executable == pkgs.lib.getExe pkgs.dash;

    # Every upstream composite reads the configs of its members through
    # its evaluation result with its children: each member records the
    # composite as the level whose full evaluation it gets.
    nixops4UpstreamMembersReadTheFullComposite =
      let
        root = nixops4RootManifest (nixops4UpstreamTopWith { } [ nixops4UpstreamRoot ]);
        probe = root.children.caisson-nixops4-resource.probe;
      in
      probe.crossChildLevel != null
      && !probe.crossChildLevel.childless
      && probe.crossChildLevel.name == "nixops4";

    # The childless evaluation of an upstream composite holds its members
    # too: it reads them from the full manifest that caisson-core hands
    # the composite's evaluator as `crossChildFull`.
    nixops4UpstreamChildlessCompositeReadsItsMembers =
      let
        root = nixops4RootManifest (nixops4UpstreamTopWith { } [ nixops4UpstreamRoot ]);
        childlessMembers = root.childlessManifest.value.config.members;
      in
      builtins.attrNames childlessMembers == builtins.attrNames root.value.config.members
      && childlessMembers.address.resourceType == root.value.config.members.address.resourceType;

    # A structural configuration nested in a member resource is of a
    # class that no `unsafeCrossChildReferences` names. Its parent and
    # the composite above it hold null as `crossChildLevel`. The
    # childless value of the composite holds the evaluated values of
    # its members as `members`, and the value of a member holds the
    # full manifest of that member as `caisson.manifest`, whose
    # `crossChildLevel` is the full manifest of the composite. So the
    # nested configuration reads that full manifest through the value
    # of the composite.
    nixops4UpstreamMembersValuesCarryTheirCrossChildLevel =
      let
        root = nixops4RootManifest (
          nixops4UpstreamTopWith { } [
            nixops4UpstreamRoot
            (
              { lib, ... }:
              {
                members.address.caisson.children.structural.nested = lib.caisson.structural.mkConfiguration {
                  configModule = _: { };
                };
              }
            )
          ]
        );
        nested = root.children.caisson-nixops4-resource.address.children.structural.nested;
        composite = nested.parent.parent;
        member = composite.value.config.members.address.caisson.manifest;
      in
      nested.parent.crossChildLevel == null
      && composite.childless
      && composite.crossChildLevel == null
      && !member.childless
      && member.crossChildLevel.name == "nixops4"
      && !member.crossChildLevel.childless;

    # Upstream code reads a member through `members` and through
    # `config.members`: its outputs, and the member itself as the
    # resource that holds the state of another, which NixOps4's `state`
    # option accepts by its `absoluteMemberPath`.
    nixops4UpstreamReadsMembersAsUpstreamDoes =
      let
        top = nixops4UpstreamTopWith { } [
          (
            {
              providers,
              members,
              config,
              ...
            }:
            {
              providers.local = inputs.nixops4.modules.nixops4Provider.local;
              members.state = {
                type = providers.local.state_file;
                inputs.name = "state.json";
              };
              members.address = {
                type = providers.local.exec;
                inputs.executable = "/bin/true";
              };
              members.memo = {
                type = providers.local.memo;
                state = members.state;
                inputs.initialize_with = config.members.address.outputs.stdout;
              };
              members.group.members.echo = {
                type = providers.local.exec;
                inputs.executable = "/bin/echo";
                inputs.args = [ members.address.outputs.stdout ];
              };
            }
          )
        ];
        export = nixops4Export top.nixops4;
        root = nixops4RootManifest top;
      in
      export.members.memo.resource.state == [ "state" ]
      && export.members.memo.resource.inputs.initialize_with == "stub"
      && export.members.group.members.echo.resource.inputs.args == [ "stub" ]
      && root.children.caisson-nixops4-resource.memo.value.config.absoluteMemberPath == [ "memo" ]
      && root.outputs.stateResources == [ [ "state" ] ];

    # A member that sets `type` and declares members is refused, where
    # NixOps4 drops the members.
    nixops4UpstreamRefusesAResourceWithMembers =
      let
        evaluates = top: (builtins.tryEval (builtins.deepSeq (nixops4Export top.nixops4) true)).success;
        rootWith =
          extra:
          { providers, ... }:
          {
            providers.local = inputs.nixops4.modules.nixops4Provider.local;
            members.probe = {
              type = providers.local.exec;
              inputs.executable = "/bin/true";
            }
            // extra;
          };
      in
      evaluates (nixops4UpstreamTopWith { } [ (rootWith { }) ])
      && !(evaluates (nixops4UpstreamTopWith { } [ (rootWith { members.extra = { }; }) ]));

    # A nixops4 root takes the tag arguments and the exclusion from the
    # default selection, as a native composite root does: its manifest
    # records the tags and the excluded module, and the selection
    # leaves that module out.
    nixops4RootTakesSelectionAndTags =
      let
        selectionLib = core.mkLib (
          hiveLibArgs
          // {
            modules = lib: {
              nixops4Component.default = lib.caisson.nixops4.mkModule ({ ... }: { });
            };
          }
        );
        top = selectionLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixops4.nixops4 = lib.caisson.nixops4.mkConfiguration {
                configModule = { };
                tags = [ "web" ];
                extraTags = [ "x" ];
                excludedDefaultModuleImports = lib: [ lib.caisson.modules.nixops4Component.default ];
              };
            };
        };
        root = (nixops4Entry top).finalize {
          args = {
            resourceProviderSystem = "x86_64-linux";
            outputValues = { };
          };
          argsSource = _: "the probe";
        };
      in
      root.declaration.tags == [
        "web"
        "x"
      ]
      && map (entry: entry.key) root.moduleImports.excluded == [ "modules.nixops4Component.default" ]
      && !(builtins.elem "modules.nixops4Component.default" root.moduleImports.selected);

    # The allow-list of the nixops4 configuration says which outputs a
    # tool may cache, by member path; every other output is not
    # cacheable.
    nixops4UpstreamCacheableOutputsAreAllowListed =
      let
        top = nixops4UpstreamTopWith {
          cacheableOutputs."group.inner" = [ "stdout" ];
        } [ nixops4UpstreamRoot ];
        needed = (nixops4RootManifest top).argsNeeded;
      in
      needed.outputValues.group.inner.stdout.cacheable && !needed.outputValues.address.stdout.cacheable;

    # Native composites nest to any depth. Each composite finalizes its
    # members with their part of its args: its member path, the
    # `members` argument of each composite, the `argsSource` of each
    # member, the args the root names and the export all follow the
    # nesting. The `members` argument holds, for a composite member, the
    # outputs of its members by name. The root collects the state
    # resources of the composites nested in the root, each once, and only the root gives a
    # discovery program.
    nixops4NestedCompositesFollowTheNesting =
      let
        top = nixops4RootTopWith (
          { lib, members, ... }:
          {
            imports = [ nixops4SeesMembers ];
            caisson.children.caisson-nixops4-resource.state = nixops4StateFile lib;
            caisson.children.caisson-nixops4-resource.m = nixops4Exec lib { state = members.state; };
            caisson.children.caisson-nixops4-composite.a = nixops4Composite lib (
              { lib, members, ... }:
              {
                imports = [ nixops4SeesMembers ];
                caisson.children.caisson-nixops4-resource.s = nixops4StateFile lib;
                caisson.children.caisson-nixops4-resource.w = nixops4Exec lib { state = members.s; };
                caisson.children.caisson-nixops4-resource.w2 = nixops4Exec lib { state = members.s; };
                caisson.children.caisson-nixops4-composite.b = nixops4Composite lib (
                  { lib, ... }:
                  {
                    imports = [ nixops4SeesMembers ];
                    caisson.children.caisson-nixops4-resource.r = nixops4Exec lib {
                      cacheableOutputs = [ "stdout" ];
                    };
                  }
                );
              }
            );
          }
        );
        root = nixops4RootManifest top;
        export = nixops4Export top.nixops4;
        a = root.children.caisson-nixops4-composite.a;
        b = a.children.caisson-nixops4-composite.b;
        r = b.children.caisson-nixops4-resource.r;
        discover = root.discoverArgs { system = "x86_64-linux"; };
      in
      [
        root.outputs.path
        a.outputs.path
        b.outputs.path
        r.value.config.absoluteMemberPath
      ] == [
        [ ]
        [ "a" ]
        [
          "a"
          "b"
        ]
        [
          "a"
          "b"
          "r"
        ]
      ]
      && root.value.config.seen.a.absoluteMemberPath == [ "a" ]
      && root.value.config.seen.a.outputs.b.r.stdout == "stub"
      && root.value.config.seen.a.outputs.w.stdout == "stub"
      && a.value.config.seen.b.outputs.r.stdout == "stub"
      &&
        b.value.config.seen.r == {
          absoluteMemberPath = [
            "a"
            "b"
            "r"
          ];
          outputs.stdout = "stub";
        }
      && a.argsSource [ ] == "the composite at the root"
      && b.argsSource [ ] == "the composite at a"
      && r.argsSource [ ] == "the composite at a.b"
      &&
        nixops4ArgPathsOf root.argsNeeded == [
          [
            "outputValues"
            "a"
            "b"
            "r"
            "stdout"
          ]
          [
            "outputValues"
            "a"
            "w"
            "stdout"
          ]
          [
            "outputValues"
            "a"
            "w2"
            "stdout"
          ]
          [
            "outputValues"
            "m"
            "stdout"
          ]
          [ "resourceProviderSystem" ]
        ]
      && root.argsNeeded.outputValues.a.b.r.stdout.cacheable
      && !root.argsNeeded.outputValues.a.w.stdout.cacheable
      && export.members.a.members.b.members.r.resource.type == "exec"
      &&
        export.members.a.members.w.resource.state == [
          "a"
          "s"
        ]
      &&
        root.outputs.stateResources == [
          [
            "a"
            "s"
          ]
          [ "state" ]
        ]
      && a.discoverArgs { system = "x86_64-linux"; } == null
      && pkgs.lib.hasInfix "states=(a.s state)" discover.text;

    # A NixOS configuration nested in a resource of a nested composite
    # is deployed by that resource, as a NixOS configuration nested in
    # a resource of the root is.
    nixops4NixosConfigurationInsideANestedComposite =
      let
        top = nixops4RootTopWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-composite.site = nixops4Composite lib (
              { lib, ... }:
              {
                caisson.children.caisson-nixops4-resource.web =
                  lib.caisson.caisson-nixops4-resource.mkConfiguration
                    {
                      configModule =
                        { lib, ... }:
                        {
                          ssh.hostPublicKey = nixops4HostKey;
                          caisson.children.nixos.web = lib.caisson.nixos.mkConfiguration {
                            configModule = minimalNixosBase;
                          };
                        };
                    };
              }
            );
          }
        );
        args = (nixops4Export top.nixops4).members.site.members.web.resource.inputs.args;
        web =
          (nixops4RootManifest top)
          .children.caisson-nixops4-composite.site.children.caisson-nixops4-resource.web;
        nixosManifest = web.children.system.x86_64-linux.children.nixos.web;
      in
      web.value.config.absoluteMemberPath == [
        "site"
        "web"
      ]
      && builtins.elemAt args 2 == "root@web"
      && builtins.elemAt args 3 == "${nixosManifest.value.config.system.build.toplevel}";

    # Which members a composite has, and whether each is a composite or
    # a resource, may not depend on its members or on their outputs:
    # the composite that reads them there is refused with an error that
    # names it, in place of an infinite recursion. Reading `members`
    # anywhere else stays allowed. tests/deferred-errors reads the text.
    nixops4MembersDecidedFromOutputsAreRefused =
      let
        argsNeededOf = top: (nixops4RootManifest top).argsNeeded;
        native = nixops4RootTopWith (
          { lib, members, ... }:
          {
            imports = [ nixops4AddressRoot ];
            caisson.children.caisson-nixops4-resource = lib.optionalAttrs (
              members.address.outputs.stdout == "more"
            ) { extra = nixops4Exec lib { }; };
          }
        );
        nested = nixops4RootTopWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-composite.a = nixops4Composite lib (
              { lib, members, ... }:
              {
                caisson.children.caisson-nixops4-resource = lib.optionalAttrs (members ? x) {
                  x = nixops4Exec lib { };
                };
              }
            );
          }
        );
        upstreamNames = nixops4UpstreamTopWith { } [
          (
            { providers, config, ... }:
            {
              providers.local = inputs.nixops4.modules.nixops4Provider.local;
              members = {
                address = {
                  type = providers.local.exec;
                  inputs.executable = "/bin/true";
                };
              }
              // (if config.members.address.outputs.stdout == "more" then { extra = { }; } else { });
            }
          )
        ];
        upstreamKind = nixops4UpstreamTopWith { } [
          (
            { providers, members, ... }:
            {
              providers.local = inputs.nixops4.modules.nixops4Provider.local;
              members.address = {
                type = providers.local.exec;
                inputs.executable = "/bin/true";
              };
              members.dynamic =
                if members.address.outputs.stdout == "resource" then
                  { type = providers.local.exec; }
                else
                  { members.inner.type = providers.local.exec; };
            }
          )
        ];
      in
      nixops4Fails (argsNeededOf native)
      && nixops4Fails (argsNeededOf nested)
      && nixops4Fails (argsNeededOf upstreamNames)
      && nixops4Fails (argsNeededOf upstreamKind)
      && !(nixops4Fails (argsNeededOf (nixops4TopWith { root = nixops4AddressRoot; } { })));

    # A resource whose `outputsSkeleton` reads the outputs of that
    # resource is
    # refused with an error that names it, in place of an infinite
    # recursion. tests/deferred-errors reads the text.
    nixops4OutputsNamedFromOwnOutputsAreRefused =
      let
        top = nixops4RootTopWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-resource.selfish = nixops4Exec lib (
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
        );
      in
      nixops4Fails (nixops4RootManifest top).argsNeeded;

    # A name declared both as a composite and as a resource is refused,
    # since NixOps4 holds one member under a name.
    nixops4OneMemberUnderAName =
      nixops4Fails
        (nixops4RootManifest (
          nixops4RootTopWith (
            { lib, ... }:
            {
              caisson.children.caisson-nixops4-resource.x = nixops4Exec lib { };
              caisson.children.caisson-nixops4-composite.x = nixops4Composite lib { };
            }
          )
        )).argsNeeded;

    # A flake publishes one root as `nixops4`: two roots, declared side
    # by side or in two groups, are refused. The root `deploy` is
    # published as `configurations.caisson-nixops4-composite.deploy`
    # and fills `nixops4`. tests/deferred-errors reads the text.
    nixops4OneRootPerFlake =
      let
        topWith =
          module:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule = module;
          };
        rootIn =
          lib:
          lib.caisson.structural.mkConfiguration {
            configModule.caisson.children.caisson-nixops4-composite.nixops4 =
              nixops4Composite lib nixops4AddressRoot;
          };
      in
      nixops4Fails
        (topWith (
          { lib, ... }:
          {
            caisson.children.caisson-nixops4-composite.nixops4 = nixops4Composite lib nixops4AddressRoot;
            caisson.children.nixops4.nixops4 = lib.caisson.nixops4.mkConfiguration { };
          }
        )).nixops4._type
      &&
        nixops4Fails
          (topWith (
            { lib, ... }:
            {
              caisson.children.structural.one = rootIn lib;
              caisson.children.structural.two = rootIn lib;
            }
          )).nixops4._type
      && (
        let
          top = topWith (
            { lib, ... }:
            {
              caisson.children.caisson-nixops4-composite.deploy = nixops4Composite lib nixops4AddressRoot;
            }
          );
        in
        top.nixops4._type == "nixops4Component"
        && builtins.attrNames top.configurations.caisson-nixops4-composite == [ "deploy" ]
        && top.configurations.caisson-nixops4-composite.deploy._type == "nixops4Component"
      );

    # A root composite nested in a NixOS configuration, which is evaluated
    # per system, is published as `nixops4` when the NixOS configuration
    # is evaluated for a single system. Its entry is in the manifest for
    # that system.
    nixops4RootInsideANixosConfiguration =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.deployer = lib.caisson.nixos.mkConfiguration {
                configModule = {
                  imports = [ minimalNixosBase ];
                  caisson.children.caisson-nixops4-composite.nixops4 = nixops4Composite lib nixops4AddressRoot;
                };
              };
            };
        };
        entry =
          top.caisson.manifest.children.system.x86_64-linux.children.nixos.deployer.children.caisson-nixops4-composite.nixops4;
      in
      core.isDeferred entry
      && entry.parent.type == "nixos"
      && (nixops4Export top.nixops4).members.address.resource.type == "exec";

    # A deferred configuration whose parent does not finalize it stays
    # an entry in the children of that parent, for a tool to finalize:
    # a resource that the top configuration declares, and a composite nested in
    # a resource. Neither has a composite above it, so each is at the
    # root of its member paths, and neither is published.
    nixops4EntriesAParentDoesNotFinalize =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-nixops4-resource.lone = nixops4Exec lib { };
              caisson.children.caisson-nixops4-composite.nixops4 = nixops4Composite lib (
                { lib, ... }:
                {
                  caisson.children.caisson-nixops4-resource.holder = nixops4Exec lib {
                    caisson.children.caisson-nixops4-composite.inner = nixops4Composite lib nixops4AddressRoot;
                  };
                }
              );
            };
        };
        finalizeWith =
          entry: outputValues:
          entry.finalize {
            args = {
              resourceProviderSystem = "x86_64-linux";
              inherit outputValues;
            };
            argsSource = _: "the probe";
          };
        lone = top.caisson.manifest.children.caisson-nixops4-resource.lone;
        inner =
          (nixops4RootManifest top)
          .children.caisson-nixops4-resource.holder.children.caisson-nixops4-composite.inner;
        loneFinalized = finalizeWith lone { stdout = "out"; };
        innerFinalized = finalizeWith inner { address.stdout = "out"; };
      in
      core.isDeferred lone
      && core.isDeferred inner
      && loneFinalized.outputs.path == [ ]
      && loneFinalized.outputs.export.resource.type == "exec"
      && innerFinalized.outputs.path == [ ]
      && innerFinalized.outputs.export.members.address.resource.type == "exec"
      &&
        builtins.attrNames top == [
          "caisson"
          "checks"
          "configurations"
          "evalDataDirs"
          "lib"
          "libOverlays"
          "modules"
          "nixops4"
          "pkgOverlays"
          "sourceDirs"
        ];

    # `getProviders` finalizes the root without outputs, so a provider
    # of the root configured from an output fails, as it does upstream.
    # It builds the providers of the root alone, as upstream collects
    # them, and leaves out the providers of a composite nested in the
    # root.
    nixops4ProvidersOfTheRootAlone =
      let
        providersOf =
          top:
          builtins.fromJSON (
            builtins.elemAt (pkgs.lib.splitString "\n"
              (top.nixops4.getProviders { system = "x86_64-linux"; }).text
            ) 1
          );
        fromOutputs = nixops4RootTopWith (
          { members, ... }:
          {
            imports = [ nixops4AddressRoot ];
            providers.reader = {
              executable = "/bin/reader";
              args = [ members.address.outputs.stdout ];
              resourceTypes = { };
            };
          }
        );
        nested = nixops4RootTopWith (
          { lib, ... }:
          {
            providers.root = {
              executable = "/bin/root";
              resourceTypes = { };
            };
            caisson.children.caisson-nixops4-composite.sub = nixops4Composite lib {
              providers.nested = {
                executable = "/bin/nested";
                resourceTypes = { };
              };
            };
          }
        );
      in
      nixops4Fails (providersOf fromOutputs)
      &&
        providersOf nested == {
          root = {
            executable = "/bin/root";
            args = [ ];
          };
        };

    # Upstream composites nest to any depth, as native ones do: the
    # member paths, the args the root names, the allow-list by member
    # path, and a member reading the output of a member two levels
    # down.
    nixops4UpstreamCompositesFollowTheNesting =
      let
        top = nixops4UpstreamTopWith { cacheableOutputs."g.h.r" = [ "stdout" ]; } [
          (
            { providers, members, ... }:
            {
              providers.local = inputs.nixops4.modules.nixops4Provider.local;
              members.g.members.h.members.r = {
                type = providers.local.exec;
                inputs.executable = "/bin/true";
              };
              members.g.members.reader = {
                type = providers.local.exec;
                inputs.executable = "/bin/echo";
                inputs.args = [ members.g.members.h.members.r.outputs.stdout ];
              };
            }
          )
        ];
        root = nixops4RootManifest top;
        r =
          root.children.caisson-nixops4-composite.g.children.caisson-nixops4-composite.h.children.caisson-nixops4-resource.r;
      in
      nixops4ArgPathsOf root.argsNeeded == [
        [
          "outputValues"
          "g"
          "h"
          "r"
          "stdout"
        ]
        [
          "outputValues"
          "g"
          "reader"
          "stdout"
        ]
        [ "resourceProviderSystem" ]
      ]
      && root.argsNeeded.outputValues.g.h.r.stdout.cacheable
      && !root.argsNeeded.outputValues.g.reader.stdout.cacheable
      &&
        r.value.config.absoluteMemberPath == [
          "g"
          "h"
          "r"
        ]
      && r.crossChildLevel.name == "h"
      && (nixops4Export top.nixops4).members.g.members.reader.resource.inputs.args == [ "stub" ];

    # A node of the upstream-compatible integration builds the same
    # system as colmena builds from the same hive, with what
    # `nixosSystem` adds from the nixpkgs flake, the source of its
    # NixOS module collection. colmena evaluates a node with
    # eval-config, which adds none of it.
    colmenaUpstreamHiveBuildsWhatColmenaBuilds =
      let
        upstream = inputs.colmena.lib.makeHive (
          upstreamHive
          // {
            defaults.imports = [
              upstreamHive.defaults
              nixosSystemFlakeModule
            ];
          }
        );
        hive = upstreamHiveTop.colmenaHive;
      in
      hive.toplevel.alpha.drvPath == upstream.toplevel.alpha.drvPath
      && hive.toplevel.beta.drvPath == upstream.toplevel.beta.drvPath;

    # `colmenaHive` holds a single value: the hive of the one colmena
    # configuration a top configuration publishes, here `other`, which is
    # also `configurations.caisson-colmena.other`. A second colmena
    # configuration is refused there.
    colmenaHiveIsTheOneColmenaConfiguration =
      let
        topWith =
          names:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.caisson-colmena = lib.genAttrs names (
                  _: lib.caisson.caisson-colmena.mkConfiguration { configModule = { }; }
                );
              };
          };
        one = topWith [ "other" ];
      in
      builtins.attrNames one.configurations.caisson-colmena == [ "other" ]
      && one.colmenaHive.nodes == { }
      && one.configurations.caisson-colmena.other.nodes == { }
      && !(builtins.tryEval
        (topWith [
          "one"
          "two"
        ]).colmenaHive
      ).success;

    # A NixOS configuration installed onto a caisson-disko layout gets
    # the file systems, boot settings and swap the layout produces, and
    # nothing of disko: it has no `disko` option and no disko scripts.
    # It builds the system NixOS builds from the NixOS module of disko
    # and the same layout. The NixOS configuration `nas-1` inside the
    # layout `nas-1` is published as `nixosConfigurations.nas-1`, beside
    # `diskoConfigurations.nas-1`.
    caissonDiskoNixosConfigurationsGetTheLayoutsSettings =
      let
        top = layoutTop {
          integration = "caisson-disko";
          layout = luksLvmLayout;
          nixosModule = diskoNixosBase;
        };
        installed = top.nixosConfigurations.nas-1;
        upstream = upstreamDiskoNixosConfiguration luksLvmLayout;
      in
      builtins.attrNames top.nixosConfigurations == [ "nas-1" ]
      && builtins.attrNames top.diskoConfigurations == [ "nas-1" ]
      && !(installed.options ? disko)
      && !(installed.config.system.build ? formatScript)
      && installed.config.fileSystems."/".device == upstream.config.fileSystems."/".device
      && installed.config.system.build.toplevel.drvPath == upstream.config.system.build.toplevel.drvPath;

    # A caisson-disko layout is published in the form disko's command
    # reads. The evaluator of disko, given the published layout, makes
    # the format script it makes from the layout as written, and the
    # `scripts` output of the layout for x86_64-linux, the system the
    # top configuration is evaluated for, is that script too.
    caissonDiskoPublishesWhatDiskosCommandReads =
      let
        top = layoutTop {
          integration = "caisson-disko";
          layout = complexLayout;
        };
        upstream = import inputs.disko { inherit (pkgs) lib; };
        formatOf = layout: (upstream._cliFormat layout pkgs).drvPath;
        outputs = (layoutManifest "caisson-disko" top).outputs;
      in
      formatOf top.diskoConfigurations.nas-1 == formatOf complexLayout
      && builtins.attrNames outputs.scripts == [ "x86_64-linux" ]
      && outputs.scripts.x86_64-linux.format.drvPath == formatOf complexLayout
      && outputs.nixosConfig ? fileSystems
      && builtins.isString outputs.layoutHash;

    # The names of a layout's disks and partitions are kept in
    # `serializableLayout`, whatever they begin with. The options of
    # disko's types whose names begin with `_` are left out.
    diskoLayoutsKeepNamesThatBeginWithAnUnderscore =
      builtins.all
        (
          integration:
          let
            disk =
              (layoutManifest integration (layoutTop {
                inherit integration;
                layout = underscoreLayout;
              })).outputs.serializableLayout.disk;
          in
          builtins.attrNames disk == [ "_data" ]
          && disk._data.type == "disk"
          && builtins.attrNames disk._data.content.partitions == [ "_p" ]
          && disk._data.content.partitions._p.content.type == "filesystem"
          && !(disk._data ? _meta)
        )
        [
          "caisson-disko"
          "disko"
        ];

    # The `layoutHash` of disko's luks-lvm and complex examples are
    # fixed values, so a change to `serializableLayout` that changes
    # the hash of an existing layout fails here. The zpool of the
    # complex example holds the dataset `__root`, which disko's zpool
    # type defines.
    diskoLayoutHashOfAnOrdinaryLayoutIsUnchanged =
      let
        hashOf =
          layout:
          (layoutManifest "caisson-disko" (layoutTop {
            integration = "caisson-disko";
            inherit layout;
          })).outputs.layoutHash;
      in
      hashOf luksLvmLayout == "2181bee1f11bebfdd09034a76954c4dedfeec276ef86fab8eae07e33b3fc3bec"
      && hashOf complexLayout == "42e2017ec544f96f4b25bd0570488dc7c5521f6c9da6a0f4e0afa147ebc967f2";

    # A layout with no NixOS configuration installed onto it is
    # published as a layout and nothing else.
    caissonDiskoLayoutsNeedNoNixosConfiguration =
      let
        top = layoutTop {
          integration = "caisson-disko";
          layout = luksLvmLayout;
        };
      in
      builtins.attrNames top.diskoConfigurations == [ "nas-1" ] && !(top ? nixosConfigurations);

    # A module of the caisson-disko class refuses a layout with an
    # assertion, and then every output of the layout fails.
    caissonDiskoAssertionsRefuseALayout =
      let
        top = layoutTop {
          integration = "caisson-disko";
          layout = {
            imports = [ luksLvmLayout ];
            assertions = [
              {
                assertion = false;
                message = "the probe refuses every layout";
              }
            ];
          };
          nixosModule = diskoNixosBase;
        };
        fails = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
      in
      fails top.diskoConfigurations.nas-1 && fails top.nixosConfigurations.nas-1.config.fileSystems;

    # A disko configuration is a layout with no NixOS configuration, as
    # the standalone form of disko has it. It is published as
    # `diskoConfigurations.nas-1`, with no NixOS configuration beside
    # it, and both
    # the evaluator of disko given the published layout and the
    # `scripts` output of the layout for x86_64-linux make the format
    # script disko makes from the layout as written.
    diskoLayoutsStandAlone =
      let
        top = layoutTop {
          integration = "disko";
          layout = complexLayout;
        };
        upstream = import inputs.disko { inherit (pkgs) lib; };
        formatOf = layout: (upstream._cliFormat layout pkgs).drvPath;
        outputs = (layoutManifest "disko" top).outputs;
      in
      builtins.attrNames top.diskoConfigurations == [ "nas-1" ]
      && !(top ? nixosConfigurations)
      && formatOf top.diskoConfigurations.nas-1 == formatOf complexLayout
      && outputs.scripts.x86_64-linux.format.drvPath == formatOf complexLayout;

    # `checked = null`, the default, builds the scripts that leaving
    # `checked` out builds, for disko and caisson-disko.
    diskoCheckedNullIsDefault =
      let
        formatOf =
          integration: args:
          (layoutManifest integration (layoutTop {
            inherit integration args;
            layout = luksLvmLayout;
          })).outputs.scripts.x86_64-linux.format.drvPath;
        sameFor = integration: formatOf integration { checked = null; } == formatOf integration { };
      in
      sameFor "disko" && sameFor "caisson-disko";

    # disko's NixOS form: a NixOS configuration that selects caisson's
    # `disko` NixOS module and writes its layout as `disko.devices`. It
    # is what disko's tools read, the scripts under `system.build` and
    # `config.disko.devices`, and it is the system NixOS builds from
    # disko's module and the same layout, with the same format script.
    # `disko-install` replaces the disks with `extendModules` and
    # `mkVMOverride`, and the replacement holds.
    diskosNixosFormIsANixosConfiguration =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
                extraModuleImports = lib: [ lib.caisson.modules.nixos."caisson/disko" ];
                configModule = {
                  imports = [
                    luksLvmLayout
                    diskoNixosBase
                  ];
                };
              };
            };
        };
        nas-1 = top.nixosConfigurations.nas-1;
        upstream = upstreamDiskoNixosConfiguration luksLvmLayout;
        installed = nas-1.extendModules {
          modules = [
            (
              { lib, ... }:
              {
                disko.devices.disk.main = lib.mkVMOverride {
                  device = "/dev/vdz";
                  type = "disk";
                };
              }
            )
          ];
        };
      in
      builtins.attrNames top.nixosConfigurations == [ "nas-1" ]
      && !(top ? diskoConfigurations)
      && nas-1.config.disko.devices.disk ? main
      && nas-1.config.system.build.toplevel.drvPath == upstream.config.system.build.toplevel.drvPath
      &&
        nas-1.config.system.build.formatScript.drvPath == upstream.config.system.build.formatScript.drvPath
      && installed.config.disko.devices.disk.main.device == "/dev/vdz";

    # disko's install test extends a NixOS configuration that imports
    # the NixOS module of disko. A NixOS configuration that selects
    # caisson's `disko` NixOS module builds the install test that a
    # NixOS configuration evaluated from disko's module and the same
    # layout builds.
    #
    # disko's image builder, `diskoImages` and `diskoImagesScript`, fails
    # to evaluate at the pinned disko and nixpkgs for a NixOS
    # configuration with no caisson: disko passes `vmTools` a tree of kernel modules as its
    # `kernel`, which `vmTools` refuses. The test covers the install
    # test alone.
    diskosNixosFormBuildsDiskosInstallTest =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
                extraModuleImports = lib: [ lib.caisson.modules.nixos."caisson/disko" ];
                configModule = {
                  imports = [
                    luksLvmLayout
                    diskoNixosBase
                  ];
                };
              };
            };
        };
        build = top.nixosConfigurations.nas-1.config.system.build;
        upstream = (upstreamDiskoNixosConfiguration luksLvmLayout).config.system.build;
      in
      build.installTest.drvPath == upstream.installTest.drvPath;

    # The mount point of a layout is the directory its scripts mount it
    # under, "/mnt" when the layout passes none. A layout of either disko
    # integration that passes `rootMountPoint` has the mount script disko
    # makes from the layout as written for that directory, and records
    # the directory in its outputs.
    diskoLayoutsMountUnderTheirRootMountPoint =
      let
        mountOf =
          rootMountPoint:
          (
            (import inputs.disko {
              inherit (pkgs) lib;
              inherit rootMountPoint;
            })._cliMount
              complexLayout
              pkgs
          ).drvPath;
        outputsOf =
          integration: args:
          (layoutManifest integration (layoutTop {
            inherit integration args;
            layout = complexLayout;
          })).outputs;
        mountsUnder =
          integration:
          let
            moved = outputsOf integration { rootMountPoint = "/target"; };
            unmoved = outputsOf integration { };
          in
          moved.rootMountPoint == "/target"
          && moved.scripts.x86_64-linux.mount.drvPath == mountOf "/target"
          && unmoved.rootMountPoint == "/mnt"
          && unmoved.scripts.x86_64-linux.mount.drvPath == mountOf "/mnt";
      in
      mountOf "/target" != mountOf "/mnt" && mountsUnder "caisson-disko" && mountsUnder "disko";

    # The scripts of a layout of either disko integration are built with
    # the package set the layout's selection picks for the system, as a
    # NixOS configuration declared there picks its set. A layout that
    # selects the set named `default` with `gnugrep` replaced by `hello`
    # runs `hello` in its scripts, and its format script is not the
    # script disko makes with the plain set. A layout that selects
    # nothing runs on the set named `default`.
    diskoScriptsAreBuiltWithTheSelectedSet =
      let
        upstream = import inputs.disko { inherit (pkgs) lib; };
        formatOf = layout: (upstream._cliFormat layout pkgs).drvPath;
        drvPathsOf = builtins.map (package: package.drvPath);
        outputsOf =
          integration: args:
          (layoutManifest integration (layoutTop {
            inherit integration args;
            layout = luksLvmLayout;
          })).outputs;
        selects =
          integration:
          let
            replaced = outputsOf integration {
              defaultPkgs = pkgSets: pkgSets.default // { gnugrep = pkgSets.default.hello; };
            };
            plain = outputsOf integration { };
          in
          builtins.elem pkgs.hello.drvPath (drvPathsOf replaced.packages.x86_64-linux)
          && !(builtins.elem pkgs.hello.drvPath (drvPathsOf plain.packages.x86_64-linux))
          && replaced.scripts.x86_64-linux.format.drvPath != formatOf luksLvmLayout
          && plain.scripts.x86_64-linux.format.drvPath == formatOf luksLvmLayout;
      in
      selects "caisson-disko" && selects "disko";

    # The default check of a layout of either disko integration is
    # `format`, category `build`: the format script of the layout for
    # each system builds. The top configuration gathers it as
    # `checks.x86_64-linux.format`, the name of the check being the
    # only check of that name there, and a layout turns it off with
    # `caisson.checks.format.enable = false`.
    diskoLayoutsCheckTheirFormatScript =
      let
        topOf =
          integration: layout:
          layoutTop {
            inherit integration layout;
          };
        checksOf =
          integration:
          let
            top = topOf integration luksLvmLayout;
            manifest = layoutManifest integration top;
            recorded = manifest.checks.x86_64-linux.format;
            format = manifest.outputs.scripts.x86_64-linux.format;
            quiet = topOf integration {
              imports = [ luksLvmLayout ];
              caisson.checks.format.enable = false;
            };
          in
          recorded.category == "build"
          && recorded.enable
          && top.checks.x86_64-linux.format.drvPath == format.drvPath
          && !(quiet.checks.x86_64-linux ? format);
      in
      checksOf "caisson-disko" && checksOf "disko";

    # A caisson-disko layout can have several NixOS configurations
    # installed onto it, such as a server and its rescue system. Each
    # is published under its attribute name, `nas-1` or `nas-1-rescue`, and each gets
    # the file systems of the layout.
    caissonDiskoLayoutsHoldSeveralNixosConfigurations =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-disko.nas-1 = lib.caisson.caisson-disko.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    imports = [ luksLvmLayout ];
                    caisson.children.nixos = lib.genAttrs [ "nas-1" "nas-1-rescue" ] (
                      _hostName: lib.caisson.nixos.mkConfiguration { configModule = diskoNixosBase; }
                    );
                  };
              };
            };
        };
        upstream = upstreamDiskoNixosConfiguration luksLvmLayout;
        rootOf = evaluated: evaluated.config.fileSystems."/".device;
      in
      builtins.attrNames top.nixosConfigurations == [
        "nas-1"
        "nas-1-rescue"
      ]
      && builtins.attrNames top.diskoConfigurations == [ "nas-1" ]
      && rootOf top.nixosConfigurations.nas-1 == rootOf upstream
      && rootOf top.nixosConfigurations.nas-1-rescue == rootOf upstream
      && top.nixosConfigurations.nas-1-rescue.config.networking.hostName == "nas-1-rescue";

    # A layout nested in a colmena configuration exports the NixOS
    # configuration installed onto it to its parent, so the NixOS configuration
    # `nas-1` is the node
    # `nas-1` of the hive, and the top configuration publishes it as
    # `nixosConfigurations.nas-1` beside `diskoConfigurations.nas-1`.
    diskoLayoutsInsideColmenaAreNodes =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.caisson-disko.nas-1 = lib.caisson.caisson-disko.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ luksLvmLayout ];
                          caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
                            configModule = diskoNixosBase // {
                              networking.hostName = "nas-1";
                            };
                          };
                        };
                    };
                  };
              };
            };
        };
        hive = top.colmenaHive;
      in
      builtins.attrNames hive.nodes == [ "nas-1" ]
      && hive.deploymentConfig.nas-1.targetHost == "nas-1"
      && builtins.attrNames top.nixosConfigurations == [ "nas-1" ]
      && builtins.attrNames top.diskoConfigurations == [ "nas-1" ]
      &&
        hive.toplevel.nas-1.drvPath == top.nixosConfigurations.nas-1.config.system.build.toplevel.drvPath;

    # The nodes of a colmena configuration are the NixOS configurations
    # with no other NixOS configuration between them and the colmena
    # configuration. `nas-1`, inside a structural group and a disk
    # layout, is a node with colmena's deployment options. `plain` is a
    # node declared directly. A NixOS configuration nested in a node
    # belongs to that node: `nas-1` declares `image`, and `plain`
    # declares `guest`. Such a NixOS configuration is not a node of the hive, it has no deployment
    # options, and `image` does not get the file systems of the layout.
    # The top configuration still publishes all four as NixOS configurations.
    nixosConfigurationsInsideANodeAreNotNodes =
      let
        nested =
          lib: hostName:
          lib.caisson.nixos.mkConfiguration {
            configModule = {
              imports = [ minimalNixosBase ];
              networking.hostName = hostName;
            };
          };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.structural.rack = lib.caisson.structural.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule =
                        { lib, ... }:
                        {
                          caisson.children.caisson-disko.nas-1 = lib.caisson.caisson-disko.mkConfiguration {
                            configModule =
                              { lib, ... }:
                              {
                                imports = [ luksLvmLayout ];
                                caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
                                  configModule =
                                    { lib, ... }:
                                    diskoNixosBase
                                    // {
                                      networking.hostName = "nas-1";
                                      caisson.children.nixos.image = nested lib "image";
                                    };
                                };
                              };
                          };
                        };
                    };
                    caisson.children.nixos.plain = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ minimalNixosBase ];
                          networking.hostName = "plain";
                          caisson.children.nixos.guest = nested lib "guest";
                        };
                    };
                  };
              };
            };
        };
        hive = top.colmenaHive;
        published = top.nixosConfigurations;
      in
      builtins.attrNames hive.nodes == [
        "nas-1"
        "plain"
      ]
      &&
        builtins.attrNames published == [
          "guest"
          "image"
          "nas-1"
          "plain"
        ]
      && hive.nodes.nas-1.options ? deployment
      && hive.deploymentConfig.nas-1.targetHost == "nas-1"
      && hive.nodes.plain.options ? deployment
      && !(published.image.options ? deployment)
      && !(published.guest.options ? deployment)
      && published.nas-1.config.fileSystems ? "/boot"
      && !(published.image.config.fileSystems ? "/boot")
      && published.image.config.fileSystems."/".fsType == "tmpfs";

    # What a level gives through `caisson.forNearestChildren` is added
    # to the nearest NixOS configurations nested in that level, also
    # through a structural group and through a disk layout. It is not
    # added to a NixOS configuration nested in one of those nearest
    # NixOS configurations. What the level gives through
    # `caisson.forChildren` is added to the NixOS configurations nested
    # in the level at any depth, since none of them passes
    # `moduleImports`. The default account of a nearest configuration
    # records the addition with the level and the file that gave it and
    # with `nearest = true`, after the additions given through
    # `caisson.forChildren`. The default account of a NixOS configuration
    # nested in a nearest configuration records none.
    forNearestChildrenConnectsOnce =
      let
        marker = name: {
          environment.etc.${name}.text = name;
        };
        # The markers, registered as `nearest` and `every`, since a
        # default holds registry entries alone.
        markersLib = core.mkLib (
          hiveLibArgs
          // {
            modules = lib: {
              nixos = builtins.listToAttrs (
                builtins.map
                  (name: {
                    inherit name;
                    value = lib.caisson-core.mkModule "nixos" ({ ... }: marker name);
                  })
                  [
                    "nearest"
                    "every"
                  ]
              );
            };
          }
        );
        nixosConfiguration =
          lib: hostName: base: inner:
          lib.caisson.nixos.mkConfiguration {
            configModule =
              { lib, ... }:
              {
                imports = [ base ];
                networking.hostName = hostName;
              }
              // (
                if inner == null then
                  { }
                else
                  {
                    caisson.children.nixos.${inner} = nixosConfiguration lib inner minimalNixosBase null;
                  }
              );
          };
        top = markersLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.forNearestChildren.extraDefaultModuleImports.nixos = lib: [
                lib.caisson.modules.nixos.nearest
              ];
              caisson.forChildren.extraDefaultModuleImports.nixos = lib: [ lib.caisson.modules.nixos.every ];
              caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.a = nixosConfiguration lib "a" minimalNixosBase "a-inner";
                  };
              };
              caisson.children.caisson-disko.layout = lib.caisson.caisson-disko.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    imports = [ luksLvmLayout ];
                    caisson.children.nixos.b = nixosConfiguration lib "b" diskoNixosBase "b-inner";
                  };
              };
            };
        };
        published = top.nixosConfigurations;
        has = name: publishedName: published.${publishedName}.config.environment.etc ? ${name};
        names = [
          "a"
          "a-inner"
          "b"
          "b-inner"
        ];
        manifest = top.caisson.manifest;
        b = manifest.children.caisson-disko.layout.children.system.x86_64-linux.children.nixos.b;
        bInner = b.children.system.x86_64-linux.children.nixos.b-inner;
        shapeOf =
          account:
          builtins.map (entry: {
            inherit (entry) level;
            nearest = entry.nearest or false;
          }) account.default;
        topLevel = [ ];
        layoutLevel = [
          {
            type = "caisson-disko";
            name = "layout";
          }
        ];
      in
      builtins.attrNames published == names
      &&
        builtins.map (has "nearest") names == [
          true
          false
          true
          false
        ]
      && builtins.all (has "every") names
      # The default entry of caisson, the addition the top configuration gives through
      # `caisson.forChildren`, the addition the top configuration gives the nearest
      # NixOS configurations, and the layout entry of caisson-disko,
      # which is an addition for the nearest NixOS configurations too.
      &&
        shapeOf b.moduleImports == [
          {
            level = null;
            nearest = false;
          }
          {
            level = topLevel;
            nearest = false;
          }
          {
            level = topLevel;
            nearest = true;
          }
          {
            level = layoutLevel;
            nearest = true;
          }
        ]
      &&
        builtins.elemAt b.moduleImports.default 3 == {
          key = "modules.nixos.caisson/caisson-disko-layout";
          level = layoutLevel;
          file = "modules/caisson-disko/default";
          project = "caisson";
          nearest = true;
        }
      &&
        shapeOf bInner.moduleImports == [
          {
            level = null;
            nearest = false;
          }
          {
            level = topLevel;
            nearest = false;
          }
        ];

    # A default selection holds registry entries alone: an inline module
    # that a parent configuration adds to the default of its nested
    # NixOS configurations, through `caisson.forChildren`,
    # `caisson.forNearestChildren` or `caisson.forDirectChildren`, is
    # refused when such a configuration is evaluated, whether it keeps
    # its default or replaces it with `moduleImports`.
    inlineModulesInADefaultAreRefused =
      let
        topWith =
          container: moduleImports:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.${container}.extraDefaultModuleImports.nixos = _lib: [ { } ];
                caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration (
                  {
                    configModule = minimalNixosBase;
                  }
                  // (if moduleImports == null then { } else { inherit moduleImports; })
                );
              };
          };
        toplevelOf =
          container: moduleImports:
          (topWith container moduleImports).nixosConfigurations.host.config.system.build.toplevel.drvPath;
        refused =
          container: moduleImports: !(builtins.tryEval (toplevelOf container moduleImports)).success;
      in
      refused "forChildren" null
      && refused "forNearestChildren" null
      && refused "forDirectChildren" null
      && refused "forChildren" (lib: [ lib.caisson.modules.nixos."caisson/default" ]);

    # A host that selects caisson's `microvm-host` NixOS module runs
    # the guests of its caisson-microvm configuration, `a`, `b` and
    # `c`, and its microvm configuration `upstream`. Each is a
    # `microvm.vms.<guest>` whose `evaluatedConfig` is caisson's
    # evaluation of the guest, the configuration the top configuration publishes as
    # `nixosConfigurations.<guest>`. Each guest of `pool` gets the
    # `autostart` and `restartIfChanged` of `pool` as
    # `microvm.vms.<guest>.autostart` and
    # `microvm.vms.<guest>.restartIfChanged`.
    caissonMicrovmGuestsRunOnTheirHost =
      let
        top = microvmHostTop;
        vms = top.nixosConfigurations.host.config.microvm.vms;
        native = [
          "a"
          "b"
          "c"
        ];
      in
      builtins.attrNames top.nixosConfigurations == [
        "a"
        "b"
        "c"
        "host"
        "upstream"
      ]
      && builtins.attrNames vms == native ++ [ "upstream" ]
      && builtins.all (
        name:
        vms.${name}.evaluatedConfig.config.system.build.toplevel.drvPath
        == top.nixosConfigurations.${name}.config.system.build.toplevel.drvPath
      ) (native ++ [ "upstream" ])
      && builtins.all (name: vms.${name}.autostart && !vms.${name}.restartIfChanged) native;

    # The `microvm-host` NixOS module imports microvm.nix's host module
    # from the composition's microvm.nix source, and refuses a host with
    # a guest on another source. Here the other source is a copy of
    # microvm.nix, which a caisson-microvm configuration selects with
    # `ecosystemSrc` and a guest of the microvm integration selects with
    # `microvmSrc`. The guests of a refused host evaluate. The module
    # also refuses a host that sets `microvm.vms.<guest>.flake` for a
    # guest nested in it. Each refusal opens with the name of the module.
    microvmHostRefusesAGuestOnAnotherSource =
      let
        copy = builtins.path {
          path = inputs.microvm;
          name = "microvm-copy";
        };
        hostWith =
          {
            pool,
            upstream,
            hostModule ? { },
          }:
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                  extraModuleImports = lib: [ lib.caisson.modules.nixos."caisson/microvm-host" ];
                  configModule =
                    { lib, ... }:
                    {
                      imports = [
                        minimalNixosBase
                        hostModule
                      ];
                      caisson.children.caisson-microvm.pool = lib.caisson.caisson-microvm.mkConfiguration {
                        ecosystemSrc = pool;
                        configModule =
                          { lib, ... }:
                          {
                            caisson.children.nixos.a = lib.caisson.nixos.mkConfiguration {
                              configModule = microvmGuestBase;
                            };
                          };
                      };
                      caisson.children.nixos.upstream = lib.caisson.microvm.mkConfiguration {
                        microvmSrc = upstream;
                        configModule = upstreamMicrovmGuest;
                      };
                    };
                };
              };
          }).nixosConfigurations;
        fromCopy = _dependencies: copy;
        fromPin = dependencies: dependencies.microvm;
        builds =
          configuration: (builtins.tryEval configuration.config.system.build.toplevel.drvPath).success;
        agreeing = hostWith {
          pool = fromPin;
          upstream = fromPin;
        };
        poolOnCopy = hostWith {
          pool = fromCopy;
          upstream = fromPin;
        };
        upstreamOnCopy = hostWith {
          pool = fromPin;
          upstream = fromCopy;
        };
        withFlake = hostWith {
          pool = fromPin;
          upstream = fromPin;
          # A flake that holds the guest's evaluation, so the host
          # evaluates as it does without it.
          hostModule =
            { config, ... }:
            {
              microvm.vms.a.flake = {
                outPath = "/none";
                nixosConfigurations.a = config.microvm.vms.a.evaluatedConfig;
              };
            };
        };
        refused =
          message: configuration:
          builtins.any (
            item:
            !item.assertion
            && pkgs.lib.hasPrefix "caisson's `microvm-host` NixOS module: ${message}" item.message
          ) configuration.config.assertions;
      in
      builds agreeing.host
      && !builds poolOnCopy.host
      && builds poolOnCopy.a
      && !builds upstreamOnCopy.host
      && builds upstreamOnCopy.upstream
      && refused "the guest `a` of this host runs on the microvm.nix source" poolOnCopy.host
      && refused "the guest `upstream` of this host runs on the microvm.nix source" upstreamOnCopy.host
      && refused "the guest `a` of this host is a configuration nested in" withFlake.host;

    # microvm.nix reads the `microvm.*` options of a guest of a
    # caisson-microvm configuration from the evaluation result of the guest,
    # and the guest sets them in its modules. The guest `a` sets
    # its hypervisor, CPUs, memory, vsock CID and shares, and its
    # `evaluatedConfig` on the host has exactly those. The guest `b`
    # sets none of them, and its `evaluatedConfig` has the defaults that
    # microvm.nix declares. The runner microvm.nix builds for `a` runs
    # cloud-hypervisor.
    caissonMicrovmGuestsSetTheMicrovmOptionsThemselves =
      let
        vms = microvmHostTop.nixosConfigurations.host.config.microvm.vms;
        a = vms.a.evaluatedConfig.config.microvm;
        b = vms.b.evaluatedConfig;
        defaultOf = name: b.options.microvm.${name}.default;
      in
      a.hypervisor == "cloud-hypervisor"
      && a.vcpu == 2
      && a.mem == 768
      && a.vsock.cid == 3
      &&
        builtins.map (share: { inherit (share) tag proto; }) a.shares == [
          {
            tag = "ro-store";
            proto = "virtiofs";
          }
        ]
      && a.declaredRunner.name == "microvm-cloud-hypervisor-a"
      && b.config.microvm.hypervisor == defaultOf "hypervisor"
      && b.config.microvm.vcpu == defaultOf "vcpu"
      && b.config.microvm.mem == defaultOf "mem"
      && b.config.microvm.vsock.cid == null
      && b.config.microvm.shares == [ ];

    # A microvm configuration nested in a host is the guest
    # itself: the host's `microvm.vms.upstream` has the evaluation
    # result of the microvm configuration as its `evaluatedConfig`, with
    # the microvm options the module of the guest sets. The NixOS
    # configuration `host` starts it at boot, as microvm.nix does by default, and restarts it when
    # it changes. The microvm configuration is a NixOS configuration,
    # the manifest type `nixos`, declared under
    # `caisson.children.nixos`, and it records microvm.nix's guest
    # module as one declaration of the source `microvm`.
    microvmConfigurationIsTheGuest =
      let
        top = microvmHostTop;
        vm = top.nixosConfigurations.host.config.microvm.vms.upstream;
        evaluated = vm.evaluatedConfig.config;
        manifest =
          top.caisson.manifest.children.system.x86_64-linux.children.nixos.host.children.system.x86_64-linux.children.nixos.upstream;
      in
      evaluated.system.build.toplevel.drvPath
      == top.nixosConfigurations.upstream.config.system.build.toplevel.drvPath
      && evaluated.microvm.hypervisor == "qemu"
      && evaluated.microvm.mem == 640
      && builtins.map (share: share.proto) evaluated.microvm.shares == [ "9p" ]
      && vm.autostart
      && vm.restartIfChanged
      && manifest.type == "nixos"
      && manifest.outputs.runner.drvPath == evaluated.microvm.declaredRunner.drvPath
      &&
        builtins.map (event: event.origin) (
          builtins.filter (event: event.operation == "declaration" && event.key == "microvm") manifest.history
        ) == [
          {
            project = "microvm";
            file = "nixos-modules/microvm";
          }
        ];

    # The host refuses microvm.nix's `config` and `flake` forms for the
    # name of a guest that the host declares: the assertion for `a` fails
    # when the host sets `microvm.vms.a.flake`, and every assertion
    # holds when it does not. The flake given holds the guest under
    # `nixosConfigurations.a`, as microvm.nix's flake form reads it.
    microvmHostRefusesASecondEvaluation =
      let
        host = microvmHostTop.nixosConfigurations.host;
        refused = host.extendModules {
          modules = [
            {
              microvm.vms.a.flake = {
                outPath = "/var/empty";
                nixosConfigurations.a = host.config.microvm.vms.a.evaluatedConfig;
              };
            }
          ];
        };
        failing = configuration: builtins.filter (check: !check.assertion) configuration.config.assertions;
      in
      failing host == [ ]
      &&
        builtins.map (check: pkgs.lib.hasInfix "`microvm.vms.a.flake`" check.message) (failing refused) == [
          true
        ];

    # A guest that passes `moduleImports` replaces the default selection
    # of the nixos class: `c` selects caisson's `microvm-guest` NixOS
    # module and nothing else, and microvm.nix's guest module is
    # imported through that module. `a` takes the default of the class,
    # caisson's `default` NixOS module among it, and last the
    # `microvm-guest` module the caisson-microvm configuration adds for
    # its nearest NixOS configurations.
    microvmGuestSelectsItsModules =
      let
        pool =
          microvmHostTop.caisson.manifest.children.system.x86_64-linux.children.nixos.host.children.caisson-microvm.pool;
        guest = name: pool.children.system.x86_64-linux.children.nixos.${name};
        reset = (guest "c").moduleImports;
        default = (guest "a").moduleImports;
      in
      reset.act == "reset"
      && reset.selected == [ "modules.nixos.caisson/microvm-guest" ]
      && (guest "c").value.options.microvm ? declaredRunner
      && default.act == "default"
      && builtins.elem "modules.nixos.caisson/default" default.selected
      &&
        pkgs.lib.last default.default == {
          key = "modules.nixos.caisson/microvm-guest";
          level = [
            {
              type = "system";
              name = "x86_64-linux";
            }
            {
              type = "nixos";
              name = "host";
            }
            {
              type = "caisson-microvm";
              name = "pool";
            }
          ];
          file = "modules/caisson-microvm/default";
          project = "caisson";
          nearest = true;
        };

    # A guest belongs to the host that declares it. In a colmena
    # configuration, a host on a disk layout is a node, and the guests
    # of that host are not nodes: neither a NixOS configuration of its
    # caisson-microvm configuration nor its microvm configuration has
    # colmena's deployment options or the file systems of the layout.
    # Those are added to the nearest NixOS configurations nested in the
    # colmena configuration and the layout, which here is the host. The
    # host still runs its guests.
    microvmGuestsAreNoNodes =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-colmena.colmenaHive = lib.caisson.caisson-colmena.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.caisson-disko.host = lib.caisson.caisson-disko.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ luksLvmLayout ];
                          caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                            extraModuleImports = lib: [ lib.caisson.modules.nixos."caisson/microvm-host" ];
                            configModule =
                              { lib, ... }:
                              {
                                imports = [ diskoNixosBase ];
                                caisson.children.caisson-microvm.pool = lib.caisson.caisson-microvm.mkConfiguration {
                                  configModule =
                                    { lib, ... }:
                                    {
                                      caisson.children.nixos.native = lib.caisson.nixos.mkConfiguration {
                                        configModule = microvmGuestBase;
                                      };
                                    };
                                };
                                caisson.children.nixos.upstream = lib.caisson.microvm.mkConfiguration {
                                  configModule = upstreamMicrovmGuest;
                                };
                              };
                          };
                        };
                    };
                  };
              };
            };
        };
        published = top.nixosConfigurations;
        guests = [
          "native"
          "upstream"
        ];
      in
      builtins.attrNames top.colmenaHive.nodes == [ "host" ]
      && published.host.options ? deployment
      && published.host.config.fileSystems ? "/boot"
      && builtins.attrNames published.host.config.microvm.vms == guests
      && builtins.all (
        name: !(published.${name}.options ? deployment) && !(published.${name}.config.fileSystems ? "/boot")
      ) guests;

    # The convention for a NixOS configuration nested in a layout: the
    # layout declares it under the name of the layout, read from
    # `lib.caisson-core.evalManifest.name`, and caisson's default NixOS
    # module sets the host name to the name the NixOS configuration is
    # declared under. A NixOS configuration that sets a host name itself
    # keeps it.
    diskoNixosConfigurationsNamedAfterTheirLayout =
      let
        layoutWith =
          nixosModule:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.caisson-disko.nas-1 = lib.caisson.caisson-disko.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ luksLvmLayout ];
                      caisson.children.nixos.${lib.caisson-core.evalManifest.name} = lib.caisson.nixos.mkConfiguration {
                        configModule = nixosModule;
                      };
                    };
                };
              };
          };
        named = layoutWith diskoNixosBase;
        renamed = layoutWith (diskoNixosBase // { networking.hostName = "storage"; });
      in
      builtins.attrNames named.nixosConfigurations == [ "nas-1" ]
      && named.nixosConfigurations.nas-1.config.networking.hostName == "nas-1"
      && renamed.nixosConfigurations.nas-1.config.networking.hostName == "storage";

    # A NixOS configuration declared under a name with dots has the
    # first label of the name as its host name and the rest as its
    # domain, since a NixOS host name has no dots.
    nixosConfigurationsNamedWithDotsSplitTheName =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos."web.example.org" = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixpkgs;
                configModule = minimalNixosBase;
              };
            };
        };
        inherit (top.nixosConfigurations."web.example.org") config;
      in
      config.networking.hostName == "web"
      && config.networking.domain == "example.org"
      && config.networking.fqdn == "web.example.org"
      && builtins.isString config.system.build.toplevel.drvPath;

    # A nix-darwin configuration evaluates for aarch64-darwin whatever the
    # system of the machine that evaluates it, and
    # builds the system nix-darwin's `darwinSystem` builds from the same
    # module and the same package set. It is published as
    # `darwinConfigurations.<name>` with `system` beside `config`, which
    # is what `darwin-rebuild` reads, and it runs on the package set the
    # composition declares. nix-darwin records no nixpkgs revision for a
    # package set it did not build, with caisson as with `darwinSystem`.
    darwinBuildsWhatDarwinSystemBuilds =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        upstream = inputs.nix-darwin.lib.darwinSystem {
          inherit (probe) pkgs;
          modules = [
            { nixpkgs.hostPlatform = probe.system; }
            probe.baseModule
          ];
        };
      in
      builtins.attrNames probe.top.darwinConfigurations == [
        "family"
        "probe"
      ]
      && probe.toplevel.drvPath == upstream.system.drvPath
      && probe.configuration.config.nixpkgs.hostPlatform.system == "aarch64-darwin"
      && probe.configuration.pkgs.hello.drvPath == probe.pkgs.hello.drvPath;

    # A nix-darwin configuration gets what `darwinSystem` adds from a
    # flake only from a source that is a flake. From the nix-darwin and
    # nixpkgs flakes, its version holds the revision of nix-darwin and
    # `nixpkgs.flake.source` is the store path of nixpkgs. From the
    # same trees fetched as npins hands them over, neither is set, and
    # the version suffix and revision are those nix-darwin gives a
    # source with no revision.
    darwinAddsWhatDarwinSystemAddsFromAFlakeAlone =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        fromFlakes = probe.configuration.config;
        treeOf = flake: { inherit (flake) outPath; };
        fromTrees =
          (core.mkLib {
            dependencies = {
              nixpkgs = treeOf inputs.nixpkgs;
              nix-darwin = treeOf inputs.nix-darwin;
            };
            systems = [ probe.system ];
            projects = _dependencies: { caisson = inputs.caisson; };
            defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
            pkgSets = _lib: {
              default =
                { name, parent }:
                {
                  _type = "caisson-manifest";
                  type = "nixpkgs";
                  inherit name parent;
                  children.nixpkgs.${probe.system} = {
                    _type = "caisson-manifest";
                    type = "nixpkgs";
                    name = probe.system;
                    value = darwinPkgs;
                  };
                };
            };
          }).caisson.nix-darwin.mkTopConfiguration
            { configModule = probe.baseModule; };
      in
      fromFlakes.system.darwinRevision == inputs.nix-darwin.rev
      && fromFlakes.system.darwinVersionSuffix == ".${inputs.nix-darwin.shortRev}"
      && fromFlakes.nixpkgs.flake.source == inputs.nixpkgs.outPath
      && fromTrees.config.system.darwinRevision == null
      && fromTrees.config.system.darwinVersionSuffix == ""
      && fromTrees.config.nixpkgs.flake.source == null
      && builtins.isString fromTrees.config.system.build.toplevel.drvPath;

    # A nix-darwin configuration evaluated alone, as a top configuration, and
    # the same nix-darwin configuration nested in a structural
    # configuration build the same system.
    aDarwinConfigurationInsideAParentHasTheSameEvaluationResult =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        probeArgs.configModule = probe.baseModule;
        alone = probe.lib.caisson.nix-darwin.mkTopConfiguration probeArgs;
        insideStructural =
          (probe.lib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nix-darwin.probe = lib.caisson.nix-darwin.mkConfiguration probeArgs;
              };
          }).darwinConfigurations.probe;
      in
      insideStructural.system.drvPath == alone.system.drvPath;

    # The nix-darwin integration defines `nixpkgs.hostPlatform` from the
    # system the evaluation result is for. A module that sets a
    # platform is refused, whether it is the same platform or another,
    # and under `mkForce` too (`nixpkgsOptionsRefusalModule`, whose
    # message the `nixpkgs-options` check reads).
    darwinDefinesThePlatformFromTheSystem =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        platformWith =
          module:
          (probe.lib.caisson.nix-darwin.mkTopConfiguration {
            configModule = {
              imports = [
                probe.baseModule
                module
              ];
            };
          }).config.nixpkgs.hostPlatform.system;
        refused = module: !(builtins.tryEval (platformWith module)).success;
      in
      platformWith { } == probe.system
      && refused { nixpkgs.hostPlatform = probe.system; }
      && refused { nixpkgs.hostPlatform = "x86_64-darwin"; }
      && refused { nixpkgs.hostPlatform = pkgs.lib.mkForce "x86_64-darwin"; };

    # A home-manager configuration and a hjem configuration nested in a
    # nix-darwin configuration take the home directory and the user ID
    # from the account the nix-darwin configuration declares, and the
    # nix-darwin configuration activates each. Its
    # `postActivation` step runs the activation of the home-manager
    # configuration as the user, as home-manager's nix-darwin module
    # does, and it installs hjem's launchd agent in
    # `/Library/LaunchAgents`, which applies a manifest equal to the
    # manifest hjem's nix-darwin module makes from the same user module. The
    # home-manager configuration is published as `probe@family`.
    darwinActivatesItsHomeManagerAndHjemConfigurations =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        config = probe.family.config;
        homeManagerManifest =
          probe.familyManifest.children.system.${probe.system}.children.home-manager.probe;
        hjemManifest = probe.familyManifest.children.system.${probe.system}.children.hjem.probe;
        upstream = inputs.nix-darwin.lib.darwinSystem {
          inherit (probe) pkgs;
          modules = [
            { nixpkgs.hostPlatform = probe.system; }
            inputs.hjem.darwinModules.default
            probe.baseModule
            { hjem.users.probe = probe.hjemUser; }
          ];
        };
        hjemLib = import "${inputs.hjem}/lib.nix" {
          inherit (probe.pkgs) lib;
          inherit (probe) pkgs;
        };
        upstreamManifest = probe.lib.caisson.hjem.manifestOf hjemLib upstream.config.hjem.users.probe;
        postActivation = config.system.activationScripts.postActivation.text;
        hasInfix = probe.pkgs.lib.strings.hasInfix;
      in
      homeManagerManifest.value.config.home.homeDirectory == "/Users/probe"
      && homeManagerManifest.value.config.home.uid == 501
      && hasInfix "-activation-probe" postActivation
      && hasInfix "launchctl asuser" postActivation
      && hjemManifest.value.config.directory == "/Users/probe"
      && builtins.toJSON hjemManifest.outputs.manifest == builtins.toJSON upstreamManifest
      && config.launchd.agents.hjem-activate.serviceConfig.Label == "org.hjem.activate"
      && config.launchd.user.agents == { }
      && hasInfix "gui/\${uid}/org.hjem.activate" postActivation
      && builtins.elem "hello" (
        builtins.map (package: package.pname or "") config.users.users.probe.packages
      )
      && builtins.attrNames probe.top.homeConfigurations == [ "probe@family" ]
      && builtins.attrNames probe.top.hjemConfigurations == [ "probe" ];

    # nix-darwin leaves `users.users.<name>.home` at `null` until the
    # nix-darwin configuration sets it. A nix-darwin configuration whose
    # account for `probe` sets no home directory refuses the
    # home-manager configuration and the hjem configuration of `probe`
    # that it declares, where the same nix-darwin configuration with
    # the home directory set evaluates. A home-manager configuration or
    # a hjem configuration that sets its home directory itself is
    # refused by an assertion of the nix-darwin configuration, which
    # names the configuration and the user. An account without `uid` is
    # accepted, as home-manager's nix-darwin module accepts it, and the
    # `home.uid` of the home-manager configuration stays unset.
    darwinRefusesAccountsWithoutAHomeDirectory =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        hasInfix = probe.pkgs.lib.strings.hasInfix;
        fails = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
        familyWith =
          {
            account,
            homeManagerModule ? probe.homeManagerModule,
            hjemUser ? probe.hjemUser,
          }:
          let
            top = probe.lib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nix-darwin.family = lib.caisson.nix-darwin.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        imports = [ (probe.baseModule // { users.users.probe = account; }) ];
                        caisson.children.home-manager.probe = lib.caisson.home-manager.mkConfiguration {
                          configModule = homeManagerModule;
                        };
                        caisson.children.hjem.probe = lib.caisson.hjem.mkConfiguration {
                          configModule = hjemUser;
                        };
                      };
                  };
                };
            };
            inside =
              top.caisson.manifest.children.system.${probe.system}.children.nix-darwin.family.children.system.${probe.system}.children;
          in
          {
            darwinConfig = top.darwinConfigurations.family.config;
            system = top.darwinConfigurations.family.system;
            homeManagerConfig = inside.home-manager.probe.value.config;
            hjem = inside.hjem.probe.value.config;
            hjemManifest = builtins.toJSON inside.hjem.probe.outputs.manifest;
          };
        refuses =
          message: assertions:
          builtins.any (item: !item.assertion && hasInfix message item.message) assertions;
        complete = familyWith {
          account = {
            home = "/Users/probe";
            uid = 501;
          };
        };
        withoutHomeDirectory = familyWith { account.uid = 501; };
        setByUser = familyWith {
          account.uid = 501;
          homeManagerModule = {
            imports = [ probe.homeManagerModule ];
            home.homeDirectory = "/Users/probe";
          };
          hjemUser = {
            imports = [ probe.hjemUser ];
            directory = "/Users/probe";
          };
        };
        withoutUid = familyWith { account.home = "/Users/probe"; };
      in
      !(fails complete.system.drvPath)
      && !(fails complete.hjemManifest)
      && fails withoutHomeDirectory.system.drvPath
      && fails withoutHomeDirectory.hjemManifest
      && refuses "sets no home directory" setByUser.darwinConfig.assertions
      && refuses "for the user of the hjem configuration `probe`, `probe`" setByUser.darwinConfig.assertions
      && withoutUid.homeManagerConfig.home.homeDirectory == "/Users/probe"
      && withoutUid.homeManagerConfig.home.uid == null
      && withoutUid.hjem.directory == "/Users/probe";

    # A hjem configuration nested in a nix-darwin configuration is for a
    # user the nix-darwin configuration declares an account for. The
    # nix-darwin configuration here declares the account `probe` and
    # holds a hjem configuration for `guest`. The
    # hjem configuration has no home directory, so its manifest fails.
    # A hjem configuration for `guest` that sets its directory itself is
    # refused by an assertion of the nix-darwin configuration that names
    # the hjem configuration and the user, and so is a hjem configuration
    # for `guest` that selects its modules itself and so leaves out the
    # hjem module `darwin-parent`.
    darwinRefusesHjemUsersWithoutAnAccount =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        hasInfix = probe.pkgs.lib.strings.hasInfix;
        fails = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
        guestWith =
          hjemArgs:
          let
            top = probe.lib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              configModule =
                { lib, ... }:
                {
                  caisson.children.nix-darwin.family = lib.caisson.nix-darwin.mkConfiguration {
                    configModule =
                      { lib, ... }:
                      {
                        imports = [ probe.baseModule ];
                        caisson.children.hjem.guest = lib.caisson.hjem.mkConfiguration hjemArgs;
                      };
                  };
                };
            };
          in
          {
            hjem =
              top.caisson.manifest.children.system.${probe.system}.children.nix-darwin.family.children.system.${probe.system}.children.hjem.guest;
            darwinAssertions = top.darwinConfigurations.family.config.assertions;
          };
        refused = builtins.any (
          item:
          !item.assertion
          && hasInfix "no account in `users.users` for the user of the hjem configuration `guest`, `guest`" item.message
          && probe.pkgs.lib.hasPrefix "caisson's `hjem-activation` nix-darwin module: " item.message
        );
        unset = guestWith { configModule = probe.hjemUser; };
        set = guestWith {
          configModule = {
            imports = [ probe.hjemUser ];
            directory = "/Users/guest";
          };
        };
        selected = guestWith {
          moduleImports = _lib: [ ];
          configModule = {
            imports = [ probe.hjemUser ];
            directory = "/Users/guest";
          };
        };
      in
      fails unset.hjem.outputs.manifest
      && refused unset.darwinAssertions
      && refused set.darwinAssertions
      && refused selected.darwinAssertions;

    # Each refusal of the `home-manager-activation` nix-darwin module
    # opens with the name of the module: a home-manager configuration
    # for `bob`, who has no account, one for `carol`, whose account sets
    # no home directory, and two for `probe`. `dave` has no account and
    # a hjem configuration beside his home-manager configuration: the
    # account the hjem-activation module adds for the hjem configuration
    # is not one the nix-darwin configuration declares.
    darwinHomeManagerActivationRefusalsNameTheModule =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        context = "caisson's `home-manager-activation` nix-darwin module: this nix-darwin configuration ";
        assertionsWith = assertionsWithHjem { };
        assertionsWithHjem =
          hjemChildren: children:
          (probe.lib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nix-darwin.family = lib.caisson.nix-darwin.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ probe.baseModule ];
                      users.users.carol = { };
                      caisson.children.home-manager = builtins.mapAttrs (
                        _name: user:
                        lib.caisson.home-manager.mkConfiguration {
                          configModule = {
                            imports = [ probe.homeManagerModule ];
                            home.username = user;
                            home.homeDirectory = "/Users/${user}";
                          };
                        }
                      ) children;
                      caisson.children.hjem = builtins.mapAttrs (
                        _name: user:
                        lib.caisson.hjem.mkConfiguration {
                          configModule = {
                            imports = [ probe.hjemUser ];
                            inherit user;
                            directory = "/Users/${user}";
                          };
                        }
                      ) hjemChildren;
                    };
                };
              };
          }).darwinConfigurations.family.config.assertions;
        refused =
          message: assertions:
          builtins.any (
            item: !item.assertion && probe.pkgs.lib.hasPrefix (context + message) item.message
          ) assertions;
        besideHjem = assertionsWithHjem { dave = "dave"; } { dave = "dave"; };
      in
      refused "has a home-manager configuration whose user has no account in `users.users`."
        (assertionsWith {
          bob = "bob";
        })
      &&
        refused "has a home-manager configuration whose user's account sets no home directory."
          (assertionsWith {
            carol = "carol";
          })
      && refused "has a home-manager configuration whose user has no account in `users.users`." besideHjem
      && !(refused "has a home-manager configuration whose user's account sets no home directory." besideHjem)
      &&
        refused
          "activates more than one home-manager configuration for the same user.\n  probe: a1, a2\nSet a different `home.username` in one of them"
          (assertionsWith {
            a1 = "probe";
            a2 = "probe";
          });

    # A nix-darwin configuration activates the profiles nested in it in
    # its `postActivation` step: an nvf configuration declared in the
    # nix-darwin configuration as root, and an nvf configuration nested
    # in the hjem configuration of `probe` as that user,
    # through `launchctl asuser`. The nix-darwin configuration installs
    # the program with which a shell chooses the
    # profile of the system, and the hjem configuration chooses the
    # profile of its nested nvf configuration for the shells of its user.
    # When the hjem configuration sets `enable` to false, the step runs
    # neither it nor the nvf configuration nested in it.
    darwinActivatesTheProfilesInsideIt =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        hasInfix = probe.pkgs.lib.strings.hasInfix;
        nvfConfiguration =
          lib: module:
          lib.caisson.nvf.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nvf;
            configModule = module;
          };
        top = topWith true;
        disabled = topWith false;
        topWith =
          enable:
          probe.lib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nix-darwin.family = lib.caisson.nix-darwin.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ probe.baseModule ];
                      caisson.children.nvf.editor = nvfConfiguration lib { vim.viAlias = true; };
                      caisson.children.hjem.probe = lib.caisson.hjem.mkConfiguration {
                        configModule =
                          { lib, ... }:
                          {
                            imports = [ probe.hjemUser ];
                            inherit enable;
                            caisson.children.nvf.hjem-editor = nvfConfiguration lib { vim.vimAlias = true; };
                          };
                      };
                    };
                };
              };
          };
        config = top.darwinConfigurations.family.config;
        disabledPostActivation =
          disabled.darwinConfigurations.family.config.system.activationScripts.postActivation.text;
        inside =
          top.caisson.manifest.children.system.${probe.system}.children.nix-darwin.family.children.system.${probe.system}.children;
        ofSystem = inside.nvf.editor.outputs;
        ofHjem = inside.hjem.probe.children.system.${probe.system}.children.nvf.hjem-editor.outputs;
        postActivation = config.system.activationScripts.postActivation.text;
        # The step refers to the activation package: the string context
        # of the script records it.
        runs =
          outputs:
          builtins.elem outputs.activationPackage.drvPath (
            builtins.attrNames (builtins.getContext postActivation)
          );
      in
      runs ofSystem
      && runs ofHjem
      && hasInfix "launchctl asuser" postActivation
      && hasInfix "sudo -u probe --set-home" postActivation
      && !(hasInfix "sudo -u probe --set-home" disabledPostActivation)
      && builtins.elem "/nix/var/nix/profiles/caisson/nvf/editor" config.environment.profiles
      &&
        inside.hjem.probe.value.config.environment.sessionVariables.PATH == [
          "/Users/probe/.local/state/caisson/profiles/nvf/hjem-editor/bin"
          "$PATH"
        ]
      # macOS finds applications without `XDG_DATA_DIRS`.
      && !(inside.hjem.probe.value.config.environment.sessionVariables ? XDG_DATA_DIRS);

    # A hjem configuration that is a top configuration gives what hjem's standalone
    # CLI reads from a file: the version 3 manifest of the user's files,
    # with targets in the user's home directory, and the packages. The
    # manifest of the evaluation result sits under `caisson.manifest`, behind an
    # `outPath`, so the JSON the CLI reads holds a string in its place.
    hjemTopIsWhatHjemsCliReads =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        top = probe.standalone;
        targets = builtins.map (file: file.target) top.manifest.files;
      in
      top.manifest.version == 3
      &&
        builtins.sort builtins.lessThan targets == [
          "/home/probe/.config/probe/greeting"
          "/home/probe/.config/probe/settings"
        ]
      && builtins.all (file: file.type == "symlink") top.manifest.files
      && builtins.map (package: package.pname) top.packages == [ "hello" ]
      && builtins.toJSON top.caisson == builtins.toJSON "caisson manifest: read caisson.manifest"
      && top.caisson.manifest.type == "hjem";

    # A hjem configuration evaluated alone, as a top configuration, and the
    # same hjem configuration nested in a structural configuration
    # build the same manifest file.
    aHjemConfigurationInsideAParentHasTheSameEvaluationResult =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        probeArgs.configModule = {
          imports = [ probe.user ];
          user = "probe";
          directory = "/home/probe";
        };
        alone = (probe.lib.caisson.hjem.mkTopConfiguration probeArgs).caisson.manifest;
        insideStructural =
          (probe.lib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.hjem.probe = lib.caisson.hjem.mkConfiguration probeArgs;
              };
          }).caisson.manifest.children.system.${probe.system}.children.hjem.probe;
      in
      insideStructural.outputs.manifestFile.drvPath == alone.outputs.manifestFile.drvPath;

    # hjem evaluates a user only inside its NixOS and nix-darwin
    # modules, which hand it `osConfig` and `osOptions`. A hjem
    # configuration nested in a NixOS configuration gets `osConfig` and
    # `osOptions`, and a hjem
    # configuration with no system configuration above it, and no name,
    # gets neither, and gets the default `name` of hjem's user module.
    hjemGetsTheSystemConfigurationOnlyInsideOne =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        alone =
          (probe.lib.caisson.hjem.mkTopConfiguration {
            configModule = {
              imports = [ probe.user ];
              user = "probe";
              directory = "/home/probe";
            };
          }).caisson.manifest.value;
        aloneArgs = alone._module.specialArgs;
        insideArgs = probe.inner.value._module.specialArgs;
      in
      !(aloneArgs ? osConfig)
      && !(aloneArgs ? osOptions)
      && !(aloneArgs ? name)
      && alone._module.args.name == "‹username›"
      && insideArgs.osConfig.users.users.probe.home == "/home/probe"
      && insideArgs.osOptions ? users
      && insideArgs.name == "probe";

    # A hjem top configuration is declared under no name, so it gets no
    # default `user`: without one, evaluating `user` fails, and the name of
    # the composition, `composition` here, is not taken for it. A hjem
    # configuration nested under a name gets that name
    # (`hjemGetsTheSystemConfigurationOnlyInsideOne`).
    hjemTopWithoutUserHasNoUser =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        named = core.mkLib (hiveLibArgs // { name = "composition"; });
        top = named.caisson.hjem.mkTopConfiguration {
          configModule = {
            imports = [ probe.user ];
            directory = "/home/probe";
          };
        };
        value = top.caisson.manifest.value;
      in
      value.config.directory == "/home/probe"
      && !(builtins.tryEval value.config.user).success
      && !(value._module.specialArgs ? name);

    # A NixOS configuration refuses a child hjem configuration whose
    # user has no enabled account in its `users.users`, with an
    # assertion that names the hjem configuration and the user: one that
    # takes its default modules, one that sets its directory itself, and
    # one that selects its modules itself and so leaves out the hjem
    # module `nixos-parent`. That assertion is the only one that fails:
    # the NixOS configuration declares no account for the user, so
    # the assertions of NixOS about accounts do not fail.
    nixosRefusesHjemUsersWithoutAnAccount =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        hasInfix = pkgs.lib.strings.hasInfix;
        assertionsWith =
          hjemArgs:
          (probe.lib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.probe-nixos = lib.caisson.nixos.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ probe.baseModule ];
                      caisson.children.hjem.guest = lib.caisson.hjem.mkConfiguration hjemArgs;
                    };
                };
              };
          }).nixosConfigurations.probe-nixos.config.assertions;
        refused =
          assertions:
          let
            failed = builtins.filter (item: !item.assertion) assertions;
          in
          builtins.length failed == 1
          && hasInfix "no enabled account in `users.users` for the user of the hjem configuration `guest`, `guest`" (builtins.head failed)
          .message
          && pkgs.lib.hasPrefix "caisson's `hjem-activation` NixOS module: this NixOS configuration has no enabled account" (builtins.head failed)
          .message;
        withDirectory = {
          imports = [ probe.user ];
          directory = "/home/guest";
        };
      in
      refused (assertionsWith {
        configModule = probe.user;
      })
      && refused (assertionsWith {
        configModule = withDirectory;
      })
      && refused (assertionsWith {
        moduleImports = _lib: [ ];
        configModule = withDirectory;
      });

    # A hjem configuration with no NixOS configuration above it, which
    # declares an nvf configuration, has in its files what activates the
    # profile when `hjem standalone switch` applies them: the systemd
    # user units `caisson-profiles` on Linux, and the launchd agent
    # `org.caisson.profiles` on macOS, which runs at load, watches the
    # manifest of the current generation, and runs the script the files
    # link at `~/.local/state/caisson/activate-profiles`. A hjem
    # configuration nested in a NixOS configuration has neither, since the
    # NixOS configuration activates its profiles.
    hjemStandaloneHasItsProfileActivation =
      let
        linux = import ../hjem-system { inherit inputs pkgs; };
        darwin = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        targetsOf = manifest: builtins.map (file: file.target) manifest.files;
        withEditor =
          { lib, ... }:
          {
            caisson.children.nvf.editor = lib.caisson.nvf.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.nvf;
              configModule.vim.viAlias = true;
            };
          };
        standalone = linux.lib.caisson.hjem.mkTopConfiguration {
          configModule = {
            imports = [
              linux.user
              withEditor
            ];
            user = "probe";
            directory = "/home/probe";
          };
        };
        inside =
          (linux.lib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.probe-nixos = lib.caisson.nixos.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ linux.baseModule ];
                      caisson.children.hjem.probe = lib.caisson.hjem.mkConfiguration {
                        configModule = {
                          imports = [
                            linux.user
                            withEditor
                          ];
                        };
                      };
                    };
                };
              };
          })
          .caisson.manifest.children.system.${linux.system}.children.nixos.probe-nixos.children.system.${linux.system}.children.hjem.probe;
        units = "/home/probe/.config/systemd/user";
        unitTargets = [
          "${units}/caisson-profiles.service"
          "${units}/default.target.wants/caisson-profiles.service"
          "${units}/caisson-profiles.path"
          "${units}/paths.target.wants/caisson-profiles.path"
        ];
        script = "/home/probe/.local/state/caisson/activate-profiles";
        agentTarget = "/Users/runner/Library/LaunchAgents/org.caisson.profiles.plist";
        hasInfix = linux.pkgs.lib.strings.hasInfix;
        # The text of the agent, as the derivation that writes it holds
        # it, so that the agent need not be built to be read.
        agentText =
          darwin.standaloneHjem.value.config.files."Library/LaunchAgents/org.caisson.profiles.plist".source.text;
        # The source of each file of a manifest, by target.
        sourcesOf =
          manifest:
          builtins.listToAttrs (
            builtins.map (file: {
              name = file.target;
              value = file.source;
            }) manifest.files
          );
        v1 = sourcesOf (darwin.standaloneHjemOf "v1").outputs.manifest;
        v2 = sourcesOf (darwin.standaloneHjemOf "v2").outputs.manifest;
        runnerScript = "/Users/runner/.local/state/caisson/activate-profiles";
      in
      builtins.all (target: builtins.elem target (targetsOf standalone.manifest)) (
        unitTargets ++ [ script ]
      )
      && !(builtins.any (target: builtins.elem target (targetsOf inside.outputs.manifest)) (
        unitTargets ++ [ script ]
      ))
      && !(builtins.elem agentTarget (targetsOf standalone.manifest))
      && builtins.elem agentTarget (targetsOf darwin.standaloneHjem.outputs.manifest)
      && hasInfix "/Users/runner/.local/state/hjem/standalone/current/manifest.json" agentText
      && hasInfix "<key>RunAtLoad</key>" agentText
      && hasInfix "<string>${runnerScript}</string>" agentText
      # systemd and launchd keep what they loaded until they load it
      # again, which a switch does not make them do. So the agent is the
      # same file in each version, and only the link to the script of
      # the version differs.
      && v1.${agentTarget} == v2.${agentTarget}
      && v1.${runnerScript} != v2.${runnerScript};

    # A hjem configuration nested in a NixOS configuration takes the home
    # directory of the account the NixOS configuration declares, and its
    # manifest is the manifest the NixOS module of hjem makes from the
    # same user module, the systemd user unit of the user included. The
    # NixOS configuration activates it with the template units hjem's NixOS module writes, which read
    # the manifest file from the directory of this generation, installs
    # the user's packages, and the top configuration publishes it as
    # `hjemConfigurations.probe`.
    hjemInsideNixosIsActivated =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        inner = probe.inner;
        evaluated = probe.top.nixosConfigurations.probe-nixos;
        services = evaluated.config.systemd.services;
        upstream = import "${inputs.nixpkgs}/nixos/lib/eval-config.nix" {
          inherit (probe) system;
          modules = [
            inputs.hjem.nixosModules.default
            probe.baseModule
            { hjem.users.probe = probe.unitUser; }
          ];
        };
        hjemLib = import "${inputs.hjem}/lib.nix" {
          inherit (probe.pkgs) lib;
          inherit (probe) pkgs;
        };
        upstreamManifest = probe.lib.caisson.hjem.manifestOf hjemLib upstream.config.hjem.users.probe;
        targets = builtins.map (file: file.target) inner.outputs.manifest.files;
        target = evaluated.config.systemd.targets.hjem;
      in
      inner.value.config.directory == "/home/probe"
      && builtins.toJSON inner.outputs.manifest == builtins.toJSON upstreamManifest
      && builtins.elem "/home/probe/.config/systemd/user/probe.service" targets
      && builtins.all (name: services ? ${name}) [
        "hjem-prepare"
        "hjem-activate@"
        "hjem-reload@"
        "hjem-update-state@"
        "hjem-cleanup"
      ]
      && builtins.elem "hjem-activate@probe.service" target.requires
      && probe.pkgs.lib.strings.hasInfix "hjem-activate-step" services."hjem-activate@".script
      && builtins.elem "hello" (
        builtins.map (package: package.pname or "") evaluated.config.users.users.probe.packages
      )
      && builtins.attrNames probe.top.hjemConfigurations == [ "probe" ];

    # A NixOS configuration nested in a caisson-facter configuration that
    # names the report of nixpkgs' facter test gets from nixpkgs'
    # `hardware.facter` module what a NixOS configuration that sets
    # `hardware.facter.reportPath` itself gets: the same report and
    # the same kernel modules for the initrd. The caisson-facter
    # configuration refuses a report of a version it does not know, and
    # a hardware an assertion refuses.
    facterHandsTheReportToNixpkgs =
      let
        reportPath = "${inputs.nixpkgs}/nixos/tests/facter/facter.json";
        upstream = import "${inputs.nixpkgs}/nixos/lib/eval-config.nix" {
          system = "x86_64-linux";
          modules = [
            facterNixosModule
            { hardware.facter.reportPath = reportPath; }
          ];
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-facter.native = lib.caisson.caisson-facter.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    facter.reportPath = reportPath;
                    caisson.children.nixos.native = lib.caisson.nixos.mkConfiguration {
                      configModule = facterNixosModule;
                    };
                  };
              };
            };
        };
        native = top.nixosConfigurations.native.config;
        kernelModules = config: builtins.sort builtins.lessThan config.boot.initrd.availableKernelModules;
        throws = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
      in
      builtins.toJSON native.hardware.facter.report
      == builtins.toJSON upstream.config.hardware.facter.report
      && kernelModules upstream.config != [ ]
      && kernelModules native == kernelModules upstream.config
      && (facterHardwareOf { facter.reportPath = reportPath; }).report.version == 1
      && throws (facterHardwareOf { facter.report.version = 99; }).report
      &&
        throws
          (facterHardwareOf {
            facter.reportPath = reportPath;
            assertions = [
              {
                assertion = false;
                message = "refused";
              }
            ];
          }).hash;

    # Each value in the file `facter.reportPath` names is a default of
    # `facter.report` at its attribute path. A module that defines one
    # value of the report replaces that value, or adds it, and the other
    # values of the file stay. A definition of a list replaces the list
    # whole.
    facterReportValuesAreDefaults =
      let
        reportPath = "${inputs.nixpkgs}/nixos/tests/facter/facter.json";
        file = builtins.fromJSON (builtins.readFile reportPath);
        corrected =
          (facterHardwareOf {
            facter.reportPath = reportPath;
            facter.report.virtualisation = "none";
            facter.report.uefi.supported = true;
            facter.report.hardware.monitor = [ ];
          }).report;
      in
      file.virtualisation == "kvm"
      && builtins.length file.hardware.monitor == 1
      && corrected.virtualisation == "none"
      && corrected.uefi.supported
      && corrected.hardware.monitor == [ ]
      && corrected.hardware.cpu == file.hardware.cpu
      && corrected.hardware.graphics_card == file.hardware.graphics_card
      && corrected.smbios == file.smbios
      && corrected.version == file.version
      && corrected.system == file.system;

    # A NixOS configuration nested in a caisson-facter configuration gets
    # the report the caisson-facter configuration results in, the
    # values its modules define over the file included, and nixpkgs'
    # `hardware.facter` module computes its `detected` options from
    # that report. A module of the NixOS configuration that defines one
    # value of `hardware.facter.report` replaces that value and keeps
    # the others.
    facterNixosChildReadsTheCorrectedReport =
      let
        reportPath = "${inputs.nixpkgs}/nixos/tests/facter/facter.json";
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-facter.hardware = lib.caisson.caisson-facter.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    facter.reportPath = reportPath;
                    facter.report.virtualisation = "none";
                    facter.report.uefi.supported = true;
                    caisson.children.nixos.plain = lib.caisson.nixos.mkConfiguration {
                      configModule = facterNixosModule;
                    };
                    caisson.children.nixos.corrected = lib.caisson.nixos.mkConfiguration {
                      configModule = facterNixosModule // {
                        hardware.facter.report.virtualisation = "kvm";
                      };
                    };
                  };
              };
            };
        };
        plain = top.nixosConfigurations.plain.config.hardware.facter;
        corrected = top.nixosConfigurations.corrected.config.hardware.facter;
      in
      plain.report.virtualisation == "none"
      && plain.detected.virtualisation.none.enable
      && !plain.detected.virtualisation.qemu.enable
      && plain.detected.uefi.supported
      && plain.detected.graphics.enable
      && corrected.report.virtualisation == "kvm"
      && corrected.detected.virtualisation.qemu.enable
      && !corrected.detected.virtualisation.none.enable
      && corrected.detected.uefi.supported
      && corrected.report.hardware.cpu == plain.report.hardware.cpu;

    # A disk layout inside a caisson-facter configuration gets the
    # report the caisson-facter configuration results in as its
    # `facter.report`, and a module of the layout can read it. A module
    # of the layout that defines one value of the report replaces that
    # value and keeps the others.
    facterDiskoChildReadsTheReport =
      let
        reportPath = "${inputs.nixpkgs}/nixos/tests/facter/facter.json";
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-facter.hardware = lib.caisson.caisson-facter.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    facter.reportPath = reportPath;
                    facter.report.uefi.supported = true;
                    caisson.children.caisson-disko.plain = lib.caisson.caisson-disko.mkConfiguration {
                      configModule = { };
                    };
                    caisson.children.caisson-disko.corrected = lib.caisson.caisson-disko.mkConfiguration {
                      configModule = {
                        facter.report.uefi.supported = false;
                      };
                    };
                  };
              };
            };
        };
        layouts = top.caisson.manifest.children.caisson-facter.hardware.children.caisson-disko;
        plain = layouts.plain.value.config.facter.report;
        corrected = layouts.corrected.value.config.facter.report;
      in
      plain.uefi.supported
      && plain.virtualisation == "kvm"
      && plain.version == 1
      && !corrected.uefi.supported
      && corrected.hardware == plain.hardware;

    # A disk layout nested in a NixOS configuration that runs on the
    # hardware of a caisson-facter configuration describes another
    # disk, such as the disk of an image, and does not get the report:
    # the layout `img` of the NixOS configuration `host` has no
    # `facter.report` option. The layout `disk`, nested in the
    # caisson-facter configuration with no NixOS configuration between
    # them, keeps the report.
    facterDiskoLayoutInANixosConfigurationGetsNoReport =
      let
        reportPath = "${inputs.nixpkgs}/nixos/tests/facter/facter.json";
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.caisson-facter.hardware = lib.caisson.caisson-facter.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    facter.reportPath = reportPath;
                    caisson.children.caisson-disko.disk = lib.caisson.caisson-disko.mkConfiguration {
                      configModule = { };
                    };
                    caisson.children.nixos.host = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ facterNixosModule ];
                          caisson.children.caisson-disko.img = lib.caisson.caisson-disko.mkConfiguration {
                            configModule = { };
                          };
                        };
                    };
                  };
              };
            };
        };
        exported = top.caisson.manifest.value.config.caisson.exports.configurations;
        layout =
          name:
          (builtins.head (builtins.filter (entry: entry.manifest.name == name) exported)).manifest.value;
      in
      !((layout "img").options ? facter) && (layout "disk").config.facter.report.version == 1;

    # The treefmt-nix configuration `formatter`, the one that
    # `caisson.exported.treefmt-nix` exports, is published as
    # `formatter.<system>`, and its wrapper is the
    # derivation the `mkWrapper` of treefmt-nix builds from the same
    # module on the same package set. Its outputs include the
    # configuration file and the check over a source tree. A top
    # configuration that knows its root has the check `treefmt`, of the category
    # `format`: the check over the root of the configuration that
    # `formatter` takes, whatever its name. It gathers that check into
    # `checks.<system>.treefmt` and records it. A top configuration that
    # exports no treefmt-nix configuration has no such check, and one
    # that exports two has a check `treefmt` that fails as `formatter`
    # refuses them. A treefmt-nix configuration has no default check,
    # so it declares the check `evaluation`.
    treefmtIsTheFormatterTreefmtNixBuilds =
      let
        module = {
          projectRootFile = "flake.nix";
          programs.nixfmt.enable = true;
        };
        declares =
          { lib, ... }:
          {
            caisson.children.treefmt-nix.formatter = lib.caisson.treefmt-nix.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.treefmt-nix;
              configModule = module;
            };
            caisson.children.treefmt-nix.docs = lib.caisson.treefmt-nix.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.treefmt-nix;
              configModule = {
                projectRootFile = "book.toml";
                programs.nixfmt.enable = true;
              };
            };
          };
        exportsFormatter = {
          caisson.exported.treefmt-nix = configurations: { inherit (configurations) formatter; };
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule = {
            imports = [
              declares
              exportsFormatter
            ];
          };
        };
        # Both configurations exported: `formatter.<system>` holds one
        # configuration, so it refuses them.
        both = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule = declares;
        };
        root = {
          outPath = ./.;
        };
        rootedLib = core.mkLib (
          declaresPkgs
          // {
            dependencies = { inherit (inputs) nixpkgs treefmt-nix; };
            inherit root;
            projects = _dependencies: { caisson = inputs.caisson; };
            defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
          }
        );
        # A top configuration that knows its root and exports what `exported`
        # selects of its treefmt-nix configurations.
        rootedWith =
          exported:
          rootedLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule = {
              imports = [ declares ];
              caisson.exported.treefmt-nix = exported;
            };
          };
        rooted = rootedWith (configurations: {
          inherit (configurations) formatter;
        });
        rootedDocs = rootedWith (configurations: {
          inherit (configurations) docs;
        });
        rootedNone = rootedWith (_: { });
        rootedBoth = rootedWith (configurations: configurations);
        children = top.caisson.manifest.children.system.x86_64-linux.children.treefmt-nix;
        evaluation = children.formatter;
        rootedChildren = rooted.caisson.manifest.children.system.x86_64-linux.children.treefmt-nix;
        rootedEvaluation = rootedChildren.formatter;
        upstream = inputs.treefmt-nix.lib.mkWrapper pkgs module;
      in
      builtins.attrNames top.formatter == [ "x86_64-linux" ]
      && top.formatter.x86_64-linux.drvPath == upstream.drvPath
      && builtins.attrNames top.configurations.treefmt-nix == [ "formatter" ]
      &&
        builtins.attrNames both.configurations.treefmt-nix == [
          "docs"
          "formatter"
        ]
      && !(builtins.tryEval both.formatter.x86_64-linux).success
      && evaluation.outputs.programs ? nixfmt
      && builtins.isString evaluation.outputs.configFile.drvPath
      && builtins.isString (evaluation.outputs.check ./.).drvPath
      # The top configuration that has a root checks it with the exported
      # configuration, beside the check `registries` that every top
      # configuration carries, and the check record lists the check with its
      # category. Each treefmt-nix configuration declares the check
      # `evaluation`.
      &&
        builtins.mapAttrs (_: builtins.attrNames) top.checks == {
          x86_64-linux = [
            "docs/evaluation"
            "formatter/evaluation"
            "registries"
          ];
        }
      && builtins.attrNames rooted.checks == [ "x86_64-linux" ]
      &&
        builtins.attrNames rooted.checks.x86_64-linux == [
          "docs/evaluation"
          "formatter/evaluation"
          "registries"
          "treefmt"
        ]
      && rooted.checks.x86_64-linux.treefmt.drvPath == (rootedEvaluation.outputs.check root).drvPath
      && rooted.caisson.manifest.checkRecord.x86_64-linux.treefmt.category == "format"
      &&
        builtins.head (
          builtins.map (position: position.file) rooted.caisson.manifest.checkRecord.x86_64-linux.treefmt.code
        ) == "lib-overlays/treefmt-nix/default.nix"
      && rooted.formatter.x86_64-linux.drvPath == upstream.drvPath
      # The configuration `docs`, exported alone, is the one the check
      # `treefmt` runs.
      &&
        rootedDocs.checks.x86_64-linux.treefmt.drvPath == (rootedChildren.docs.outputs.check root).drvPath
      # With no treefmt-nix configuration exported there is no check
      # `treefmt`.
      && !(rootedNone.checks.x86_64-linux ? treefmt)
      # With two exported, the check `treefmt` is listed and fails as
      # `formatter` does.
      && rootedBoth.checks.x86_64-linux ? treefmt
      && !(builtins.tryEval rootedBoth.checks.x86_64-linux.treefmt.drvPath).success
      # The configuration `docs` is evaluated.
      && builtins.isString children.docs.outputs.wrapper.drvPath
      # Each configuration records the treefmt-nix it selects.
      &&
        evaluation.ecosystems.treefmt-nix == {
          from = "ecosystemSrc";
          source = "treefmt-nix";
        };

    # An nvf configuration is published as `configurations.nvf.<name>`,
    # and under no other output, since nvf defines no flake output. Its
    # Neovim is the Neovim the `neovimConfiguration` of nvf builds from
    # the same module on the same package set. An nvf configuration
    # nested in a NixOS configuration or a home-manager configuration is
    # published with the others.
    nvfIsTheNeovimNvfBuilds =
      let
        module = {
          vim.viAlias = true;
          vim.lineNumberMode = "number";
        };
        nvfConfiguration =
          lib:
          lib.caisson.nvf.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nvf;
            configModule = module;
          };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nvf.editor = nvfConfiguration lib;
              caisson.children.nixos.workstation = lib.caisson.nixos.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    boot.loader.grub.enable = false;
                    fileSystems."/" = {
                      device = "none";
                      fsType = "tmpfs";
                    };
                    system.stateVersion = "25.05";
                    caisson.children.nvf.system-editor = nvfConfiguration lib;
                  };
              };
              caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.home-manager;
                configModule =
                  { lib, ... }:
                  {
                    home.homeDirectory = "/home/alice";
                    home.stateVersion = "25.05";
                    caisson.children.nvf.home-editor = nvfConfiguration lib;
                  };
              };
            };
        };
        upstream =
          (inputs.nvf.lib.neovimConfiguration {
            inherit pkgs;
            modules = [ module ];
          }).neovim;
        nixosConfig = top.nixosConfigurations.workstation.config;
        homeManagerConfig = top.homeConfigurations.alice.config;
        unit = nixosConfig.systemd.services.caisson-profile-nvf-system-editor;
        topProfile = top.caisson.manifest.children.system.x86_64-linux.children.nvf.editor.outputs.profile;
        published = top.configurations.nvf.editor;
      in
      # The configuration is published in the shape `neovimConfiguration`
      # returns.
      published.neovim.drvPath == upstream.drvPath
      && published.config.vim.viAlias
      && published.options ? vim
      &&
        builtins.attrNames top.configurations.nvf == [
          "editor"
          "home-editor"
          "system-editor"
        ]
      && !(top ? nvfConfigurations)
      # The NixOS configuration activates the profile of the system as root, at boot
      # and at a switch, and puts its `bin` directory on the `PATH` of every shell.
      && unit.wantedBy == [ "multi-user.target" ]
      && !(unit.serviceConfig ? User)
      && builtins.elem "/nix/var/nix/profiles/caisson/nvf/system-editor" nixosConfig.environment.profiles
      # Its `share` directory is in the `XDG_DATA_DIRS` that PAM gives
      # every login.
      &&
        pkgs.lib.hasInfix "/nix/var/nix/profiles/caisson/nvf/system-editor/share"
          nixosConfig.environment.etc."pam/environment".text
      # The home-manager configuration activates its profile, after its
      # files are linked, and puts its `bin` directory on the `PATH` of its shells.
      && pkgs.lib.hasInfix "/activate" homeManagerConfig.home.activation.caissonProfiles.data
      &&
        homeManagerConfig.home.sessionPath == [
          "$HOME/.local/state/caisson/profiles/nvf/home-editor/bin"
        ]
      # Its `share/fonts` directory is a fontconfig directory of the user.
      &&
        pkgs.lib.hasInfix "<dir>~/.local/state/caisson/profiles/nvf/home-editor/share/fonts</dir>"
          homeManagerConfig.xdg.configFile."fontconfig/conf.d/60-caisson-profiles.conf".text
      # Its `share` directory goes in front of `XDG_DATA_DIRS`, for its
      # shells and for the user's systemd.
      &&
        homeManagerConfig.home.sessionVariables.XDG_DATA_DIRS
        == "$HOME/.local/state/caisson/profiles/nvf/home-editor/share\${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
      &&
        homeManagerConfig.systemd.user.sessionVariables.XDG_DATA_DIRS
        == "$HOME/.local/state/caisson/profiles/nvf/home-editor/share\${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
      # The profile of `editor`, declared in the top configuration, is a profile of
      # the user, and it points at the Neovim nvf builds.
      && topProfile.scope == "user"
      && topProfile.path == "$HOME/.local/state/caisson/profiles/nvf/editor"
      && topProfile.package.drvPath == upstream.drvPath
      # The configuration records the nvf it selects.
      &&
        top.caisson.manifest.children.system.x86_64-linux.children.nvf.editor.ecosystems.nvf == {
          from = "ecosystemSrc";
          source = "nvf";
        };

    # A nixvim configuration is published as
    # `nixvimConfigurations.<system>.<name>`, and its package is the
    # package the `evalNixvim` of nixvim builds from the same module on
    # the same package set, outside a flake.
    nixvimIsTheNeovimNixvimBuilds =
      let
        module = {
          opts.number = true;
          globals.mapleader = " ";
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixvim.editor = lib.caisson.nixvim.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixvim;
                configModule = module;
              };
            };
        };
        upstream = nixvimOutsideAFlake.evalNixvim {
          modules = [
            module
            { nixpkgs.pkgs = pkgs; }
          ];
        };
      in
      builtins.attrNames top.nixvimConfigurations == [ "x86_64-linux" ]
      &&
        top.nixvimConfigurations.x86_64-linux.editor.config.build.package.drvPath
        == upstream.config.build.package.drvPath
      # The configuration records the nixvim it selects.
      &&
        top.caisson.manifest.children.system.x86_64-linux.children.nixvim.editor.ecosystems.nixvim == {
          from = "ecosystemSrc";
          source = "nixvim";
        };

    # The nixvim integration reads the nixvim source tree alone and
    # does not evaluate the nixvim flake, so the nixpkgs and the other
    # inputs that flake pins take no part in a nixvim configuration, and
    # nixvim's `flake` option is left unset. A source whose flake
    # outputs and inputs throw when read gives the same Neovim as the
    # nixvim flake.
    nixvimReadsTheSourceTreeAlone =
      let
        module = {
          opts.number = true;
        };
        editorFrom =
          ecosystemSrc:
          hiveLib.caisson.nixvim.mkTopConfiguration {
            inherit ecosystemSrc;
            configModule = module;
          };
        tree =
          dependencies:
          {
            inherit (dependencies.nixvim) outPath;
          }
          // builtins.mapAttrs (name: _: throw "the nixvim flake's `${name}` was read") {
            inputs = null;
            outputs = null;
            lib = null;
          };
        fromTree = editorFrom tree;
      in
      fromTree.config.build.package.drvPath == (editorFrom (dependencies: dependencies.nixvim))
      .config.build.package.drvPath
      && !fromTree.options.flake.isDefined;

    # A nemacs configuration is published as
    # `configurations.nemacs.<name>`, and under no other output, since
    # nemacs defines no flake output. Its editor is the one
    # `evalNemacs` of nemacs builds from the same module on the same
    # package set. The core module comes from the flake of nemacs, which
    # registers it for the class. A nemacs configuration nested in a
    # NixOS configuration is a profile of the system, activated by a
    # unit that runs as root, and the NixOS configuration installs the
    # program with which a shell chooses the profile.
    nemacsIsTheEditorNemacsBuilds =
      let
        module = {
          bundles.hello = {
            enable = true;
            init = "(message \"hello\")";
          };
        };
        nemacsConfiguration =
          lib:
          lib.caisson.nemacs.mkConfiguration {
            configModule = module;
          };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nemacs.editor = nemacsConfiguration lib;
              caisson.children.nixos.workstation = lib.caisson.nixos.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    boot.loader.grub.enable = false;
                    fileSystems."/" = {
                      device = "none";
                      fsType = "tmpfs";
                    };
                    system.stateVersion = "25.05";
                    caisson.children.nemacs.workstation-editor = nemacsConfiguration lib;
                  };
              };
            };
        };
        upstream = inputs.nemacs.lib.nemacs.evalNemacs {
          inherit pkgs;
          modules = [ module ];
        };
        workstation = top.nixosConfigurations.workstation.config;
        unit = workstation.systemd.services.caisson-profile-nemacs-workstation-editor;
        topProfile =
          top.caisson.manifest.children.system.x86_64-linux.children.nemacs.editor.outputs.profile;
        published = top.configurations.nemacs.editor;
      in
      published.package.drvPath == upstream.config.build.package.drvPath
      && published.config.bundles.hello.enable
      && published.options ? build
      && builtins.isString published.activationPackage.drvPath
      && published.profile.path == "$HOME/.local/state/caisson/profiles/nemacs/editor"
      &&
        builtins.attrNames top.configurations.nemacs == [
          "editor"
          "workstation-editor"
        ]
      && !(top ? nemacsConfigurations)
      && unit.wantedBy == [ "multi-user.target" ]
      && !(unit.serviceConfig ? User)
      && builtins.elem "/nix/var/nix/profiles/caisson/nemacs/workstation-editor" workstation.environment.profiles
      && pkgs.lib.hasInfix "<dir>/nix/var/nix/profiles/caisson/nemacs/workstation-editor/share/fonts</dir>" workstation.fonts.fontconfig.localConf
      && topProfile.scope == "user"
      && topProfile.path == "$HOME/.local/state/caisson/profiles/nemacs/editor"
      && topProfile.package.drvPath == upstream.config.build.package.drvPath;

    # A nixvim configuration nested in a NixOS configuration is a
    # profile of the system, as an nvf configuration there is. The NixOS
    # configuration writes the unit that activates the profile as root, at boot and at a
    # switch, and installs the program with which a shell chooses the
    # profile. The unit runs `activate` of the activation package of the
    # profile, and the top configuration publishes the configuration with the others.
    # Two nvf, nixvim, or nemacs configurations of the same name, nested
    # at different places under a NixOS configuration or a home-manager
    # configuration, would share one profile path and one unit. The
    # configuration that activates them refuses them with an assertion
    # that names the path and both places. Configurations with different
    # names each get a unit. A home-manager configuration checks its
    # assertions when it is read, so the test reads whether it
    # evaluates.
    profilesThatShareAPathAreRefused =
      let
        configurationOf =
          lib: kind:
          {
            nvf = lib.caisson.nvf.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.nvf;
              configModule.vim.viAlias = true;
            };
            nixvim = lib.caisson.nixvim.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.nixvim;
              configModule.opts.number = true;
            };
            nemacs = lib.caisson.nemacs.mkConfiguration {
              configModule.bundles.hello.enable = true;
            };
          }
          .${kind};
        # Two structural configurations `a` and `b`, each with a
        # configuration of `kind` named `editor` or, when `distinct`,
        # `a-editor` and `b-editor`.
        placesOf =
          lib: kind: distinct:
          builtins.listToAttrs (
            builtins.map
              (place: {
                name = place;
                value = lib.caisson.structural.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      caisson.children.${kind}.${if distinct then "${place}-editor" else "editor"} =
                        configurationOf lib kind;
                    };
                };
              })
              [
                "a"
                "b"
              ]
          );
        nixosOf =
          kind: distinct:
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.nixos.workstation = lib.caisson.nixos.mkConfiguration {
                  configModule =
                    { lib, ... }:
                    {
                      imports = [ minimalNixosBase ];
                      caisson.children.structural = placesOf lib kind distinct;
                    };
                };
              };
          }).nixosConfigurations.workstation.config;
        homeOf =
          distinct:
          (hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.home-manager;
                  configModule =
                    { lib, ... }:
                    {
                      home.homeDirectory = "/home/alice";
                      home.stateVersion = "25.05";
                      caisson.children.structural = placesOf lib "nvf" distinct;
                    };
                };
              };
          }).homeConfigurations.alice;
        failedOf =
          config:
          builtins.map (assertion: assertion.message) (
            builtins.filter (assertion: !assertion.assertion) config.assertions
          );
        refuses =
          config: path: kind:
          builtins.any (
            message:
            pkgs.lib.hasInfix "${path}: structural a / ${kind} editor, structural b / ${kind} editor" message
          ) (failedOf config);
        unitsOf =
          config:
          builtins.filter (name: pkgs.lib.hasPrefix "caisson-profile-" name) (
            builtins.attrNames config.systemd.services
          );
        refusedUnderNixos =
          kind: refuses (nixosOf kind false) "/nix/var/nix/profiles/caisson/${kind}/editor" kind;
        distinctUnderNixos =
          kind:
          let
            config = nixosOf kind true;
          in
          failedOf config == [ ]
          &&
            unitsOf config == [
              "caisson-profile-${kind}-a-editor"
              "caisson-profile-${kind}-b-editor"
            ];
      in
      builtins.all refusedUnderNixos [
        "nvf"
        "nixvim"
        "nemacs"
      ]
      && builtins.all distinctUnderNixos [
        "nvf"
        "nixvim"
        "nemacs"
      ]
      && !(builtins.tryEval (homeOf false).activationPackage.drvPath).success
      && builtins.isString (homeOf true).activationPackage.drvPath;

    nixvimProfilesInsideANixosConfigurationAreActivated =
      let
        module = {
          opts.number = true;
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.workstation = lib.caisson.nixos.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    imports = [ minimalNixosBase ];
                    caisson.children.nixvim.system-editor = lib.caisson.nixvim.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.nixvim;
                      configModule = module;
                    };
                  };
              };
            };
        };
        upstream = nixvimOutsideAFlake.evalNixvim {
          modules = [
            module
            { nixpkgs.pkgs = pkgs; }
          ];
        };
        nixosConfig = top.nixosConfigurations.workstation.config;
        unit = nixosConfig.systemd.services.caisson-profile-nixvim-system-editor;
        profile =
          top.caisson.manifest.children.system.x86_64-linux.children.nixos.workstation.children.system.x86_64-linux.children.nixvim.system-editor.outputs;
      in
      builtins.attrNames top.nixvimConfigurations.x86_64-linux == [ "system-editor" ]
      && profile.package.drvPath == upstream.config.build.package.drvPath
      && profile.profile.scope == "system"
      && unit.wantedBy == [ "multi-user.target" ]
      && !(unit.serviceConfig ? User)
      && builtins.elem profile.activationPackage.drvPath (
        builtins.attrNames (builtins.getContext unit.serviceConfig.ExecStart)
      )
      && builtins.elem "/nix/var/nix/profiles/caisson/nixvim/system-editor" nixosConfig.environment.profiles;

    # A nix-topology configuration that declares NixOS configurations has the
    # nodes and the rendered diagram that nix-topology makes of those
    # NixOS configurations evaluated with its NixOS module. Its diagram
    # shows `gamma`, which a structural group of the nix-topology
    # configuration declares. It leaves out `inner`, which the NixOS
    # configuration `alpha` declares. Its
    # NixOS configurations get caisson's NixOS module `topology` from
    # the default of the topology class, and `inner` does not. It is
    # published as `topology.<system>`, and its NixOS configurations as
    # `nixosConfigurations`. The nix-topology configuration `lab` beside
    # it is evaluated, and `caisson.exported.nix-topology` leaves it out
    # of `configurations.nix-topology` and of `topology.<system>`.
    topologyReadsTheNixosConfigurationsDeclaredInside =
      let
        nixosModule = {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "none";
            fsType = "tmpfs";
          };
          system.stateVersion = "25.05";
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nix-topology.topology = lib.caisson.nix-topology.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nix-topology;
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.alpha = lib.caisson.nixos.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          imports = [ nixosModule ];
                          caisson.children.nixos.inner = lib.caisson.nixos.mkConfiguration {
                            configModule = nixosModule;
                          };
                        };
                    };
                    caisson.children.nixos.beta = lib.caisson.nixos.mkConfiguration {
                      configModule = nixosModule;
                    };
                    caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                      configModule =
                        { lib, ... }:
                        {
                          caisson.children.nixos.gamma = lib.caisson.nixos.mkConfiguration {
                            configModule = nixosModule;
                          };
                        };
                    };
                  };
              };
              caisson.children.nix-topology.lab = lib.caisson.nix-topology.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nix-topology;
                configModule = { };
              };
              caisson.exported.nix-topology = configurations: { inherit (configurations) topology; };
            };
        };
        nixosChildren = topologyManifest.children.system.x86_64-linux.children.nixos;
        # Whether a NixOS configuration has the options the NixOS module
        # of nix-topology declares.
        hasTopologyOptions = manifest: manifest.value.options ? topology;
        upstreamNixosConfiguration =
          hostName:
          import "${inputs.nixpkgs}/nixos/lib/eval-config.nix" {
            system = "x86_64-linux";
            modules = [
              nixosModule
              "${inputs.nix-topology}/nixos/module.nix"
              { networking.hostName = hostName; }
            ];
          };
        upstream = import inputs.nix-topology {
          pkgs = pkgs.extend (import "${inputs.nix-topology}/pkgs/default.nix");
          modules = [
            {
              nixosConfigurations = {
                alpha = upstreamNixosConfiguration "alpha";
                beta = upstreamNixosConfiguration "beta";
                gamma = upstreamNixosConfiguration "gamma";
              };
            }
          ];
        };
        topology = top.topology.x86_64-linux;
        topologyChildren = top.caisson.manifest.children.system.x86_64-linux.children.nix-topology;
        topologyManifest = topologyChildren.topology;
      in
      builtins.attrNames top.topology == [ "x86_64-linux" ]
      && builtins.attrNames top.configurations.nix-topology == [ "topology" ]
      && builtins.attrNames topologyChildren.lab.value.config.nodes == [ ]
      &&
        builtins.attrNames top.nixosConfigurations == [
          "alpha"
          "beta"
          "gamma"
          "inner"
        ]
      &&
        builtins.attrNames topology.config.nixosConfigurations == [
          "alpha"
          "beta"
          "gamma"
        ]
      && hasTopologyOptions nixosChildren.beta
      && !hasTopologyOptions nixosChildren.alpha.children.system.x86_64-linux.children.nixos.inner
      && builtins.attrNames topology.config.nodes == builtins.attrNames upstream.config.nodes
      && builtins.elem "alpha" (builtins.attrNames topology.config.nodes)
      && topology.config.output.drvPath == upstream.config.output.drvPath
      # The nix-topology configuration records the nix-topology it selects.
      # Each NixOS configuration nested in the nix-topology configuration
      # records the module collection of the composition.
      &&
        topologyManifest.ecosystems.nix-topology == {
          from = "ecosystemSrc";
          source = "nix-topology";
        }
      &&
        topologyManifest.children.system.x86_64-linux.children.nixos.alpha.ecosystems.nixos == {
          from = "defaultEcosystemSrc";
          source = "nixpkgs";
        };

    # A NixOS configuration that passes `moduleImports` without
    # caisson's NixOS module `topology` has no `topology` options, and
    # the nix-topology configuration leaves it out of the diagram, as
    # nix-topology's flake module does. The diagram of the rest builds.
    topologyLeavesOutANixosConfigurationWithoutTheTopologyOptions =
      let
        nixosModule = {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "none";
            fsType = "tmpfs";
          };
          system.stateVersion = "25.05";
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nix-topology.topology = lib.caisson.nix-topology.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nix-topology;
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixos.h1 = lib.caisson.nixos.mkConfiguration {
                      moduleImports = _lib: [ ];
                      configModule = nixosModule;
                    };
                    caisson.children.nixos.h2 = lib.caisson.nixos.mkConfiguration {
                      configModule = nixosModule;
                    };
                  };
              };
            };
        };
        topology = top.topology.x86_64-linux;
      in
      builtins.attrNames top.nixosConfigurations == [
        "h1"
        "h2"
      ]
      && builtins.attrNames topology.config.nixosConfigurations == [ "h2" ]
      && builtins.isString topology.config.output.drvPath;

    # A kubenix configuration is published as
    # `configurations.kubenix.<name>`, its evaluation result, which is
    # the result the `evalModules` of kubenix gives the same module on
    # the same package set. It is published under no other output, since
    # kubenix defines no flake output.
    kubenixIsTheResultKubenixBuilds =
      let
        module =
          { kubenix, ... }:
          {
            imports = [ kubenix.modules.k8s ];
            kubernetes.resources.configMaps.demo.data.greeting = "hello";
          };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.kubenix.cluster = lib.caisson.kubenix.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.kubenix;
                configModule = module;
              };
            };
        };
        upstream = import "${inputs.kubenix}/lib/eval-modules.nix" { inherit pkgs; } { inherit module; };
      in
      top.configurations.kubenix.cluster.config.kubernetes.result.drvPath
      == upstream.config.kubernetes.result.drvPath
      && builtins.attrNames top.configurations.kubenix == [ "cluster" ]
      && !(top ? kubenixConfigurations)
      # The configuration records the kubenix it selects.
      &&
        top.caisson.manifest.children.system.x86_64-linux.children.kubenix.cluster.ecosystems.kubenix == {
          from = "ecosystemSrc";
          source = "kubenix";
        };

    # nixidy gives the modules of a nixidy configuration `lib` and
    # `pkgs`, so either one in `ecosystemArgs.extraSpecialArgs` is
    # refused, and the configuration fails where it is read. Its
    # modules receive the library that nixidy builds, with the
    # namespaces of nixidy's library and those of the composition.
    nixidyRefusesLibAndPkgs =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            let
              probeWith =
                extraSpecialArgs:
                lib.caisson.nixidy.mkConfigurationWithEcosystemArgs {
                  ecosystemSrc = dependencies: dependencies.nixidy;
                  ecosystemArgs = { inherit extraSpecialArgs; };
                  configModule =
                    { lib, pkgs, ... }:
                    {
                      options.probe = lib.mkOption {
                        default = (lib ? probeMarker) || (pkgs ? probeMarker);
                      };
                    };
                };
            in
            {
              caisson.children.nixidy = {
                with-lib = probeWith {
                  lib = lib // {
                    probeMarker = true;
                  };
                };
                with-pkgs = probeWith {
                  pkgs = pkgs // {
                    probeMarker = true;
                  };
                };
              };
            };
        };
        envs = top.nixidyEnvs.x86_64-linux;
        fails = value: !(builtins.tryEval (builtins.deepSeq value true)).success;
      in
      fails envs.with-lib.config.probe && fails envs.with-pkgs.config.probe;

    nixidyModulesKeepNixidyLib =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixidy.plain = lib.caisson.nixidy.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixidy;
                configModule =
                  { lib, ... }:
                  {
                    options.probe = lib.mkOption {
                      default = lib ? helm && lib ? kube && lib ? caisson;
                    };
                  };
              };
            };
        };
      in
      top.nixidyEnvs.x86_64-linux.plain.config.probe;

    # `ecosystemArgs.pkgs` replaces the package set of the `mkEnv`
    # call, and the modules receive it as `pkgs`.
    nixidyModulesReceiveEcosystemArgsPkgs =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixidy.marked = lib.caisson.nixidy.mkConfigurationWithEcosystemArgs {
                ecosystemSrc = dependencies: dependencies.nixidy;
                ecosystemArgs.pkgs = pkgs // {
                  probeMarker = true;
                };
                configModule =
                  { lib, pkgs, ... }:
                  {
                    options.probe = lib.mkOption {
                      default = pkgs ? probeMarker;
                    };
                  };
              };
            };
        };
      in
      top.nixidyEnvs.x86_64-linux.marked.config.probe;

    # A nixidy configuration is published as
    # `nixidyEnvs.<system>.<name>`, and its rendered environment is the
    # environment the `mkEnvs` of nixidy renders under the same name
    # from the same module on the same package set: its environment is
    # the name it is declared under, and its root path is
    # `./manifests/<name>`. A module of the configuration sets others
    # over those, as it does under `mkEnvs`. A nixidy configuration
    # nested in another configuration takes the name it is declared
    # under there. A nixidy configuration that is a top configuration is
    # declared under no name, and it renders the environment the
    # `mkEnv` of nixidy renders from the same module, whatever the
    # name of the composition.
    nixidyIsTheEnvironmentNixidyRenders =
      let
        module = {
          nixidy.target.repository = "https://example.com/manifests.git";
          nixidy.target.branch = "main";
          applications.demo = {
            namespace = "demo";
            resources.configMaps.demo.data.greeting = "hello";
          };
        };
        elsewhere = {
          nixidy.env = "elsewhere";
          nixidy.target.rootPath = "./elsewhere";
        };
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixidy = {
                prod = lib.caisson.nixidy.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.nixidy;
                  configModule = module;
                };
                staging = lib.caisson.nixidy.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.nixidy;
                  configModule = module;
                };
                moved = lib.caisson.nixidy.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.nixidy;
                  configModule = {
                    imports = [
                      module
                      elsewhere
                    ];
                  };
                };
              };
              caisson.children.structural.cluster = lib.caisson.structural.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    caisson.children.nixidy.nested = lib.caisson.nixidy.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.nixidy;
                      configModule = module;
                    };
                  };
              };
            };
        };
        envs = top.nixidyEnvs.x86_64-linux;
        upstreamEnvs = inputs.nixidy.lib.mkEnvs {
          inherit pkgs;
          envs = {
            prod.modules = [ module ];
            staging.modules = [ module ];
            moved.modules = [
              module
              elsewhere
            ];
            nested.modules = [ module ];
          };
        };
        sameAs =
          env: upstream:
          env.environmentPackage.drvPath == upstream.environmentPackage.drvPath
          && env.config.nixidy.env == upstream.config.nixidy.env
          && env.config.nixidy.target.rootPath == upstream.config.nixidy.target.rootPath;
        namedTop = (core.mkLib (hiveLibArgs // { name = "apps"; })).caisson.nixidy.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.nixidy;
          moduleImports = _lib: [ ];
          configModule = module;
        };
        upstream = inputs.nixidy.lib.mkEnv {
          inherit pkgs;
          modules = [ module ];
        };
      in
      builtins.attrNames envs == [
        "moved"
        "nested"
        "prod"
        "staging"
      ]
      && sameAs envs.prod upstreamEnvs.prod
      && sameAs envs.staging upstreamEnvs.staging
      && sameAs envs.moved upstreamEnvs.moved
      && sameAs envs.nested upstreamEnvs.nested
      && envs.prod.config.nixidy.env == "prod"
      && envs.prod.config.nixidy.target.rootPath == "./manifests/prod"
      && envs.moved.config.nixidy.env == "elsewhere"
      && envs.moved.config.nixidy.target.rootPath == "./elsewhere"
      && envs.nested.config.nixidy.target.rootPath == "./manifests/nested"
      && sameAs namedTop upstream
      && namedTop.config.nixidy.env == "default"
      # The configuration records the nixidy it selects.
      &&
        top.caisson.manifest.children.system.x86_64-linux.children.nixidy.prod.ecosystems.nixidy == {
          from = "ecosystemSrc";
          source = "nixidy";
        };

    # A NixOS configuration activates the profile nested in a hjem
    # configuration as the user of that hjem configuration and of no
    # other. The NixOS configuration here declares hjem configurations
    # for `alice` and `bob`, a home-manager configuration for `carol`,
    # and a profile of the system. The hjem and home-manager
    # configurations declare a profile apiece. The child configurations
    # of the NixOS configuration are at the same depth, so a NixOS configuration that matched a profile to the
    # configuration above it by depth would activate each profile for
    # every user. The NixOS configuration writes a unit for the profile
    # of the system, and a unit for the profile of each hjem user, as
    # that user; the home-manager configuration activates its profile
    # itself. The hjem configuration of `dave` sets `enable` to false, so
    # the NixOS configuration writes no unit for its profile.
    profilesBelongToTheConfigurationAboveThem =
      let
        probe = import ../hjem-system { inherit inputs pkgs; };
        editor =
          lib:
          lib.caisson.nvf.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nvf;
            configModule.vim.viAlias = true;
          };
        withEditor =
          name:
          { lib, ... }:
          {
            caisson.children.nvf.${name} = editor lib;
          };
        top = probe.lib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.probe-nixos = lib.caisson.nixos.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    imports = [ probe.baseModule ];
                    users.users.alice.isNormalUser = true;
                    users.users.bob.isNormalUser = true;
                    users.users.carol.isNormalUser = true;
                    caisson.children.nvf.system-editor = editor lib;
                    users.users.dave.isNormalUser = true;
                    caisson.children.hjem = {
                      alice = lib.caisson.hjem.mkConfiguration { configModule = withEditor "alice-editor"; };
                      bob = lib.caisson.hjem.mkConfiguration { configModule = withEditor "bob-editor"; };
                      dave = lib.caisson.hjem.mkConfiguration {
                        configModule = {
                          imports = [ (withEditor "dave-editor") ];
                          enable = false;
                        };
                      };
                    };
                    caisson.children.home-manager.carol = lib.caisson.home-manager.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.home-manager;
                      configModule = {
                        imports = [ (withEditor "carol-editor") ];
                        home.stateVersion = "25.05";
                      };
                    };
                  };
              };
            };
        };
        services = top.nixosConfigurations.probe-nixos.config.systemd.services;
        profileUnits = builtins.filter (name: probe.pkgs.lib.hasPrefix "caisson-profile-" name) (
          builtins.attrNames services
        );
      in
      profileUnits == [
        "caisson-profile-alice-nvf-alice-editor"
        "caisson-profile-bob-nvf-bob-editor"
        "caisson-profile-nvf-system-editor"
      ]
      && services.caisson-profile-alice-nvf-alice-editor.serviceConfig.User == "alice"
      && services.caisson-profile-bob-nvf-bob-editor.serviceConfig.User == "bob";

    # A system-manager configuration refuses a home-manager configuration that
    # sets `caisson.useUserPackages`, with an assertion that names the
    # home-manager configuration and the user. system-manager throws
    # the failed assertions where `systemConfigs.box` is read, so the
    # check reads whether it throws, and that the same system-manager
    # configuration with the option unset evaluates.
    systemManagerRefusesUseUserPackages =
      let
        topWith =
          useUserPackages:
          hiveLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.system-manager.box = lib.caisson.system-manager.mkConfiguration {
                  ecosystemSrc = dependencies: dependencies.system-manager;
                  configModule =
                    { lib, ... }:
                    {
                      system-manager.allowAnyDistro = true;
                      users.groups.probe.gid = 5000;
                      users.users.probe = {
                        isNormalUser = true;
                        uid = 5000;
                        group = "probe";
                        home = "/home/probe";
                      };
                      caisson.children.home-manager.probe = lib.caisson.home-manager.mkConfiguration {
                        ecosystemSrc = dependencies: dependencies.home-manager;
                        configModule = {
                          home.stateVersion = "25.05";
                          caisson.useUserPackages = useUserPackages;
                        };
                      };
                    };
                };
              };
          };
        evaluates =
          useUserPackages: (builtins.tryEval (topWith useUserPackages).systemConfigs.box.drvPath).success;
      in
      evaluates false && !(evaluates true);

    # A system-manager configuration whose module defines
    # `nixpkgs.hostPlatform`, to the platform of its package set or to
    # another, or `nixpkgs.overlays`, is refused, and its assertions hold
    # none of the `nixpkgs` options (`nixpkgsOptionsRefusalModule`,
    # whose message the `nixpkgs-options` check reads).
    systemManagerRefusesItsNixpkgsOptions =
      let
        systemWith =
          extra:
          hiveLib.caisson.system-manager.mkTopConfiguration {
            ecosystemSrc = dependencies: dependencies.system-manager;
            configModule = {
              imports = [ extra ];
              system-manager.allowAnyDistro = true;
            };
          };
        refused = extra: !(builtins.tryEval (systemWith extra).drvPath).success;
      in
      builtins.isString (systemWith { }).drvPath
      &&
      builtins.filter (pkgs.lib.hasInfix "`nixpkgs.") (systemManagerFailedAssertionsWith { }) == [ ]
      && refused { nixpkgs.hostPlatform = "x86_64-linux"; }
      && refused { nixpkgs.hostPlatform = "aarch64-linux"; }
      && refused { nixpkgs.overlays = [ (_: _: { }) ]; };

    # A system-manager configuration refuses a hjem configuration whose
    # user has no account in its `users.users`, with an assertion that
    # opens with the name of system-manager's hjem activation module.
    systemManagerRefusesHjemUsersWithoutAnAccount =
      builtins.any
        (pkgs.lib.hasPrefix "caisson's `hjem-activation` system-manager module: this system-manager configuration has no enabled account in `users.users` for the user of the hjem configuration `alice`, `alice`")
        (
          systemManagerFailedAssertionsWith (
            { lib, ... }:
            {
              caisson.children.hjem.alice = lib.caisson.hjem.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.hjem;
                configModule.user = "alice";
              };
            }
          )
        );

    # A home-manager or hjem configuration gets the parent module of the
    # NixOS or nix-darwin configuration it is declared in, and none from
    # a configuration further up, so it reads the account of that
    # configuration:
    #
    # - `alice` in NixOS `vm` in nix-darwin `mac` reads `/home/alice`;
    # - `alice` in nix-darwin `mac` in NixOS `host` reads `/Users/alice`;
    # - `alice` in NixOS `inner` in NixOS `outer` reads the directory
    #   that `inner` declares;
    # - `alice` in structural `group` in NixOS `host` reads the directory
    #   that `host` declares, since a structural configuration adds no
    #   level.
    parentModulesComeFromTheNearestSystemConfiguration =
      let
        mixedLib = core.mkLib (
          hiveLibArgs
          // {
            dependencies = hiveLibArgs.dependencies // {
              inherit (inputs) nix-darwin;
            };
          }
        );
        nixosWith =
          lib: home: extra:
          lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = {
              imports = [
                minimalNixosBase
                extra
              ];
              users.users.alice = {
                isNormalUser = true;
                inherit home;
              };
            };
          };
        darwinWith =
          lib: extra:
          lib.caisson.nix-darwin.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nix-darwin;
            configModule = {
              imports = [ extra ];
              system.stateVersion = 6;
              users.users.alice.home = "/Users/alice";
            };
          };
        alice = lib: {
          caisson.children.hjem.alice = lib.caisson.hjem.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.hjem;
            configModule = {
              user = "alice";
              files.".probe".text = "probe";
            };
          };
          caisson.children.home-manager.alice = lib.caisson.home-manager.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.home-manager;
            configModule.home.stateVersion = "25.05";
          };
        };
        # Whether `home.homeDirectory` of the home-manager configuration
        # is `directory`, and the file of the hjem configuration is
        # linked under `directory`. Reading either fails where both
        # parent modules set them.
        readsFrom =
          directory: configModule:
          let
            top = mixedLib.caisson.structural.mkTopConfiguration {
              moduleImports = _lib: [ ];
              inherit configModule;
            };
            homeManager = builtins.head (builtins.attrValues top.configurations.home-manager);
            hjem = builtins.head (builtins.attrValues top.configurations.hjem);
            read = [
              homeManager.config.home.homeDirectory
              (builtins.head hjem.manifest.files).target
            ];
            tried = builtins.tryEval (builtins.deepSeq read read);
          in
          tried.success
          &&
            tried.value == [
              directory
              "${directory}/.probe"
            ];
      in
      readsFrom "/home/alice" (
        { lib, ... }:
        {
          caisson.children.nix-darwin.mac = darwinWith lib (
            { lib, ... }:
            {
              caisson.children.nixos.vm = nixosWith lib "/home/alice" ({ lib, ... }: alice lib);
            }
          );
        }
      )
      && readsFrom "/Users/alice" (
        { lib, ... }:
        {
          caisson.children.nixos.host = nixosWith lib "/home/alice" (
            { lib, ... }:
            {
              caisson.children.nix-darwin.mac = darwinWith lib ({ lib, ... }: alice lib);
            }
          );
        }
      )
      && readsFrom "/home/inner-alice" (
        { lib, ... }:
        {
          caisson.children.nixos.outer = nixosWith lib "/home/outer-alice" (
            { lib, ... }:
            {
              caisson.children.nixos.inner = nixosWith lib "/home/inner-alice" ({ lib, ... }: alice lib);
            }
          );
        }
      )
      && readsFrom "/home/grouped-alice" (
        { lib, ... }:
        {
          caisson.children.nixos.host = nixosWith lib "/home/grouped-alice" (
            { lib, ... }:
            {
              caisson.children.structural.group = lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule = { lib, ... }: alice lib;
              };
            }
          );
        }
      );

    # A configuration that fails when its value is read fails no other
    # output: the names of the outputs evaluate, and so does the NixOS
    # configuration beside the failing ones. A misspelled option is
    # checked where the configuration is read, as a failed assertion
    # is, and the module system checks it on every read of `config`
    # and `options` of an evaluation, so caisson reads the
    # configurations, exports and checks a configuration declares from
    # an evaluation that does not check it.
    failingConfigurationsLeaveTheOthers =
      let
        top = failingConfigurationsTop;
      in
      builtins.attrNames top.nixosConfigurations == [
        "good"
        "refusing"
        "typo"
      ]
      &&
        builtins.attrNames top.homeConfigurations == [
          "alice@typo"
          "bob@refusing"
        ]
      && builtins.attrNames top.systemConfigs == [ "box" ]
      && builtins.all (name: top.checks.x86_64-linux ? ${name}) [
        "good/toplevel"
        "typo/toplevel"
        "refusing/toplevel"
        "box/toplevel"
      ]
      && top.nixosConfigurations.good.config.system.stateVersion == "25.05"
      && builtins.isString top.nixosConfigurations.good.config.system.build.toplevel.drvPath
      # The same for a configuration of each integration that misspells
      # an option or fails an assertion.
      && (
        let
          top = misspelledInEveryIntegrationTop;
          bySystem = attrset: builtins.attrNames top.${attrset}.x86_64-linux;
        in
        builtins.attrNames top.nixosConfigurations == [
          "good"
          "guest"
          "microvm-host"
          "misspelled-microvm"
          "misspelled-nixos"
          "misspelled-nixos-minimal"
        ]
        &&
          builtins.attrNames top.homeConfigurations == [
            "misspelled-home-manager"
            "misspelled-home-manager-minimal"
            "registered@misspelled-nixos"
          ]
        &&
          builtins.attrNames top.hjemConfigurations == [
            "misspelled-hjem"
            "refusing-hjem"
          ]
        &&
          builtins.attrNames top.diskoConfigurations == [
            "misspelled-caisson-disko"
            "misspelled-disko"
            "refusing-caisson-disko"
          ]
        && builtins.attrNames top.systemConfigs == [ "misspelled-system-manager" ]
        && builtins.attrNames top.terranixConfigurations == [ "misspelled-terranix" ]
        && builtins.attrNames top.configurations.kubenix == [ "misspelled-kubenix" ]
        && builtins.attrNames top.configurations.nemacs == [ "misspelled-nemacs" ]
        &&
          bySystem "nixidyEnvs" == [
            "misspelled-nixidy"
            "refusing-nixidy"
          ]
        &&
          bySystem "nixvimConfigurations" == [
            "misspelled-nixvim"
            "refusing-nixvim"
          ]
        && builtins.attrNames top.configurations.nvf == [ "misspelled-nvf" ]
        && top ? colmenaHive
        && top.formatter ? x86_64-linux
        && top.topology ? x86_64-linux
        &&
          builtins.attrNames top.checks.x86_64-linux == [
            "colmenaHive/evaluation"
            "default-package"
            "formatter/evaluation"
            "good/toplevel"
            "json"
            "microvm-host/evaluation"
            "microvm-host/misspelled-caisson-microvm/toplevel"
            "microvm-host/toplevel"
            "misspelled-caisson-disko/format"
            "misspelled-caisson-facter/evaluation"
            "misspelled-disko/format"
            "misspelled-hjem/manifest"
            "misspelled-home-manager-minimal/activation"
            "misspelled-home-manager/activation"
            "misspelled-nemacs/activation"
            "misspelled-nixidy/environment"
            "misspelled-nixos-minimal/evaluation"
            "misspelled-nixos/activation"
            "misspelled-nixos/toplevel"
            "misspelled-nixvim/activation"
            "misspelled-nvf/activation"
            "misspelled-structural/evaluation"
            "misspelled-system-manager/toplevel"
            "output"
            "refusing-caisson-disko/format"
            "refusing-hjem/manifest"
            "refusing-nixidy/environment"
            "refusing-nixvim/activation"
            "registries"
            "result"
            "runner"
            "test"
            "unit"
          ]
        && builtins.isString top.nixosConfigurations.good.config.system.build.toplevel.drvPath
        && top.nixosConfigurations.microvm-host.config.system.stateVersion == "25.05"
      )
      && builtins.attrNames misspelledUpstreamHiveTop.colmenaHive.nodes == [ "alpha" ]
      && builtins.isString misspelledUpstreamHiveTop.nixosConfigurations.good.config.system.build.toplevel.drvPath
      && builtins.attrNames misspelledNixops4Top.nixosConfigurations == [ "good" ]
      && (
        let
          export = nixops4Export misspelledNixops4Top.nixops4;
        in
        builtins.attrNames export.members == [
          "address"
          "group"
          "probe"
        ]
        && builtins.isAttrs (builtins.deepSeq export.members.group.members.inner.resource.inputs { })
      )
      && builtins.isString misspelledNixops4Top.nixosConfigurations.good.config.system.build.toplevel.drvPath
      &&
        builtins.attrNames refusingPackageConfigTop.nixosConfigurations == [
          "good"
          "on-misspelled"
          "on-refusing"
        ]
      && builtins.isString refusingPackageConfigTop.nixosConfigurations.good.config.system.build.toplevel.drvPath
      &&
        builtins.attrNames failingDarwinTop.darwinConfigurations == [
          "good"
          "misspelled"
          "refusing"
        ]
      && builtins.isString failingDarwinTop.darwinConfigurations.good.system.drvPath;

    # A configuration constructed with an argument caisson refuses, and
    # that caisson does not need to find the outputs of the flake,
    # fails its own outputs alone. Beside it, the configurations, the
    # package and the `lib` output of the flake evaluate. The refused
    # arguments are:
    #
    # - special arguments of the `WithEcosystemArgs` variant that name
    #   one caisson supplies;
    # - a `moduleImports` that selects a registered module of another
    #   class;
    # - a `moduleImports` that returns no list, and an
    #   `extraModuleImports` that is not a function;
    # - no `configModule`, with nothing registered under the name of
    #   the configuration;
    # - `overlays` in the `ecosystemArgs` of a system-manager
    #   configuration;
    # - a `meta.nodeNixpkgs` of a colmena hive that is not a package
    #   set, for the node `refused`, beside the node `alpha`;
    # - an `ecosystemSrc` that is not a function;
    # - an `ecosystemSrc` that selects a source of the wrong kind;
    # - the `ecosystemSrc` of a home-manager configuration that selects
    #   a home-manager other than the one the composition declares,
    #   tests/pinned-world/second-home-manager, whose files throw when
    #   they are read.
    refusedArgumentsFailTheirConfigurationAlone =
      let
        fails = value: !(builtins.tryEval (builtins.deepSeq value value)).success;
        healthy =
          top:
          top.nixosConfigurations.good.config.system.stateVersion == "25.05"
          && builtins.isString top.homeConfigurations.alice.activationPackage.drvPath
          && builtins.isString top.systemConfigs.box.drvPath
          && builtins.isString top.packages.x86_64-linux.hello.drvPath
          && builtins.isAttrs top.lib.caisson.nixos
          && builtins.isString top.checks.x86_64-linux."good/toplevel".drvPath;
        # A top configuration whose module declares the NixOS configuration and the
        # home-manager configuration `refused` that `refused lib`
        # returns.
        nixosAndHome =
          refused:
          refusedArgumentTopWith (
            lib:
            let
              configurations = refused lib;
            in
            {
              caisson.children.nixos.refused = configurations.nixos;
              caisson.children.home-manager.refused = configurations.home-manager;
            }
          );
        confined =
          top:
          healthy top
          &&
            builtins.attrNames top.nixosConfigurations == [
              "good"
              "refused"
            ]
          &&
            builtins.attrNames top.homeConfigurations == [
              "alice"
              "refused"
            ]
          && fails top.nixosConfigurations.refused.config.system.stateVersion
          && fails top.nixosConfigurations.refused.config.system.build.toplevel.drvPath
          && fails top.checks.x86_64-linux."refused/toplevel".drvPath
          && fails top.homeConfigurations.refused.activationPackage.drvPath;
        systemManager = refusedArgumentTopWith (lib: {
          caisson.children.system-manager.refused =
            lib.caisson.system-manager.mkConfigurationWithEcosystemArgs
              {
                ecosystemSrc = dependencies: dependencies.system-manager;
                configModule.config.system-manager.allowAnyDistro = true;
                ecosystemArgs.overlays = [ (_final: _prev: { }) ];
              };
        });
        colmena = refusedArgumentTopWith (lib: {
          caisson.children.colmena.colmenaHive = lib.caisson.colmena.mkConfiguration {
            hive = {
              meta.nixpkgs = pkgs;
              meta.nodeNixpkgs.refused = "/nix/store/not-a-package-set";
              alpha.imports = [ minimalNixosBase ];
              refused.imports = [ minimalNixosBase ];
            };
          };
        });
      in
      confined (
        nixosAndHome (lib: {
          nixos = lib.caisson.nixos.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = minimalNixosBase;
            ecosystemArgs.specialArgs.lib = lib;
          };
          home-manager = lib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.home-manager;
            configModule = aliceHomeModule;
            ecosystemArgs.extraSpecialArgs.osConfig = { };
          };
        })
      )
      && confined (
        nixosAndHome (lib: {
          nixos = lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = minimalNixosBase;
            moduleImports = lib: [ lib.caisson.modules.homeManager."caisson/default" ];
          };
          home-manager = lib.caisson.home-manager.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.home-manager;
            configModule = aliceHomeModule;
            moduleImports = lib: [ lib.caisson.modules.nixos."caisson/default" ];
          };
        })
      )
      && confined (
        nixosAndHome (lib: {
          nixos = lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
            configModule = minimalNixosBase;
            moduleImports = _lib: { };
          };
          home-manager = lib.caisson.home-manager.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.home-manager;
            configModule = aliceHomeModule;
            extraModuleImports = [ ];
          };
        })
      )
      && confined (
        nixosAndHome (lib: {
          nixos = lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.nixpkgs;
          };
          home-manager = lib.caisson.home-manager.mkConfiguration {
            ecosystemSrc = dependencies: dependencies.home-manager;
          };
        })
      )
      && confined (
        nixosAndHome (lib: {
          nixos = lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = ./class-probe;
            configModule = minimalNixosBase;
          };
          home-manager = lib.caisson.home-manager.mkConfiguration {
            ecosystemSrc = ./second-home-manager;
            configModule = aliceHomeModule;
          };
        })
      )
      && confined (
        nixosAndHome (lib: {
          nixos = lib.caisson.nixos.mkConfiguration {
            ecosystemSrc = _dependencies: ./class-probe;
            configModule = minimalNixosBase;
          };
          home-manager = lib.caisson.home-manager.mkConfiguration {
            ecosystemSrc = _dependencies: ./second-home-manager;
            configModule = aliceHomeModule;
          };
        })
      )
      && healthy systemManager
      &&
        builtins.attrNames systemManager.systemConfigs == [
          "box"
          "refused"
        ]
      && fails systemManager.systemConfigs.refused.drvPath
      && healthy colmena
      &&
        builtins.attrNames colmena.colmenaHive.nodes == [
          "alpha"
          "refused"
        ]
      && builtins.isString colmena.colmenaHive.nodes.alpha.config.system.build.toplevel.drvPath
      && fails colmena.colmenaHive.nodes.refused.config.system.stateVersion;

    # A configuration with a misspelled option, a failed assertion or
    # a refused argument fails every check it declares, and the
    # names of its checks are read: the checks of `caisson.checks`,
    # the checks under `perSystem` of a flake-parts configuration, and
    # the default checks of the integration. The checks of the
    # configurations beside it evaluate.
    checksFailWithTheirConfiguration =
      let
        top = failingChecksTop;
        fails = value: !(builtins.tryEval (builtins.deepSeq value value)).success;
        drvPathOf = name: top.checks.x86_64-linux.${name}.drvPath;
        failing = [
          "misspelled/smoke"
          "misspelled/toplevel"
          "refused/smoke"
          "refused/toplevel"
          "refusing/smoke"
          "refusing/toplevel"
          "sub-check"
        ];
        evaluating = [
          "fine-check"
          "good/smoke"
          "good/toplevel"
          "registries"
        ];
      in
      builtins.attrNames top.checks.x86_64-linux
      == builtins.sort builtins.lessThan (failing ++ evaluating)
      && builtins.all (name: fails (drvPathOf name)) failing
      && builtins.all (name: builtins.isString (drvPathOf name)) evaluating;

    # The configuration that fails still fails where its value is
    # read: a NixOS configuration with a misspelled option where its
    # `config`, its `options` or an extension of it is read, a
    # home-manager configuration with a failed assertion where its
    # activation package is read, and a system-manager configuration
    # with a failed assertion where its system is read.
    failingConfigurationsFailWhereRead =
      let
        top = failingConfigurationsTop;
        fails = value: !(builtins.tryEval (builtins.deepSeq value value)).success;
        typo = top.nixosConfigurations.typo;
      in
      fails typo.config.system.stateVersion
      && fails typo.options.system.stateVersion.value
      && fails (typo.extendModules { modules = [ ]; }).config.system.stateVersion
      && fails top.homeConfigurations."bob@refusing".activationPackage.drvPath
      && fails top.systemConfigs.box.drvPath
      # A configuration of each integration that misspells an option or
      # fails an assertion fails where its value or its checks are read.
      # The NixOS host `microvm-host` runs the guests that misspell an
      # option, so its system reads them and fails. Its guest `guest`
      # misspells nothing, and nor does `good`. The check `registries`
      # reads the records of the configurations, which hold no option
      # values.
      && (
        let
          top = misspelledInEveryIntegrationTop;
          systems = attrset: top.${attrset}.x86_64-linux;
          evaluating = [
            "good/toplevel"
            "microvm-host/misspelled-caisson-microvm/toplevel"
            "registries"
          ];
        in
        builtins.all (name: fails top.checks.x86_64-linux.${name}.drvPath) (
          builtins.filter (name: !(builtins.elem name evaluating)) (
            builtins.attrNames top.checks.x86_64-linux
          )
        )
        && builtins.all (name: !(fails top.checks.x86_64-linux.${name}.drvPath)) evaluating
        && fails top.nixosConfigurations.misspelled-nixos.config.system.stateVersion
        && fails top.nixosConfigurations.misspelled-nixos-minimal.config.system.stateVersion
        && fails top.nixosConfigurations.misspelled-microvm.config.system.stateVersion
        && fails top.homeConfigurations.misspelled-home-manager.activationPackage.drvPath
        && fails top.homeConfigurations.misspelled-home-manager-minimal.activationPackage.drvPath
        && fails top.hjemConfigurations.misspelled-hjem.manifest.drvPath
        && fails top.hjemConfigurations.refusing-hjem.manifest.drvPath
        && fails top.diskoConfigurations.misspelled-disko.disko
        && fails top.systemConfigs.misspelled-system-manager.drvPath
        && fails top.terranixConfigurations.misspelled-terranix.drvPath
        && fails top.configurations.kubenix.misspelled-kubenix.config
        && fails top.configurations.nemacs.misspelled-nemacs.activationPackage.drvPath
        && fails (systems "nixidyEnvs").misspelled-nixidy.environmentPackage.drvPath
        && fails (systems "nixidyEnvs").refusing-nixidy.environmentPackage.drvPath
        && fails top.configurations.nvf.misspelled-nvf.activationPackage.drvPath
        && fails top.formatter.x86_64-linux.drvPath
        && fails top.topology.x86_64-linux.config
      )
      && fails misspelledUpstreamHiveTop.colmenaHive.nodes.alpha.config.system.stateVersion
      && fails (nixops4Export misspelledNixops4Top.nixops4).members.address
      && fails refusingPackageConfigTop.nixosConfigurations.on-refusing.config.system.build.toplevel.drvPath
      && fails refusingPackageConfigTop.nixosConfigurations.on-misspelled.config.system.build.toplevel.drvPath
      && fails failingDarwinTop.darwinConfigurations.misspelled.system.drvPath
      && fails failingDarwinTop.darwinConfigurations.refusing.system.drvPath;

    # A system-manager configuration activates the home-manager
    # configuration, the hjem configuration, and the nvf configurations
    # nested in it, as a NixOS configuration does: the
    # home-manager configuration and the hjem configuration take their
    # directory from the account the system-manager configuration
    # declares, the system-manager configuration writes the units that
    # activate them
    # and the profiles, installs the packages of the hjem user, and the
    # home-manager configuration is published as `probe@box`.
    systemManagerActivatesWhatIsDeclaredInside =
      let
        top = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.system-manager.box = lib.caisson.system-manager.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.system-manager;
                configModule =
                  { lib, ... }:
                  {
                    system-manager.allowAnyDistro = true;
                    users.groups.probe.gid = 5000;
                    users.users.probe = {
                      isNormalUser = true;
                      uid = 5000;
                      group = "probe";
                      home = "/home/probe";
                    };
                    caisson.children.home-manager.probe = lib.caisson.home-manager.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.home-manager;
                      configModule.home.stateVersion = "25.05";
                    };
                    caisson.children.hjem.probe = lib.caisson.hjem.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.hjem;
                      configModule =
                        { lib, pkgs, ... }:
                        {
                          files.".config/probe/greeting".text = "hello";
                          packages = [ pkgs.hello ];
                          caisson.children.nvf.hjem-editor = lib.caisson.nvf.mkConfiguration {
                            ecosystemSrc = dependencies: dependencies.nvf;
                            configModule.vim.vimAlias = true;
                          };
                        };
                    };
                    caisson.children.nvf.editor = lib.caisson.nvf.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.nvf;
                      configModule.vim.viAlias = true;
                    };
                  };
              };
            };
        };
        box = top.systemConfigs.box.config;
        children =
          top.caisson.manifest.children.system.x86_64-linux.children.system-manager.box.children.system.x86_64-linux.children;
        homeManagerConfig = children.home-manager.probe.value.config;
        hjem = children.hjem.probe.value.config;
        names = packages: builtins.map (package: package.name or "") packages;
        systemUnit = box.systemd.services.caisson-profile-nvf-editor;
        hjemUnit = box.systemd.services."hjem-activate@probe";
        hjemProfile =
          children.hjem.probe.children.system.x86_64-linux.children.nvf.hjem-editor.outputs.activationPackage;
      in
      homeManagerConfig.home.homeDirectory == "/home/probe"
      # The system-manager configuration records what it applied, and
      # the home-manager configuration compares against it when
      # activated by hand, as inside a NixOS configuration.
      && box.environment.etc ? "caisson/marker.json"
      && pkgs.lib.hasInfix "/etc/caisson/marker.json" children.home-manager.probe.outputs.standaloneActivationPackage.activate.text
      && hjem.directory == "/home/probe"
      && box.systemd.services ? home-manager-probe
      # system-manager cannot reload a template and restarts each changed
      # unit apart, so a single unit for the user runs the steps of hjem
      # in order, and then activates the profile inside the hjem
      # configuration.
      && !(box.systemd.services ? "hjem-activate@")
      && !(box.systemd.services ? "hjem-reload@probe")
      && !(box.systemd.services ? "hjem-update-state@probe")
      && !(box.systemd.services ? caisson-profile-probe-nvf-hjem-editor)
      && builtins.elem hjemProfile.drvPath (builtins.attrNames (builtins.getContext hjemUnit.script))
      # The system-manager configuration activates its profile of the system as root; hjem
      # puts the profile of the user on the `PATH` of the user.
      && systemUnit.wantedBy == [ "multi-user.target" ]
      && !(systemUnit.serviceConfig ? User)
      && builtins.elem "/nix/var/nix/profiles/caisson/nvf/editor" box.environment.profiles
      # system-manager reads `environment.profiles` for `NIX_PROFILES`
      # alone, so the system-manager configuration puts the `bin` and
      # `share` directories of its profile on `PATH` and `XDG_DATA_DIRS`
      # for shells and for the user's systemd.
      && pkgs.lib.hasInfix ''export PATH="/nix/var/nix/profiles/caisson/nvf/editor/bin:''${PATH}"'' box.environment.extraInit
      && pkgs.lib.hasInfix ''export XDG_DATA_DIRS="/nix/var/nix/profiles/caisson/nvf/editor/share:''${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"'' box.environment.extraInit
      &&
        box.environment.etc."environment.d/20-caisson-profiles.conf".text == ''
          PATH=/nix/var/nix/profiles/caisson/nvf/editor/bin:''${PATH}
          XDG_DATA_DIRS=/nix/var/nix/profiles/caisson/nvf/editor/share:''${XDG_DATA_DIRS:-/usr/local/share:/usr/share}
        ''
      &&
        hjem.environment.sessionVariables.PATH == [
          "/home/probe/.local/state/caisson/profiles/nvf/hjem-editor/bin"
          "$PATH"
        ]
      &&
        hjem.environment.sessionVariables.XDG_DATA_DIRS == [
          "/home/probe/.local/state/caisson/profiles/nvf/hjem-editor/share"
          "\${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
        ]
      && builtins.elem pkgs.hello.name (names box.users.users.probe.packages)
      && builtins.attrNames top.homeConfigurations == [ "probe@box" ];

    # A terranix configuration that is a top configuration is its `config.tf.json`
    # file, built from the package set of the composition with the
    # evaluated configuration in its `passthru`, and its modules get the
    # composed library. Declared under a structural top configuration, it is published
    # as `terranixConfigurations.<name>`.
    terranixConfigurationEvaluatesEndToEnd =
      let
        module =
          { lib, ... }:
          {
            config.terraform.required_version = ">= 1.0";
            config.output.composed.value = lib ? caisson-core;
          };
        terraform = hiveLib.caisson.terranix.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.terranix;
          configModule = module;
        };
        published = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.terranix.infra = lib.caisson.terranix.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.terranix;
                configModule = module;
              };
            };
        };
      in
      builtins.isString terraform.drvPath
      && terraform.name == "config.tf.json"
      && terraform.passthru.config.terraform.required_version == ">= 1.0"
      && terraform.passthru.config.output.composed.value
      && published.terranixConfigurations.infra.drvPath == terraform.drvPath
      # The configuration records the terranix it selects.
      &&
        published.caisson.manifest.children.system.x86_64-linux.children.terranix.infra.ecosystems.terranix
        == {
          from = "ecosystemSrc";
          source = "terranix";
        };

    # The terranix integration reads the terranix source tree alone and
    # does not evaluate the terranix flake, so the nixpkgs and the other
    # inputs that flake pins take no part in a terranix configuration. A
    # source whose flake outputs and inputs throw when read gives the
    # same `config.tf.json` file as the terranix flake.
    terranixReadsTheSourceTreeAlone =
      let
        module = {
          config.terraform.required_version = ">= 1.0";
        };
        fileFrom =
          ecosystemSrc:
          hiveLib.caisson.terranix.mkTopConfiguration {
            inherit ecosystemSrc;
            configModule = module;
          };
        tree =
          dependencies:
          {
            inherit (dependencies.terranix) outPath;
          }
          // builtins.mapAttrs (name: _: throw "the terranix flake's `${name}` was read") {
            inputs = null;
            outputs = null;
            lib = null;
          };
      in
      (fileFrom tree).drvPath == (fileFrom (dependencies: dependencies.terranix)).drvPath;

    # A system-manager configuration that is a top configuration is its system, built
    # for the system it is evaluated for, and its modules get the composed
    # library. It runs on the package set caisson selects, the set named
    # `default`, and its userborn is built on that set. A configuration
    # that sets `nixpkgs.overlays`, which that set leaves without effect,
    # is refused. Declared under a structural top configuration under the name
    # `default`, it is published as `systemConfigs.default`, which
    # `system-manager switch --flake` reads when no name is given.
    systemManagerConfigEvaluatesEndToEnd =
      let
        module =
          { lib, ... }:
          {
            config.system-manager.allowAnyDistro = true;
            config.environment.etc.composed.text = builtins.toJSON (lib ? caisson-core);
          };
        system = hiveLib.caisson.system-manager.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.system-manager;
          configModule = module;
        };
        withOverlay = hiveLib.caisson.system-manager.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.system-manager;
          configModule = {
            imports = [ module ];
            nixpkgs.overlays = [ (_final: _prev: { }) ];
          };
        };
        runsOn = system.config.nixpkgs.pkgs;
        userborn =
          (import "${inputs.system-manager.inputs.userborn}/nix/packages" { inherit pkgs; }).userborn;
        published = hiveLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.system-manager.default = lib.caisson.system-manager.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.system-manager;
                configModule = module;
              };
            };
        };
      in
      builtins.isString system.drvPath
      && (
        let
          platform = system.config.nixpkgs.hostPlatform;
        in
        (if builtins.isString platform then platform else platform.system) == "x86_64-linux"
      )
      && system.config.environment.etc.composed.text == "true"
      # The pins make the nixpkgs of system-manager follow the nixpkgs
      # of this suite, so a set system-manager built itself would have
      # the same path and packages. Only the set the composition
      # declares has the probe.
      && (runsOn.pinnedWorldProbe or null) == "the set the composition declares"
      && system.config.services.userborn.package.drvPath == userborn.drvPath
      && !(builtins.tryEval withOverlay.drvPath).success
      && published.systemConfigs.default.drvPath == system.drvPath
      # The configuration records the system-manager it selects, and the
      # module collection it reads NixOS modules from.
      &&
        published.caisson.manifest.children.system.x86_64-linux.children.system-manager.default.ecosystems
        == {
          nixpkgs-lib = {
            from = "defaultEcosystemSrc";
            source = "nixpkgs";
          };
          system-manager = {
            from = "ecosystemSrc";
            source = "system-manager";
          };
          nixos = {
            from = "defaultEcosystemSrc";
            source = "nixpkgs";
          };
        };

    # Where NixOS' userborn.nix reads the ID ranges of normal users and
    # groups from `security.loginDefs.settings`, which NixOS declares in
    # programs/shadow.nix and system-manager does not import, a
    # system-manager configuration declares those four settings with
    # NixOS' defaults, a configuration can set them, and its system
    # builds. Where NixOS' userborn.nix does not read them, the
    # configuration declares them exactly when system-manager's
    # ignored-options file mentions `loginDefs` or imports NixOS'
    # programs/shadow.nix.
    systemManagerDeclaresTheLoginDefsUserbornReads =
      let
        configurationWith =
          extra:
          hiveLib.caisson.system-manager.mkTopConfiguration {
            ecosystemSrc = dependencies: dependencies.system-manager;
            configModule = {
              imports = [ extra ];
              system-manager.allowAnyDistro = true;
            };
          };
        system = configurationWith { };
        userbornReads = pkgs.lib.hasInfix "security.loginDefs" (
          builtins.readFile "${inputs.nixpkgs}/nixos/modules/services/system/userborn.nix"
        );
        declared = system.options ? security.loginDefs.settings;
        smIgnoredOptionsText = builtins.readFile "${inputs.system-manager}/nix/modules/upstream/nixpkgs/default.nix";
      in
      if userbornReads then
        builtins.isString system.drvPath
        &&
          system.config.security.loginDefs.settings == {
            UID_MIN = 1000;
            UID_MAX = 29999;
            GID_MIN = 1000;
            GID_MAX = 29999;
          }
        &&
          (configurationWith { security.loginDefs.settings.UID_MIN = 2000; })
          .config.security.loginDefs.settings.UID_MIN == 2000
      else
        declared == (
          pkgs.lib.hasInfix "loginDefs" smIgnoredOptionsText
          || pkgs.lib.hasInfix "/programs/shadow.nix" smIgnoredOptionsText
        );

    # NixOS' userborn.nix and system-manager's userborn.nix each set
    # `USERBORN_PREVIOUS_CONFIG` for the userborn service, to the path
    # each names `previousConfigPath`. A system-manager configuration
    # evaluates with the path system-manager names, whether or not the
    # two paths agree, and its system builds.
    systemManagerKeepsItsUserbornPreviousConfigPath =
      let
        system = hiveLib.caisson.system-manager.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.system-manager;
          configModule.system-manager.allowAnyDistro = true;
        };
        found = builtins.filter builtins.isList (
          builtins.split "previousConfigPath = \"([^\"]*)\";" (
            builtins.readFile "${inputs.system-manager}/nix/modules/upstream/nixpkgs/userborn.nix"
          )
        );
      in
      found != [ ]
      && builtins.isString system.drvPath
      &&
        system.config.systemd.services.userborn.environment.USERBORN_PREVIOUS_CONFIG
        == builtins.head (builtins.head found);

    # The `WithEcosystemArgs` variants take the evaluator's arguments in
    # `ecosystemArgs`, applied last.
    ecosystemArgsVariantsPassTheirArgumentsToTheEvaluator =
      let
        minimal = (
          hiveLib.caisson.integrations.topValue (
            hiveLib.caisson-core.finalizeTop (
              hiveLib.caisson.nixos-minimal.mkConfigurationWithEcosystemArgs {
                ecosystemSrc = dependencies: dependencies.nixpkgs;
                configModule =
                  { lib, ... }:
                  {
                    options.probe = lib.mkOption { type = lib.types.raw; };
                    config.probe = "minimal";
                  };
                ecosystemArgs.prefix = [ "probe-prefix" ];
              }
            )
          )
        );
        terraform = hiveLib.caisson.integrations.topValue (
          hiveLib.caisson-core.finalizeTop (
            hiveLib.caisson.terranix.mkConfigurationWithEcosystemArgs {
              ecosystemSrc = dependencies: dependencies.terranix;
              configModule = {
                config.terraform.required_version = ">= 1.0";
              };
              ecosystemArgs.strip_nulls = false;
            }
          )
        );
        homeManagerConfiguration = hiveLib.caisson.integrations.topValue (
          hiveLib.caisson-core.finalizeTop (
            hiveLib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
              ecosystemSrc = dependencies: dependencies.home-manager;
              configModule = {
                home.username = "probe";
                home.homeDirectory = "/home/probe";
                home.stateVersion = "24.05";
              };
              ecosystemArgs.check = false;
            }
          )
        );
      in
      minimal.config.probe == "minimal"
      && builtins.isString terraform.drvPath
      && builtins.isString homeManagerConfiguration.activationPackage.drvPath;

    # The manifest of each evaluation result records the arguments its
    # configuration handed to the evaluator as it gave them: the names
    # of the attributes of `ecosystemArgs`, and the file and line
    # number where the configuration gave them. This
    # holds for the `WithEcosystemArgs` variant of each integration
    # here, on its real evaluator.
    evaluatorArgsRecordWhatEachVariantGave =
      let
        recordOf =
          configuration:
          builtins.mapAttrs (_: entry: {
            inherit (entry) names;
            inherit (entry.position) file;
            numbered = builtins.isInt entry.position.line;
          }) (hiveLib.caisson-core.finalizeTop configuration).x86_64-linux.evaluatorArgs;
        given = names: {
          inherit names;
          file = "tests/pinned-world/default.nix";
          numbered = true;
        };
      in
      recordOf (
        hiveLib.caisson.nixos-minimal.mkConfigurationWithEcosystemArgs {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule = { };
          ecosystemArgs.prefix = [ "probe-prefix" ];
        }
      ) == {
        ecosystemArgs = given [ "prefix" ];
      }
      &&
        recordOf (
          hiveLib.caisson.terranix.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.terranix;
            configModule = { };
            ecosystemArgs.strip_nulls = false;
          }
        ) == {
          ecosystemArgs = given [ "strip_nulls" ];
        }
      &&
        recordOf (
          hiveLib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.home-manager;
            configModule = { };
            ecosystemArgs = {
              check = false;
              extraSpecialArgs.probe = "given";
            };
          }
        ) == {
          ecosystemArgs = given [
            "check"
            "extraSpecialArgs"
          ];
        };

    # An `ecosystemArgs` that replaces the module list of the evaluator
    # replaces the modules of the composition in the history of the
    # evaluation result: its `declaration` events are those of the
    # modules the evaluator received. Each list holds the framework
    # module of the class, which declares the options under `caisson`,
    # and an inline module. An evaluator that adds the module list of
    # its ecosystem records that list as the event of the ecosystem.
    ecosystemArgsModulesAreRecordedAsGiven =
      let
        keysOf =
          lib: system: configuration:
          builtins.map (event: event.key) (
            builtins.filter (event: event.operation == "declaration") (
              lib.caisson-core.finalizeTop configuration
            ).${system}.history
          );
        replacementOf = lib: class: [
          lib.caisson.modules.${class}."caisson/core"
          { }
        ];
        darwin = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
      in
      keysOf hiveLib "x86_64-linux" (
        hiveLib.caisson.nixos.mkConfigurationWithEcosystemArgs {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule = { };
          ecosystemArgs.modules = replacementOf hiveLib "nixos";
        }
      ) == [
        "nixos"
        "modules.nixos.caisson/core"
        "inline/2"
      ]
      &&
        keysOf darwin.lib darwin.system (
          darwin.lib.caisson.nix-darwin.mkConfigurationWithEcosystemArgs {
            configModule = { };
            ecosystemArgs.modules = replacementOf darwin.lib "darwin";
          }
        ) == [
          "modules.darwin.caisson/core"
          "inline/1"
          "nix-darwin"
        ]
      &&
        keysOf hiveLib "x86_64-linux" (
          hiveLib.caisson.system-manager.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.system-manager;
            configModule = { };
            ecosystemArgs.modules = replacementOf hiveLib "systemManager";
          }
        ) == [
          "system-manager"
          "modules.systemManager.caisson/core"
          "inline/2"
        ]
      &&
        keysOf hiveLib "x86_64-linux" (
          hiveLib.caisson.hjem.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.hjem;
            configModule = { };
            ecosystemArgs.modules = replacementOf hiveLib "hjem";
          }
        ) == [
          "modules.hjem.caisson/core"
          "inline/1"
        ]
      &&
        keysOf hiveLib "x86_64-linux" (
          hiveLib.caisson.home-manager.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.home-manager;
            configModule = { };
            ecosystemArgs.configuration.imports = replacementOf hiveLib "homeManager";
          }
        ) == [
          "inline/0"
          "home-manager"
        ]
      &&
        keysOf hiveLib "x86_64-linux" (
          hiveLib.caisson.nixvim.mkConfigurationWithEcosystemArgs {
            ecosystemSrc = dependencies: dependencies.nixvim;
            configModule = { };
            ecosystemArgs.modules = replacementOf hiveLib "nixvim";
          }
        ) == [
          "modules.nixvim.caisson/core"
          "inline/1"
        ];

    registeredModulesReachAdapters =
      let
        registeringLib = core.mkLib (
          declaresPkgs
          // {
            dependencies = { inherit (inputs) nixpkgs-lib nixpkgs; };
            projects = _dependencies: { caisson = inputs.caisson; };
            modules = lib: {
              nixos.pinned-world-probe = lib.caisson-core.mkModule "nixos" (
                { ... }:
                { lib, ... }:
                {
                  options.compatProbe = lib.mkOption {
                    type = lib.types.bool;
                    default = true;
                  };
                }
              );
            };
          }
        );
        system = registeringLib.caisson.nixos-minimal.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule =
            { lib, ... }:
            {
              options.nixpkgs.pkgs = lib.mkOption { type = lib.types.raw; };
            };
          # Selected by name: the default default is the entries named
          # `default`, and this entry is not.
          moduleImports = lib: [ lib.caisson.modules.nixos.pinned-world-probe ];
        };
      in
      system.config.compatProbe;

    manifestTravelsWithMkLibCompositions =
      let
        composedWithMkLib = core.mkLib {
          dependencies = { inherit (inputs) nixpkgs-lib; };
          projects = _dependencies: { caisson = inputs.caisson; };
        };
        manifest = composedWithMkLib.caisson-core.libManifest;
      in
      includesAll [
        "configs"
        "defaultEcosystemSrc"
        "libOverlays"
        "modules"
        "projects"
        "dependencies"
        "root"
        "systems"
        "type"
      ] (builtins.attrNames manifest)
      && !(manifest ? name)
      && manifest.systems == null
      && composedWithMkLib.caisson-core.pkgsManifest == null
      && composedWithMkLib.caisson-core.evalManifest == null
      && includesAll (coreNames ++ [ "caisson/flake-parts" ]) (builtins.attrNames manifest.libOverlays)
      # The library of nixpkgs came in through the entry flake-parts
      # imports, from the source this composition declares.
      && composedWithMkLib ? evalModules
      && composedWithMkLib.caisson.flake-parts ? mkConfiguration;

    # A flake that takes caisson as a project composes each overlay of
    # caisson once. An integration imports the builder, the `framework`
    # entry and the nixpkgs library under the keys they have in
    # caisson. When caisson is consumed, those keys become
    # `caisson/<name>`, so each import resolves to the entry the
    # consumer registers under `caisson/<name>` and nothing is composed
    # under the bare key.
    integrationsComposeOnceInAConsumer =
      let
        keys = builtins.map (entry: entry.key) hiveLib.caisson-core.libManifest.entries;
        once = name: builtins.elem "caisson/${name}" keys && !(builtins.elem name keys);
      in
      once "integrations" && once "framework" && once "nixpkgs-lib" && once "nixos";

    # A flake declares its platforms on mkLib, and the flake-parts
    # integration reads them from the manifest, so a flake module that
    # names no `systems` still enumerates them.
    systemsDeclaredOnMkLibArePassedToFlakeParts =
      let
        composedWithSystems = core.mkLib {
          dependencies = { inherit (inputs) nixpkgs-lib flake-parts; };
          systems = [
            "x86_64-linux"
            "aarch64-linux"
          ];
          projects = _dependencies: { caisson = inputs.caisson; };
        };
        outputs = composedWithSystems.caisson.flake-parts.mkTopConfiguration {
          configModule = {
            perSystem =
              { system, ... }:
              {
                legacyPackages.probeSystem = system;
              };
          };
        };
      in
      builtins.attrNames outputs.legacyPackages == [
        "aarch64-linux"
        "x86_64-linux"
      ]
      && outputs.legacyPackages.x86_64-linux.probeSystem == "x86_64-linux";

    projectConsumptionComposesCaissonWhole =
      let
        composedFromProject = core.mkLib (
          declaresPkgs
          // {
            dependencies = { inherit (inputs) nixpkgs-lib nixpkgs; };
            projects = _dependencies: {
              caisson = inputs.caisson;
            };
          }
        );
        system = composedFromProject.caisson.nixos-minimal.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.nixpkgs;
          configModule =
            { pkgs, lib, ... }:
            {
              options.probe = lib.mkOption { type = lib.types.raw; };
              config.probe = pkgs ? hello;
            };
        };
      in
      composedFromProject.caisson.flake-parts ? mkConfiguration
      && composedFromProject.caisson-core.libManifest.modules.flake ? "caisson/default"
      && system.config.probe;

    # The ecosystem sources a flake declares on mkLib are used by the
    # nixos-minimal adapter with no `ecosystemSrc` passed to its
    # configuration: the
    # package set from `nixpkgs`, the library from `nixpkgs-lib` and
    # the NixOS module collection from `nixos`, each key declared
    # separately, all three pointing at the same nixpkgs pin.
    declaredEcosystemIsUsedByAdapters =
      let
        composedWithDeclaration = core.mkLib (
          declaresPkgs
          // {
            dependencies = {
              pinned-nixpkgs = inputs.nixpkgs;
            };
            defaultEcosystemSrc = dependencies: {
              nixpkgs = dependencies.pinned-nixpkgs;
              nixpkgs-lib = dependencies.pinned-nixpkgs;
              nixos = dependencies.pinned-nixpkgs;
            };
            projects = _dependencies: { caisson = inputs.caisson; };
          }
        );
        system = composedWithDeclaration.caisson.nixos-minimal.mkTopConfiguration {
          configModule =
            { lib, pkgs, ... }:
            {
              options.probePkgs = lib.mkOption { type = lib.types.raw; };
              config.probePkgs = pkgs;
            };
        };
        # The manifest of the evaluation result of such a configuration,
        # for its system.
        resultManifest =
          (composedWithDeclaration.caisson-core.finalizeTop (
            composedWithDeclaration.caisson.nixos-minimal.mkConfiguration { configModule = { }; }
          )).x86_64-linux;
        declared = {
          from = "defaultEcosystemSrc";
          source = "pinned-nixpkgs";
        };
      in
      system.config.probePkgs ? hello
      # The evaluation result records the library and the module
      # collection the configuration took from the declaration.
      &&
        resultManifest.ecosystems == {
          nixpkgs-lib = declared;
          nixos = declared;
        };

    # `lib.caisson.mkPackages` lists the directories of a packages
    # directory and parses each name as an attribute path, a quoted segment
    # included, and leaves out a file beside them.
    # `lib.caisson.mkShardedPackages` lists the directories one level
    # down, a package under the wrong shard included under its name.
    # Each entry records the name of the project of the library. A
    # directory that does not exist holds no packages.
    packagesReadersReadTheLayout =
      let
        flat = packagesLib.caisson.mkPackages (packagesProjectPath + "/packages");
        sharded = packagesLib.caisson.mkShardedPackages ./packages/sharded;
      in
      builtins.map (entry: packagesLib.showAttrPath entry.attrPath) flat == [
        ''"1password"''
        "haskellPackages.probeHs"
        "hello"
        "kdePackages.kate"
        "kdePackages.libProbe"
        "kdePackages.qtProbe"
        "libProbe"
        "probeNonScope.direct"
        "probeNonScope.packages.probeSet.atSet"
        "probeOuter.atOuter"
        "probeOuter.probeInner.atInner"
        ''probeTools."probe.js"''
        "qtbase"
        "topside"
        "user"
      ]
      && builtins.all (entry: entry.project == "topside") (flat ++ sharded)
      &&
        builtins.map (entry: packagesLib.showAttrPath entry.attrPath) sharded == [
          "hello"
          "kdePackages.qtTopside"
          "topside"
        ]
      && packagesLib.caisson.mkPackages ./packages/absent == [ ]
      && packagesLib.caisson.mkShardedPackages ./packages/absent == [ ];

    # The lookup at depth 1: a package of the subscope of `kdePackages`
    # gets a member of the subscope before the member of `kdePackages`
    # of that name, a member of `kdePackages` before the root package
    # of that name, and a root package before the attribute of the set
    # of that name.
    packagesLookupAtDepthOne =
      let
        probe = packagesSet.topside.kdePackages.topside-kdePackages.qtProbe;
      in
      probe.kate.projectKate or false
      && probe.qtbase.drvPath == packagesSet.kdePackages.qtbase.drvPath
      && probe.topside.drvPath == packagesSet.topside.topside.drvPath
      && probe.hello.projectHello or false;

    # The lookup at depth 2, in a `makeScope` scope inside a `makeScope`
    # scope: the inner scope's members, the project's package at the
    # outer path, the outer scope's members, then the root packages. A
    # member of the inner scope wins over the member of the outer
    # scope of the same name.
    packagesLookupAtDepthTwo =
      let
        atInner = packagesSet.topside.probeOuter.probeInner.topside-probeInner.atInner;
      in
      atInner.innerMember == "inner"
      && atInner.outerMember == "outer"
      && atInner.shared == "inner"
      && atInner.atOuter.drvPath == packagesSet.topside.probeOuter.topside-probeOuter.atOuter.drvPath
      && atInner.topside.drvPath == packagesSet.topside.topside.drvPath
      # The scopes keep their members, and the inner scope is the node
      # of the inner path.
      && packagesSet.topside.probeOuter.outerMember == "outer"
      && packagesSet.topside.probeOuter.probeInner.innerMember == "inner"
      && packagesSet.topside.probeOuter.probeInner ? topside-probeInner;

    # Segments that are not scopes add no subscope and no lookup layer:
    # `probeNonScope` and `probeNonScope.packages` are nested through,
    # their other attributes kept, and the package beneath them looks
    # up the scope it is in and then the root packages. A package
    # directly under a set that is not a scope, or under a segment the
    # set lacks, gets a fresh subscope.
    packagesNonScopeSegments =
      let
        node = packagesSet.topside.probeNonScope;
        atSet = node.packages.probeSet.topside-probeSet.atSet;
      in
      atSet.setMember == "set"
      && atSet.topside.drvPath == packagesSet.topside.topside.drvPath
      && node.untouched == "kept"
      && !(node.packages ? topside-packages)
      && node.topside-probeNonScope.direct.topside.drvPath == packagesSet.topside.topside.drvPath
      &&
        packagesSet.topside.probeTools.topside-probeTools."probe.js".topside.drvPath
        == packagesSet.topside.topside.drvPath;

    # A root package shadows the attribute of the set of its name for
    # the project's packages, and for nothing of nixpkgs: `pkgs.hello`
    # and the packages of nixpkgs keep their derivations.
    packagesShadowANixpkgsName =
      packagesSet.topside.user.hello.projectHello or false
      && packagesSet.hello.pname == "hello"
      && !(packagesSet.hello ? projectHello)
      && packagesSet.topside.hello.projectHello;

    # `topside` the package inside the `topside` scope: a package that
    # asks for `topside` gets the package, not the scope.
    packagesProjectNamedPackage =
      packagesSet.topside.topside.name == "topside"
      && packagesSet.topside.user.topside.drvPath == packagesSet.topside.topside.drvPath
      && packagesSet.topside.user.topside ? outPath;

    # A package of nixpkgs in the node of `kdePackages` has the
    # derivation it has in `kdePackages`, a member the subscope
    # shadows included.
    packagesKeepNixpkgsDerivations =
      builtins.all
        (name: packagesSet.topside.kdePackages.${name}.drvPath == packagesSet.kdePackages.${name}.drvPath)
        [
          "kate"
          "qtbase"
          "dolphin"
        ];

    # In `haskellPackages`, a set with `extend` and no `overrideScope`,
    # the subscope is added through `extend`, and a Haskell package
    # written as nixpkgs writes them evaluates in it, with `zlib` the
    # Haskell library of the set. The Haskell packages of nixpkgs keep
    # their derivations. The check `packages-haskell-subscope` builds
    # the package.
    packagesHaskellSubscope =
      let
        node = packagesSet.topside.haskellPackages;
        probe = node.topside-haskellPackages.probeHs;
      in
      !(packagesSet.haskellPackages ? overrideScope)
      && builtins.isString probe.drvPath
      && builtins.elem packagesSet.haskellPackages.zlib (
        probe.getCabalDeps.executableHaskellDepends or [ ]
      )
      && builtins.all (name: node.${name}.drvPath == packagesSet.haskellPackages.${name}.drvPath) [
        "aeson"
        "zlib"
        "lens"
      ];

    # A package file uses the library of its project through
    # `closure-lib`, at the root and in a subscope, in the project's
    # package set and under the exported overlay applied to a plain
    # nixpkgs. `closure-lib` is no argument of `.override`, and `lib`
    # is the `lib` of the package set.
    packagesClosureLib =
      let
        plain = pkgs.extend packagesTop.overlays.default;
        probes = set: [
          set.topside.libProbe
          set.topside.kdePackages.topside-kdePackages.libProbe
        ];
      in
      builtins.all (probe: probe.crates == [ "probe" ]) (probes packagesSet ++ probes plain)
      && builtins.all (probe: !probe.libHasCaisson) (probes plain)
      && builtins.all (
        probe:
        pkgs.lib.functionArgs probe.override == {
          lib = false;
          writeText = false;
        }
      ) (probes plain)
      && !(pkgs ? topside);

    # The flake's `packages` output is flat, keyed by the attribute path
    # as its directory name writes it, and holds the derivations of the
    # package set; the packages join the registry as the package
    # overlay `default`. A root package whose name is no Nix identifier
    # keeps its name unquoted, in the output and in its check.
    packagesFlatOutput =
      let
        packages = packagesTop.packages.x86_64-linux;
      in
      builtins.attrNames packages == [
        "1password"
        "haskellPackages.probeHs"
        "hello"
        "kdePackages.kate"
        "kdePackages.libProbe"
        "kdePackages.qtProbe"
        "libProbe"
        "probeNonScope.direct"
        "probeNonScope.packages.probeSet.atSet"
        "probeOuter.atOuter"
        "probeOuter.probeInner.atInner"
        ''probeTools."probe.js"''
        "qtbase"
        "topside"
        "user"
      ]
      &&
        packages."kdePackages.qtProbe".drvPath
        == packagesSet.topside.kdePackages.topside-kdePackages.qtProbe.drvPath
      && packages.topside.drvPath == packagesSet.topside.topside.drvPath
      && packages."1password".drvPath == packagesSet.topside."1password".drvPath
      && packagesTop.checks.x86_64-linux ? "1password-package"
      && packagesLib.caisson-core.libManifest.pkgOverlays ? default;

    # The entries of `mkRawPackages` are placed and looked up as the
    # entries of a packages directory are: at the root, under a nixpkgs
    # scope, in a scope inside a scope, and in a scope of the project
    # alone at two depths, each package getting the members of its
    # scopes and the root packages.
    packagesRawEntriesPlaced =
      let
        set = rawPackagesSet;
        foo = set.rawprobe.rawprobe-root.foo;
        qtRaw = set.rawprobe.kdePackages.rawprobe-kdePackages.qtRaw;
        atInner = set.rawprobe.probeOuter.probeInner.rawprobe-probeInner.atInner;
        deep = set.rawprobe.rawOnly.rawprobe-rawOnly.deep;
        leaf = set.rawprobe.rawOnly.deeper.rawprobe-deeper.leaf;
      in
      foo.name == "foo"
      && set.rawprobe.solo.drvPath == set.rawprobe.rawprobe-root.solo.drvPath
      && qtRaw.qtbase.drvPath == set.kdePackages.qtbase.drvPath
      && qtRaw.foo.drvPath == foo.drvPath
      && atInner.innerMember == "inner"
      && atInner.outerMember == "outer"
      && atInner.foo.drvPath == foo.drvPath
      && deep.foo.drvPath == foo.drvPath
      && leaf.deep.drvPath == deep.drvPath
      && leaf.foo.drvPath == foo.drvPath;

    # A root package `foo` beside the scope path `foo.bar`: the scope
    # takes `pkgs.rawprobe.foo`, the package stays
    # `pkgs.rawprobe.rawprobe-root.foo`, and `foo.bar` gets the package
    # as `foo`. The `packages` output holds both as derivations, under
    # `foo` and `"foo.bar"`.
    packagesRootBesideScope =
      let
        set = rawPackagesSet;
        packages =
          (rawPackagesLib.caisson.flake-parts.mkTopConfiguration { configModule = { }; })
          .packages.x86_64-linux;
      in
      set.rawprobe.foo ? rawprobe-foo
      && !(pkgs.lib.isDerivation set.rawprobe.foo)
      && set.rawprobe.rawprobe-root.foo.name == "foo"
      && set.rawprobe.foo.rawprobe-foo.bar.foo.drvPath == set.rawprobe.rawprobe-root.foo.drvPath
      && packages.foo.drvPath == set.rawprobe.rawprobe-root.foo.drvPath
      && packages."foo.bar".drvPath == set.rawprobe.foo.rawprobe-foo.bar.drvPath
      && builtins.all pkgs.lib.isDerivation (builtins.attrValues packages);

    # The `packages` output holds what the selected set holds in
    # `pkgs.rawprobe` and its subscopes: the packages of the entries,
    # a package an overlay adds to `pkgs.rawprobe`, and one an overlay
    # adds to `rawprobe-root`, and no member of a nixpkgs scope or
    # function of a scope. A flake that runs on the set `bare`, which
    # holds no packages of the entries, has the one the `core` overlay
    # adds, and a system that no package config builds a set for has
    # none.
    packagesOutputFromTheSet =
      let
        topWith =
          args:
          rawPackagesLib.caisson.flake-parts.mkTopConfiguration (
            {
              configModule = {
                systems = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
              };
            }
            // args
          );
        packages = (topWith { }).packages;
        bare = (topWith { defaultPkgs = pkgSets: pkgSets.bare; }).packages;
      in
      builtins.attrNames packages.x86_64-linux == [
        "foo"
        "foo.bar"
        "handWritten"
        "kdePackages.qtRaw"
        "lateAdded"
        "probeOuter.probeInner.atInner"
        "rawOnly.deep"
        "rawOnly.deeper.leaf"
        "solo"
      ]
      && packages.x86_64-linux.handWritten.name == "hand-written"
      && packages.x86_64-linux.lateAdded.name == "late"
      && (packages.aarch64-linux or { }) == { }
      && builtins.attrNames bare.x86_64-linux == [ "handWritten" ];

    # A `sourceDirs` entry is a path, so `lib.fileset.toSource` takes it
    # as `root` and narrows it to some of its files.
    sourceDirsNarrowWithFileset =
      let
        crate = packagesLib.caisson.sourceDirs.crates.probe;
        narrowed = pkgs.lib.fileset.toSource {
          root = crate;
          fileset = crate + "/README";
        };
      in
      builtins.isPath crate && builtins.readDir narrowed.outPath == { README = "regular"; };

    # A composition with packages registers their overlay as the
    # package overlay `default`. A `default` the call registers wins
    # over that overlay, a composition without packages
    # registers none, and a `conventions` without a `packages` field
    # gives no packages.
    packagesDefaultEntry =
      let
        root = {
          outPath = packagesProjectPath;
          path = packagesProjectPath;
          dirty = false;
        };
        libWith = args: inputs.caisson.lib.caisson.mkLib (conventionsLibArgs // { inherit root; } // args);
        mine = libWith {
          pkgOverlays = lib: {
            default = lib.caisson.mkPkgOverlay (_: {
              overlay = _final: _prev: { pinnedWorldMine = true; };
            });
          };
        };
        withoutPackages = libWith { packages = _lib: [ ]; };
        olderConventions = libWith {
          conventions = path: { pkgOverlays = lib: lib.caisson.mkPkgOverlays (path + "/pkg-overlays"); };
        };
        setOf = lib: lib.caisson.nixpkgs.pkgSets.default.children.nixpkgs.x86_64-linux.value;
      in
      packagesLib.caisson-core.libManifest.pkgOverlays ? default
      && packagesSet.topside ? topside
      && (setOf mine).pinnedWorldMine
      && (setOf mine).conventions == { }
      # The set of `mine` places no packages, so its `packages`
      # output is empty.
      &&
        (mine.caisson.flake-parts.mkTopConfiguration { configModule = { }; }).packages.x86_64-linux == { }
      && !(withoutPackages.caisson-core.libManifest.pkgOverlays ? default)
      && withoutPackages.caisson-core.libManifest.pkgOverlays ? core
      && olderConventions.caisson-core.libManifest.packages == [ ]
      && !(olderConventions.caisson-core.libManifest.pkgOverlays ? default)
      &&
        (olderConventions.caisson.flake-parts.mkTopConfiguration { configModule = { }; })
        .packages.x86_64-linux == { };

    nixpkgsHelpersWorkOnRealPkgs =
      let
        cn = composed.lib.caisson.nixpkgs;
        scoped = cn.mkScope pkgs (callPackage: {
          probe = callPackage ({ hello }: hello) { };
        });
        withPolyfill = pkgs.extend (
          (cn.mkPolyfillOverlay (final: prev: { polyfillProbe = prev.hello; })) "unused"
        );
      in
      scoped.probe.pname == "hello" && withPolyfill.polyfillProbe.pname == "hello";

    # The structural integration: a top configuration over the empty class returns
    # the selected registries with the manifest beside them, and the
    # same selectors under flake-parts export the same registries.
    structuralTopMatchesFlakeParts =
      let
        composedWithBoth = core.mkLib {
          dependencies = { inherit (inputs) nixpkgs-lib flake-parts; };
          systems = [ "x86_64-linux" ];
          projects = _dependencies: { caisson = inputs.caisson; };
        };
        selectors = {
          caisson.libOverlays.exported = overlays: { inherit (overlays) "caisson/structural"; };
        };
        top = composedWithBoth.caisson.structural.mkTopConfiguration {
          configModule = selectors;
        };
        flake = composedWithBoth.caisson.flake-parts.mkTopConfiguration {
          configModule = selectors;
        };
        # The same flake, with flake-parts selected by the configuration.
        selecting = composedWithBoth.caisson.flake-parts.mkTopConfiguration {
          ecosystemSrc = dependencies: dependencies.flake-parts;
          configModule = selectors;
        };
      in
      builtins.attrNames top.libOverlays == [ "caisson/structural" ]
      && top.caisson.manifest ? modules
      # The `lib` output of the flake is the composed library, and the
      # manifest in it holds what the flake exports.
      && flake.lib ? caisson
      &&
        builtins.attrNames flake.lib.caisson-core.evalManifest.outputs.exports.libOverlays
        == [ "caisson/structural" ]
      # The flake records the flake-parts it pins under that name.
      &&
        flake.caisson.manifest.ecosystems.flake-parts == {
          from = "dependencies";
          source = "flake-parts";
        }
      # A flake that selects flake-parts runs on it and records the
      # selection.
      &&
        builtins.attrNames selecting.lib.caisson-core.evalManifest.outputs.exports.libOverlays
        == [ "caisson/structural" ]
      &&
        selecting.caisson.manifest.ecosystems.flake-parts == {
          from = "ecosystemSrc";
          source = "flake-parts";
        };

    # The modules that caisson exports work only inside a configuration
    # that caisson evaluates. caisson publishes none of them in its
    # `modules` flake output. The output holds the empty `default`
    # entry of the `flake` class and nothing else. The modules are in
    # the manifest of caisson, where a flake that lists caisson in
    # `projects` reads them.
    caissonPublishesItsModulesInTheManifestOnly =
      let
        exported = inputs.caisson.lib.caisson-core.evalManifest.outputs.exports.modules;
      in
      builtins.mapAttrs (_class: builtins.attrNames) inputs.caisson.modules == {
        flake = [ "default" ];
      }
      # The lib overlays and package overlays that caisson exports are
      # entries in the shape caisson registers. They are in the
      # manifest and have no flake output.
      && !(inputs.caisson ? libOverlays)
      && !(inputs.caisson ? pkgOverlays)
      && inputs.caisson.lib.caisson-core.evalManifest.outputs.exports.libOverlays ? flake-parts
      && exported.nixos ? default
      && exported.generic ? home-manager-activation
      && exported.homeManager ? nixos-parent
      && exported.flake ? nixpkgs;

    # A structural top configuration gathers the checks of the configurations nested
    # in it under `checks.<system>` of its outputs and returns them as its
    # `checks`, for each system its configuration is evaluated for: the
    # checks of `arm`, which `lab` evaluates for aarch64-linux, are
    # under `checks.aarch64-linux` alone. A check is named as a
    # configuration is in an output keyed by system, from the checks
    # of every system together: the checks `smoke` and `toplevel` of
    # `nas-1` and `arm` gain the segment where their paths fork,
    # `nas-1` and `lab`, and the checks of `nas-1` have those names
    # under both systems, although `arm` is gathered under
    # aarch64-linux alone. `boots` is alone and keeps its name. A check
    # turned off is not gathered. `lab` declares no check, so it declares
    # the check `evaluation` for each system in force where it is
    # declared: for aarch64-linux, the system it evaluates its children
    # for, and for x86_64-linux, where its `perSystem` is not evaluated.
    checksGatheredUnderElidedNames =
      let
        names = builtins.mapAttrs (_: builtins.attrNames) checksTop.checks;
        drvPaths = builtins.mapAttrs (_: builtins.mapAttrs (_: check: check.drvPath));
      in
      names == {
        aarch64-linux = [
          "boots"
          "evaluation"
          "lab/smoke"
          "lab/toplevel"
          "nas-1/smoke"
          "nas-1/toplevel"
          "registries"
        ];
        x86_64-linux = [
          "boots"
          "evaluation"
          "nas-1/smoke"
          "nas-1/toplevel"
          "registries"
        ];
      }
      && drvPaths checksTop.checks == drvPaths checksTop.caisson.manifest.outputs.checks
      && checksTop.checks.x86_64-linux."nas-1/smoke".drvPath == (checkMarker "nas-1-smoke").drvPath
      && checksTop.checks.aarch64-linux."lab/smoke".drvPath == (checkMarker "arm-smoke").drvPath;

    # A structural configuration declares its checks under `perSystem`,
    # which is evaluated once for each system its children are evaluated
    # for, with `system`, `pkgs` and `pkgSets` among its module
    # arguments. The structural top configuration evaluates its children for both
    # systems of the composition, and the structural configuration `lab`
    # evaluates its children for aarch64-linux. A NixOS configuration
    # has an evaluation result for each system it is evaluated for, and
    # each evaluation result declares the check for its system: `nas-1`
    # for both systems, `arm`, inside `lab`, for aarch64-linux. `lab`
    # declares the check `evaluation` for x86_64-linux, where its
    # `perSystem` is not evaluated.
    checksDeclaredForEachSystem =
      let
        smoke =
          name:
          { system, pkgSets, ... }:
          {
            caisson.checks.${name} = {
              derivation =
                pkgs.runCommand "${name}-${system}-${builtins.concatStringsSep "," (builtins.attrNames pkgSets)}"
                  { }
                  "touch $out";
              category = "eval";
            };
          };
        top = checksLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              perSystem = smoke "top";
              caisson.children.structural.lab = lib.caisson.structural.mkConfiguration {
                moduleImports = _lib: [ ];
                configModule =
                  { lib, ... }:
                  {
                    caisson.forChildren.systems = [ "aarch64-linux" ];
                    perSystem = smoke "wide";
                    caisson.children.nixos.arm = checksNixosConfiguration lib {
                      caisson.checks.smoke = {
                        derivation = checkMarker "arm-smoke";
                        category = "eval";
                      };
                    };
                  };
              };
              caisson.children.nixos.nas-1 = checksNixosConfiguration lib (
                { pkgs, ... }:
                {
                  caisson.checks.smoke = {
                    derivation = pkgs.runCommand "nas-1-smoke" { } "touch $out";
                    category = "eval";
                  };
                }
              );
            };
        };
        nas-1 = system: top.caisson.manifest.children.system.${system}.children.nixos.nas-1;
      in
      builtins.mapAttrs (_: builtins.attrNames) top.checks == {
        aarch64-linux = [
          "lab/smoke"
          "lab/toplevel"
          "nas-1/smoke"
          "nas-1/toplevel"
          "registries"
          "top"
          "wide"
        ];
        x86_64-linux = [
          "evaluation"
          "nas-1/smoke"
          "nas-1/toplevel"
          "registries"
          "top"
        ];
      }
      && top.checks.x86_64-linux.top.name == "top-x86_64-linux-default"
      && top.checks.aarch64-linux.top.name == "top-aarch64-linux-default"
      && top.checks.aarch64-linux.wide.name == "wide-aarch64-linux-default"
      &&
        builtins.attrNames top.caisson.manifest.children.structural.lab.checks == [
          "aarch64-linux"
          "x86_64-linux"
        ]
      &&
        builtins.attrNames top.caisson.manifest.children.structural.lab.checks.x86_64-linux == [
          "evaluation"
        ]
      && builtins.attrNames (nas-1 "aarch64-linux").checks == [ "aarch64-linux" ]
      && builtins.attrNames (nas-1 "x86_64-linux").checks == [ "x86_64-linux" ]
      # The structural configuration has no `caisson.checks` outside
      # `perSystem`.
      && !(top.caisson.manifest.value.options.caisson ? checks);

    # The manifest of a configuration records its checks by system and
    # then name, the check turned off included, with the definition
    # that turned it off.
    checksRecordedOnTheManifest =
      let
        recorded =
          checksTop.caisson.manifest.children.system.x86_64-linux.children.nixos.nas-1.checks.x86_64-linux;
      in
      builtins.attrNames recorded == [
        "boots"
        "off"
        "smoke"
        "toplevel"
      ]
      && recorded.off.enable == false
      && recorded.smoke.enable
      && recorded.smoke.category == "eval"
      && recorded.smoke.description == "the NixOS configuration evaluates"
      && builtins.map (position: position.file) recorded.off.code == [ "tests/pinned-world/default.nix" ]
      && builtins.all (position: builtins.isInt position.line) recorded.off.code;

    # The check record of the top configuration is keyed as the gathered checks are.
    # Each entry says where the check is declared, its category, its
    # description, whether its category is volatile and the system
    # features its derivation demands.
    checkRecordOfTheCaissonTop =
      let
        record = checksTop.caisson.manifest.checkRecord;
        boots = record.x86_64-linux.boots;
      in
      builtins.mapAttrs (_: builtins.attrNames) record
      == builtins.mapAttrs (_: builtins.attrNames) checksTop.checks
      &&
        builtins.removeAttrs boots [ "code" ] == {
          name = "boots";
          system = "x86_64-linux";
          from.check = "boots";
          from.namePath = [
            {
              type = "system";
              name = "x86_64-linux";
            }
            {
              type = "nixos";
              name = "nas-1";
            }
          ];
          category = "hardware";
          description = null;
          volatile = true;
          requiredFeatures = [ "kvm" ];
          top = null;
        }
      && builtins.map (position: position.file) boots.code == [ "tests/pinned-world/default.nix" ]
      &&
        record.aarch64-linux."lab/smoke".from.namePath == [
          {
            type = "structural";
            name = "lab";
          }
          {
            type = "system";
            name = "aarch64-linux";
          }
          {
            type = "nixos";
            name = "arm";
          }
        ]
      && record.aarch64-linux."lab/smoke".from.check == "smoke"
      && record.x86_64-linux."nas-1/smoke".volatile == false
      && record.x86_64-linux."nas-1/smoke".requiredFeatures == [ ];

    # The top configuration records its stages, and the function of a stage selects
    # from the entries of the check record.
    checkStagesRecordedOnTheCaissonTop =
      let
        manifest = checksTop.caisson.manifest;
        stage = manifest.checkStages.quick;
        selected = builtins.mapAttrs (
          _: entries: builtins.attrNames (pkgs.lib.filterAttrs (_: stage.select) entries)
        ) manifest.checkRecord;
      in
      stage.description == "the checks that evaluate"
      && builtins.map (position: position.file) stage.code == [ "tests/pinned-world/default.nix" ]
      &&
        selected == {
          aarch64-linux = [
            "evaluation"
            "lab/smoke"
            "nas-1/smoke"
            "registries"
          ];
          x86_64-linux = [
            "evaluation"
            "nas-1/smoke"
            "registries"
          ];
        };

    # The categories caisson declares and those a configuration declares are
    # recorded on the manifests that declare them. A check whose
    # category nothing declares is refused, and so are checks that
    # would still be published under the same name: the check `smoke`
    # of `nas-1` is `nas-1/smoke`, the name of a check the top configuration
    # declares.
    checksRefusedWhereTheTreeDoesNotHold =
      let
        categories = checksTop.caisson.manifest.checkCategories;
        undeclared = checksTopWith (
          { lib, ... }:
          {
            caisson.children.nixos.other = checksNixosConfiguration lib {
              caisson.checks.smoke = {
                derivation = checkMarker "other-smoke";
                category = "undeclared";
              };
            };
          }
        );
        clashing = checksTopWith {
          perSystem.caisson.checks."nas-1/smoke" = {
            derivation = checkMarker "nas-1-smoke-again";
            category = "eval";
          };
        };
      in
      builtins.attrNames categories == [
        "build"
        "eval"
        "format"
        "hardware"
        "qemu"
        "unit"
        "vm"
      ]
      && categories.hardware.volatile
      && !categories.build.volatile
      && checksFail undeclared.checks
      && checksFail undeclared.caisson.manifest.checkRecord
      && checksFail clashing.checks
      && !checksFail checksTop.checks;

    # `mkVolatileCheck` returns a fixed-output derivation whose output
    # is the file holding `pass`, named for the check and the identity
    # of the build: the system, the builder, its arguments, the full
    # path of the program, and `impureEnvVars`. The same program, given
    # again, keeps the name and the output path. A changed program, a
    # program that is another executable of the same store path, and
    # the same program with other `impureEnvVars` each change them. A
    # derivation with `meta.mainProgram`, as `writeShellApplication`
    # returns, runs the executable `lib.getExe` names, as its
    # `lib.getExe` does, and a derivation without it runs its output.
    # The `drvAttrs` keep the program, so their context names its
    # derivation. A program outside the store is refused.
    volatileCheckNamesItsMarkerForTheBuild =
      let
        mk = composed.lib.caisson.mkVolatileCheck;
        program = text: pkgs.writeShellScript "probe" text;
        probes = pkgs.runCommand "probes" { } "mkdir -p $out/bin";
        passing = mk {
          inherit pkgs;
          name = "probe";
          program = program "exit 0";
        };
        again = mk {
          inherit pkgs;
          name = "probe";
          program = program "exit 0";
        };
        withVariables = mk {
          inherit pkgs;
          name = "probe";
          program = program "exit 0";
          impureEnvVars = [ "PROBE_TOKEN" ];
        };
        changed = mk {
          inherit pkgs;
          name = "probe";
          program = program "exit 1";
        };
        probePass = mk {
          inherit pkgs;
          name = "probe";
          program = "${probes}/bin/pass";
        };
        probeFail = mk {
          inherit pkgs;
          name = "probe";
          program = "${probes}/bin/fail";
        };
        application = pkgs.writeShellApplication {
          name = "probe";
          runtimeInputs = [ pkgs.coreutils ];
          text = "true";
        };
        fromApplication = mk {
          inherit pkgs;
          name = "probe";
          program = application;
        };
        fromExe = mk {
          inherit pkgs;
          name = "probe";
          program = pkgs.lib.getExe application;
        };
        outside = mk {
          inherit pkgs;
          name = "probe";
          program = "/usr/bin/true";
        };
      in
      builtins.match "probe-[0-9a-f]{32}" passing.name != null
      && passing.outPath == again.outPath
      && passing.drvPath == again.drvPath
      && passing.outPath != withVariables.outPath
      && passing.name != changed.name
      && passing.outPath != changed.outPath
      && probePass.outPath != probeFail.outPath
      && fromApplication.drvAttrs.program == "${application}/bin/probe"
      && fromApplication.outPath == fromExe.outPath
      && passing.drvAttrs.program == "${program "exit 0"}"
      && passing.system == pkgs.stdenv.hostPlatform.system
      && passing.drvAttrs.outputHashMode == "flat"
      && passing.drvAttrs.outputHashAlgo == "sha256"
      && passing.drvAttrs.outputHash == builtins.hashString "sha256" "pass\n"
      && passing.drvAttrs.impureEnvVars == [ ]
      && withVariables.drvAttrs.impureEnvVars == [ "PROBE_TOKEN" ]
      && builtins.getContext (builtins.toJSON passing.drvAttrs)
        ? ${builtins.unsafeDiscardStringContext (program "exit 0").drvPath}
      && !(builtins.tryEval (builtins.deepSeq outside.drvPath true)).success;

    # A check of a volatile category whose derivation is not a
    # fixed-output derivation is refused in the `volatile` field of
    # its record entry. The other fields of the entry read, and so does
    # the `checks` output. The derivation `mkVolatileCheck` returns is
    # taken.
    volatileChecksAreFixedOutputDerivations =
      let
        withProbe =
          derivation:
          checksTopWith (
            { lib, ... }:
            {
              caisson.children.nixos.probe = checksNixosConfiguration lib {
                caisson.checks.reaches = {
                  derivation = derivation lib;
                  category = "hardware";
                };
              };
            }
          );
        hermetic = withProbe (_: checkMarker "probe-reaches");
        fixedOutput = withProbe (
          lib:
          lib.caisson.mkVolatileCheck {
            inherit pkgs;
            name = "probe-reaches";
            program = pkgs.writeShellScript "probe-reaches" "exit 0";
          }
        );
        record = top: top.caisson.manifest.checkRecord.x86_64-linux.reaches;
      in
      !(builtins.tryEval (record hermetic).volatile).success
      && checksFail hermetic.caisson.manifest.checkRecord
      && (record hermetic).category == "hardware"
      && (record hermetic).requiredFeatures == [ ]
      && !checksFail hermetic.checks
      && !checksFail fixedOutput.caisson.manifest.checkRecord
      && !checksFail fixedOutput.checks
      && fixedOutput.checks.x86_64-linux.reaches.drvAttrs ? outputHash
      && (record fixedOutput).volatile;

    # A stage declared by a configuration nested in the top configuration,
    # here the NixOS configuration `nas-1`, is refused in the checks of
    # `nas-1`. The names of the checks are read, and the check of the
    # NixOS configuration `pi` beside it evaluates.
    checkStagesDeclaredInsideTheCaissonTopAreRefused =
      let
        top = checksLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.nas-1 = checksNixosConfiguration lib {
                caisson.checks.toplevel.enable = false;
                caisson.checks.smoke = {
                  derivation = checkMarker "nas-1-smoke";
                  category = "eval";
                };
                caisson.checkStages.inner = {
                  description = "a stage inside the top configuration";
                  select = _: true;
                };
              };
              caisson.children.nixos.pi = checksNixosConfiguration lib {
                caisson.checks.toplevel.enable = false;
                caisson.checks.smoke = {
                  derivation = checkMarker "pi-smoke";
                  category = "eval";
                };
              };
            };
        };
        inherit (top.checks) x86_64-linux;
      in
      builtins.attrNames x86_64-linux == [
        "nas-1/smoke"
        "pi/smoke"
        "registries"
      ]
      && checksFail { x86_64-linux = { inherit (x86_64-linux) "nas-1/smoke"; }; }
      && !checksFail { x86_64-linux = { inherit (x86_64-linux) "pi/smoke" registries; }; }
      && checksFail top.caisson.manifest.checkRecord;

    # A check category declared with different properties fails each
    # check of that category, in `checks` and in the check record, and
    # the names of the checks and the checks of other categories
    # evaluate. The NixOS configurations `nas-1` and `pi` declare the
    # category `lab` with different descriptions. Two modules of the
    # NixOS configuration `box` define the description of the category
    # `bench` differently.
    checkCategoryConflictsFailTheirChecks =
      let
        top = checksLib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.nas-1 = checksNixosConfiguration lib {
                caisson.checks.toplevel.enable = false;
                caisson.checkCategories.lab.description = "the machine passes the lab tests";
                caisson.checks.lab = {
                  derivation = checkMarker "nas-1-lab";
                  category = "lab";
                };
              };
              caisson.children.nixos.pi = checksNixosConfiguration lib {
                caisson.checks.toplevel.enable = false;
                caisson.checkCategories.lab.description = "the board passes the lab tests";
                caisson.checks.smoke = {
                  derivation = checkMarker "pi-smoke";
                  category = "eval";
                };
              };
              caisson.children.nixos.box = checksNixosConfiguration lib {
                imports = [
                  { caisson.checkCategories.bench.description = "the box passes the benchmarks"; }
                  { caisson.checkCategories.bench.description = "the box is fast"; }
                ];
                caisson.checks.toplevel.enable = false;
                caisson.checks.bench = {
                  derivation = checkMarker "box-bench";
                  category = "bench";
                };
              };
            };
        };
        inherit (top.checks) x86_64-linux;
        record = top.caisson.manifest.checkRecord.x86_64-linux;
      in
      builtins.attrNames x86_64-linux == [
        "bench"
        "lab"
        "registries"
        "smoke"
      ]
      && checksFail { x86_64-linux = { inherit (x86_64-linux) lab; }; }
      && checksFail { x86_64-linux = { inherit (x86_64-linux) bench; }; }
      && checksFail { x86_64-linux = { inherit (record) lab; }; }
      && checksFail { x86_64-linux = { inherit (record) bench; }; }
      && !checksFail { x86_64-linux = { inherit (x86_64-linux) smoke registries; }; }
      && !checksFail { x86_64-linux = { inherit (record) smoke registries; }; };

    # `caisson.exportedChecks` keeps a check out of the `checks` the top configuration
    # returns. The check stays in `outputs.checks` of the manifest and
    # in the check record.
    exportedChecksSelectsThePublishedChecks =
      let
        top = checksTopWith {
          caisson.exportedChecks = builtins.mapAttrs (_: checks: builtins.removeAttrs checks [ "boots" ]);
        };
      in
      !(top.checks.x86_64-linux ? boots)
      && top.checks.x86_64-linux ? "nas-1/smoke"
      && top.caisson.manifest.outputs.checks.x86_64-linux ? boots
      && top.caisson.manifest.checkRecord.x86_64-linux ? boots;

    # The flake-parts integration publishes the gathered checks as the
    # flake's `checks` output. Under `perSystem`, an entry of `checks`
    # that nothing annotates is a check of the category `build`, an
    # annotated entry carries the position of the entry and of the
    # annotation, and a check declared in `caisson.checks` is defined
    # in `checks` as well. The checks of the NixOS configuration
    # `nas-1` and of the flake-parts configuration `checks` inside the
    # flake share no name with another check, so each keeps its name.
    flakePartsPublishesTheGatheredChecks =
      let
        record = checksFlake.caisson.manifest.checkRecord.x86_64-linux;
        perSystem = checksFlake.lib.caisson-core.evalManifest.value.config.allSystems.x86_64-linux;
        names = [
          "bare"
          "declared"
          "plain"
          "registries"
          "smoke"
          "suite"
          "toplevel"
        ];
      in
      builtins.mapAttrs (_: builtins.attrNames) checksFlake.checks == {
        aarch64-linux = names;
        x86_64-linux = names;
      }
      && checksFlake.checks.x86_64-linux.bare.drvPath == (checkMarker "bare").drvPath
      && perSystem.checks ? declared
      && !(perSystem.checks ? hidden)
      && record.bare.category == "build"
      && record.bare.description == null
      && builtins.length record.bare.code == 1
      && record.plain.category == "format"
      && record.plain.description == "the files are formatted"
      && builtins.length record.plain.code == 2
      && record.declared.category == "unit"
      &&
        record.smoke.from.namePath == [
          {
            type = "system";
            name = "x86_64-linux";
          }
          {
            type = "nixos";
            name = "nas-1";
          }
        ]
      &&
        record.suite.from.namePath == [
          {
            type = "flake-parts";
            name = "checks";
          }
        ];

    # A flake that declares nothing in `caisson.checks` publishes the
    # entries of `checks` under `perSystem` as flake-parts does, for
    # every system of its `systems`, beside the check `registries` that
    # every top configuration carries.
    flakePartsChecksUnchangedWithoutDeclarations =
      let
        flake = checksLib.caisson.flake-parts.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule = {
            perSystem =
              { system, ... }:
              {
                checks = if system == "x86_64-linux" then { only = checkMarker "only"; } else { };
              };
          };
        };
      in
      builtins.mapAttrs (
        _: checks:
        builtins.mapAttrs (_: check: check.drvPath) (builtins.removeAttrs checks [ "registries" ])
      ) flake.checks == {
        aarch64-linux = { };
        x86_64-linux.only = (checkMarker "only").drvPath;
      }
      && builtins.all (checks: checks ? registries) (builtins.attrValues flake.checks);

    # The default checks an integration declares on
    # `mkModuleConfiguration` are recorded on every manifest of the
    # integration, computed from its outputs, with the categories it
    # declares. A configuration annotates a default check with the
    # entry of the same name in `caisson.checks`, or turns it off. The
    # configuration is a top configuration, so it carries `registries` too.
    integrationDefaultChecks =
      let
        plain = stubChecksTopWith { };
        annotated = stubChecksTopWith {
          caisson.checks.artifact.description = "the artifact builds for the probe";
        };
        off = stubChecksTopWith { caisson.checks.artifact.enable = false; };
        redefined = stubChecksTopWith {
          caisson.checks.artifact.derivation = fixedOutputCheckMarker "another" { };
        };
        checksOf = top: top.aarch64-linux.outputs.checks;
        recordOf = checksLib.caisson.integrations.checkRecordOf;
        artifact = (recordOf plain.aarch64-linux).aarch64-linux.artifact;
      in
      builtins.attrNames plain == builtins.sort builtins.lessThan checksSystems
      &&
        (checksOf plain).aarch64-linux.artifact.drvPath
        == (fixedOutputCheckMarker "stub-artifact-aarch64-linux" { }).drvPath
      && artifact.category == "probe"
      && artifact.volatile
      && artifact.description == "the artifact of the configuration builds"
      && builtins.map (position: position.file) artifact.code == [ "tests/pinned-world/default.nix" ]
      &&
        (recordOf annotated.aarch64-linux).aarch64-linux.artifact.description
        == "the artifact builds for the probe"
      && builtins.length (recordOf annotated.aarch64-linux).aarch64-linux.artifact.code == 2
      && builtins.mapAttrs (_: builtins.attrNames) (checksOf off) == { aarch64-linux = [ "registries" ]; }
      && off.aarch64-linux.checks.aarch64-linux.artifact.enable == false
      && checksFail (checksOf redefined);

    # A test declared through the nixos-test integration builds the
    # derivation that `pkgs.testers.runNixOSTest` builds for the same
    # test module, and the manifest of the test records the module of
    # its node as a `declaration` event that names the node. The test
    # is published in no output attribute set.
    nixosTestBuildsWhatRunNixOSTestBuilds =
      let
        manifest = nixosTestTop.caisson.manifest.children.system.x86_64-linux.children.nixos-test.probe;
        nodeEvents = builtins.filter (event: event ? node) manifest.history;
      in
      nixosTestTop.checks.x86_64-linux.test.drvPath == (pkgs.testers.runNixOSTest nixosTestModule).drvPath
      && manifest.outputs.test.drvPath == nixosTestTop.checks.x86_64-linux.test.drvPath
      && manifest.outputs.driver.name == "nixos-test-driver-probe"
      && builtins.isString manifest.outputs.driverInteractive.drvPath
      &&
        builtins.map (event: {
          inherit (event)
            operation
            type
            node
            key
            ;
        }) nodeEvents == [
          {
            operation = "declaration";
            type = "nixos-test";
            node = "machine";
            key = "nodes.machine/0";
          }
        ]
      && nixosTestTop.caisson.manifest.exportRecord == { configurations = { }; };

    # A test declared with no module takes the module registered under
    # its name, `configs/nixos-test/<name>`, and the event of its node
    # names the file that declares the node.
    nixosTestTakesTheModuleRegisteredUnderItsName =
      let
        manifest =
          registeredWorld.caisson.manifest.children.system.x86_64-linux.children.nixos-test.registered;
      in
      builtins.map (event: { inherit (event) key origin; }) (
        builtins.filter (event: event ? node) manifest.history
      ) == [
        {
          key = "nodes.machine/0";
          origin = {
            project = "pinned-world";
            file = "tests/pinned-world/configs/nixos-test/registered";
          };
        }
      ]
      && registeredWorld.checks.x86_64-linux.test.name == "vm-test-run-registered";

    # The registered world declares a NixOS configuration and a
    # system-manager configuration under the same name, `registered`,
    # and both integrations declare the check `toplevel`. The paths of
    # the checks fork at the configurations, whose names are the same,
    # so each name gains the integration with the name of the
    # configuration: `nixos/registered/toplevel` is the system closure
    # of the NixOS configuration, and
    # `system-manager/registered/toplevel` the system of the
    # system-manager configuration.
    sameNameInDifferentIntegrationsPublishesBothChecks =
      let
        checks = registeredWorld.checks.x86_64-linux;
        children = registeredWorld.caisson.manifest.children.system.x86_64-linux.children;
      in
      checks."nixos/registered/toplevel".drvPath == children.nixos.registered.outputs.toplevel.drvPath
      &&
        checks."system-manager/registered/toplevel".drvPath
        == children.system-manager.registered.outputs.toplevel.drvPath;

    # The nvf, nixvim, nemacs, topology, kubenix and nixidy integrations
    # declare their default checks, each of the category `build`: the
    # activation package of an nvf, nixvim or nemacs configuration as
    # `activation`, the diagram of a nix-topology configuration as `output`,
    # the resources file of a kubenix configuration as `result`, and the
    # rendered manifests of a nixidy configuration as `environment`. The
    # registered world declares a home-manager, an nvf, a nixvim and a
    # nemacs configuration under the name `registered`, and each declares
    # `activation`, so each of those names gains the integration with
    # the name of the configuration.
    furtherIntegrationsDeclareTheirDefaultChecks =
      let
        checks = registeredWorld.checks.x86_64-linux;
        record = registeredWorld.caisson.manifest.checkRecord.x86_64-linux;
        children = registeredWorld.caisson.manifest.children.system.x86_64-linux.children;
        expected = {
          "nvf/registered/activation" = children.nvf.registered.outputs.activationPackage;
          "nixvim/registered/activation" = children.nixvim.registered.outputs.activationPackage;
          "nemacs/registered/activation" = children.nemacs.registered.outputs.activationPackage;
          output = children.nix-topology.registered.outputs.output;
          result = children.kubenix.registered.outputs.result;
          environment = children.nixidy.registered.outputs.environmentPackage;
        };
      in
      builtins.all (name: checks.${name}.drvPath == expected.${name}.drvPath) (
        builtins.attrNames expected
      )
      && builtins.all (name: record.${name}.category == "build") (builtins.attrNames expected)
      && checks ? "home-manager/registered/activation"
      &&
        record."nemacs/registered/activation".description
        == "the activation package of the nemacs configuration builds"
      &&
        builtins.head (builtins.map (position: position.file) record.result.code)
        == "lib-overlays/kubenix/default.nix";

    # The microvm integration declares `runner`, of the category
    # `build`: the runner microvm.nix builds to start the guest. The
    # check of the guest `upstream` of the NixOS configuration `host`
    # is gathered by the top configuration.
    microvmGuestChecksItsRunner =
      let
        record = microvmHostTop.caisson.manifest.checkRecord.x86_64-linux;
        guest =
          microvmHostTop.caisson.manifest.children.system.x86_64-linux.children.nixos.host.children.system.x86_64-linux.children.nixos.upstream;
        names = builtins.filter (name: pkgs.lib.hasSuffix "runner" name) (builtins.attrNames record);
      in
      names == [ "runner" ]
      && microvmHostTop.checks.x86_64-linux.runner.drvPath == guest.outputs.runner.drvPath
      && record.runner.category == "build";

    # The default check of a test, `test`, is the run of the test
    # driver, of the category `vm`, and the check record lists the
    # system features the test framework demands of the machine that
    # builds it.
    nixosTestCheckIsAVmCheck =
      let
        entry = nixosTestTop.caisson.manifest.checkRecord.x86_64-linux.test;
      in
      entry.category == "vm"
      && !entry.volatile
      && builtins.elem "kvm" entry.requiredFeatures
      && builtins.elem "nixos-test" entry.requiredFeatures
      &&
        entry.from.namePath == [
          {
            type = "system";
            name = "x86_64-linux";
          }
          {
            type = "nixos-test";
            name = "probe";
          }
        ]
      &&
        builtins.map (position: position.file) entry.code == [
          "lib-overlays/nixos-test/default.nix"
          "tests/pinned-world/default.nix"
        ];

    # A test declared at the top of a flake is evaluated for each
    # system the flake lists, and its check lands under each of them.
    nixosTestAtTheTopOfAFlakeIsEvaluatedForEachSystem =
      builtins.mapAttrs (_: builtins.attrNames) nixosTestFlake.checks == {
        aarch64-linux = [
          "registries"
          "test"
        ];
        x86_64-linux = [
          "registries"
          "test"
        ];
      }
      && nixosTestFlake.caisson.manifest.checkRecord.aarch64-linux.test.system == "aarch64-linux";

    # A test nested in a NixOS configuration gets the result of
    # the childless evaluation of that NixOS configuration as
    # `nearest.nixos` of its manifest. Its check `test` is the only
    # check of that name, so it is published as `test`, and the check
    # record holds its path.
    nixosTestInsideANixosConfigurationReadsNearest =
      builtins.mapAttrs (_: checks: checks.test.name) nixosTestInsideNixos.checks == {
        aarch64-linux = "vm-test-run-nas-one";
        x86_64-linux = "vm-test-run-nas-one";
      }
      &&
        nixosTestInsideNixos.caisson.manifest.checkRecord.x86_64-linux.test.from == {
          check = "test";
          namePath = [
            {
              type = "system";
              name = "x86_64-linux";
            }
            {
              type = "nixos";
              name = "nas-1";
            }
            {
              type = "system";
              name = "x86_64-linux";
            }
            {
              type = "nixos-test";
              name = "smoke";
            }
          ];
        };

    # The nixos integration declares the check `toplevel` for each
    # evaluation result of a NixOS configuration. The NixOS
    # configuration `nas-1` is evaluated for both systems and has
    # `nas-1/toplevel` under both, and `arm`, which `lab` evaluates
    # for aarch64-linux, has `lab/toplevel` under aarch64-linux alone.
    # The check is the system closure of the evaluation result. Its
    # record says where the nixos integration declares the check and
    # where the top configuration declares `nas-1`.
    nixosConfigurationChecksItsToplevel =
      let
        record = checksTop.caisson.manifest.checkRecord;
        evaluationOf = system: checksTop.caisson.manifest.children.system.${system}.children.nixos.nas-1;
        toplevel = record.x86_64-linux."nas-1/toplevel";
      in
      builtins.all (
        system:
        record.${system}."nas-1/toplevel".category == "build"
        &&
          checksTop.checks.${system}."nas-1/toplevel".drvPath == (evaluationOf system)
          .outputs.toplevel.drvPath
      ) checksSystems
      && checksTop.checks.aarch64-linux ? "lab/toplevel"
      && !(checksTop.checks.x86_64-linux ? "lab/toplevel")
      && toplevel.description == "the system closure of the NixOS configuration builds"
      &&
        builtins.map (position: position.file) toplevel.code == [
          "lib-overlays/nixos/default.nix"
          "tests/pinned-world/default.nix"
        ]
      && builtins.all (position: builtins.isInt position.line) toplevel.code;

    # A NixOS configuration whose system closure fails to build has a
    # `toplevel` check that fails to build: the check is that closure.
    nixosToplevelCheckIsTheBrokenClosure =
      let
        top = checksTopWith (
          { lib, ... }:
          {
            caisson.children.nixos.broken = checksNixosConfiguration lib {
              system.systemBuilderCommands = "exit 1";
            };
          }
        );
        evaluation = top.caisson.manifest.children.system.x86_64-linux.children.nixos.broken;
      in
      top.checks.x86_64-linux."broken/toplevel".drvPath == evaluation.outputs.toplevel.drvPath
      && pkgs.lib.hasInfix "exit 1" evaluation.outputs.toplevel.buildCommand;

    # A configuration turns a default check off with
    # `caisson.checks.<name>.enable = false`. The check is not gathered,
    # and the manifest records it with the definition that turned it
    # off after the positions of the default.
    defaultCheckTurnedOff =
      let
        top = checksTopWith (
          { lib, ... }:
          {
            caisson.children.nixos.quiet = checksNixosConfiguration lib {
              caisson.checks.toplevel.enable = false;
            };
          }
        );
        recorded =
          top.caisson.manifest.children.system.x86_64-linux.children.nixos.quiet.checks.x86_64-linux.toplevel;
      in
      !(top.checks.x86_64-linux ? "quiet/toplevel")
      && top.checks.x86_64-linux ? "nas-1/toplevel"
      && recorded.enable == false
      &&
        builtins.map (position: position.file) recorded.code == [
          "lib-overlays/nixos/default.nix"
          "tests/pinned-world/default.nix"
          "tests/pinned-world/default.nix"
        ];

    # The home-manager, system-manager, terranix and flake-parts
    # integrations declare their default checks: the activation
    # package of a home-manager configuration as `activation`, the
    # system of a system-manager configuration as `toplevel`, the
    # `config.tf.json` file of a terranix configuration as `json`, and
    # each package of a flake-parts configuration as `<name>-package`.
    # Each check is the output of the evaluation result, of the
    # category `build`. The top configuration carries `registries`.
    integrationsDeclareTheirDefaultChecks =
      let
        checks = defaultChecksTop.checks.x86_64-linux;
        record = defaultChecksTop.caisson.manifest.checkRecord.x86_64-linux;
        children = defaultChecksTop.caisson.manifest.children.system.x86_64-linux.children;
        tools = defaultChecksTop.caisson.manifest.children.flake-parts.tools;
      in
      builtins.attrNames checks == [
        "activation"
        "box/toplevel"
        "hello-package"
        "json"
        "nas-1/toplevel"
        "registries"
      ]
      && checks.activation.drvPath == children.home-manager.alice.outputs.activationPackage.drvPath
      && checks."box/toplevel".drvPath == children.system-manager.box.outputs.toplevel.drvPath
      && checks.json.drvPath == children.terranix.infra.outputs.json.drvPath
      && checks.hello-package.drvPath == tools.outputs.flake.packages.x86_64-linux.hello.drvPath
      && builtins.all (name: record.${name}.category == "build") [
        "activation"
        "box/toplevel"
        "hello-package"
        "json"
      ]
      &&
        record.activation.description == "the activation package of the home-manager configuration builds"
      && record.hello-package.description == "the package `hello` of the flake builds"
      &&
        builtins.head (builtins.map (position: position.file) record."box/toplevel".code)
        == "lib-overlays/system-manager/default.nix";

    # The hjem integration declares `manifest`, of the category `eval`:
    # the manifest file of the hjem configuration, whose build runs
    # `cue vet` against the manifest schema of hjem. A hjem
    # configuration that is a top configuration records it with the position
    # of the hjem integration alone, since no configuration declares
    # it.
    hjemConfigurationChecksItsManifest =
      let
        linux = import ../hjem-system { inherit inputs pkgs; };
        top = linux.lib.caisson.hjem.mkTopConfiguration {
          configModule = {
            imports = [ linux.user ];
            user = "probe";
            directory = "/home/probe";
          };
        };
        manifest = top.caisson.manifest.checks.${linux.system}.manifest;
      in
      manifest.category == "eval"
      && manifest.derivation.drvPath == top.caisson.manifest.outputs.manifestFile.drvPath
      && builtins.map (position: position.file) manifest.code == [ "lib-overlays/hjem/default.nix" ];

    # The nix-darwin integration declares `toplevel`, the system closure
    # `darwin-rebuild` builds for a nix-darwin configuration.
    darwinConfigurationChecksItsToplevel =
      let
        probe = import ../darwin-system {
          inherit inputs;
          pkgs = darwinPkgs;
        };
        top = probe.lib.caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nix-darwin.family = lib.caisson.nix-darwin.mkConfiguration {
                configModule = probe.baseModule;
              };
            };
        };
      in
      top.checks.${probe.system}.toplevel.drvPath
      == top.darwinConfigurations.family.config.system.build.toplevel.drvPath
      && top.caisson.manifest.checkRecord.${probe.system}.toplevel.category == "build";

    # A top configuration carries the check `registries`, of the category
    # `eval`, for each system. It passes where every registry entry
    # that defines an option under `caisson` imports a module that
    # declares it: the modules caisson registers, and the module
    # `declared`, which imports the core module of caisson.
    registriesPassesWhereEveryEntryImportsItsDeclaration =
      let
        declared = registriesTopWith "declared";
        record = declared.caisson.manifest.checkRecord.x86_64-linux.registries;
      in
      builtins.all (system: checksTop.checks.${system}.registries.message == "") checksSystems
      && declared.checks.x86_64-linux.registries.message == ""
      && record.category == "eval"
      &&
        builtins.map (position: position.file) record.code
        == [ "lib-overlays/integrations/registries-check.nix" ];

    # The module system gives a module with no file the file of the
    # module that imports it. The registry wraps each entry in such
    # modules, so the wrappers of `plain` carry the file of the
    # configuration module that imports it, which defines an option
    # under `caisson`. The check `registries` reads the files of the
    # entry below the wrappers, and passes.
    registriesIgnoresTheFileThatImportsAnEntry =
      let
        top = (registriesLibWith [ "plain" ]).caisson.structural.mkTopConfiguration {
          moduleImports = _lib: [ ];
          configModule =
            { lib, ... }:
            {
              caisson.children.nixos.nas-1 = lib.caisson.nixos.mkConfiguration {
                ecosystemSrc = dependencies: dependencies.nixpkgs;
                configModule =
                  { lib, ... }:
                  {
                    imports = [
                      minimalNixosBase
                      lib.caisson.modules.nixos.plain
                    ];
                    caisson.exportNote.structural = "a note of the configuration module";
                  };
              };
            };
        };
      in
      top.checks.x86_64-linux.registries.message == "";

    # The registry entry `caisson/activation-marker` of the generic
    # class, from the project caisson, imports the module that caisson exports for it through a
    # module that names no file and imports several modules. The module
    # system gives that module the file of the module that imports the
    # entry. The module `importer` imports the entry, and defines
    # `caisson.importerNote` in its file. The check `registries` takes
    # the files of the entry from the modules below it that name their
    # file. It records the definition for `importer`, which imports the
    # declaration of the option, and not for
    # `caisson/activation-marker`, which does not, and it passes.
    registriesIgnoresTheDefinitionsOfTheModuleThatImportsAnEntry =
      let
        top = registriesTopWith "importer";
        # The registry entries of the NixOS configuration `nas-1`.
        entries = builtins.foldl' (found: manifest: found // manifest.registryEntries or { }) { } (
          builtins.filter (manifest: manifest.type or null == "nixos") (manifestsOf top.caisson.manifest)
        );
      in
      top.checks.x86_64-linux.registries.message == ""
      && builtins.all (
        definition: definition.option != "caisson.importerNote"
      ) entries."modules.generic.caisson/activation-marker".defines
      && entries."modules.generic.caisson/activation-marker".file == "modules/generic/activation-marker"
      && builtins.any (
        definition:
        definition.option == "caisson.importerNote"
        && definition.files == [ "tests/pinned-world/registries/modules/nixos/importer" ]
        && definition.declared
      ) entries."modules.nixos.importer".defines;

    # The module system evaluates the modules that share a key once,
    # so the declarations of the options of the core module of caisson
    # are in the files of the copy of the core module it reaches
    # first. The module `copied-core` imports a module at another file
    # under the key of the core module, as a project that pins another
    # revision of caisson does, and defines an option that the core
    # module declares. The check `registries` follows the key to the
    # files of the core module that caisson imports, and passes.
    registriesFollowsTheKeyOfAModuleToItsDeclarations =
      let
        top = registriesTopWith "copied-core";
        # The registry entries of the NixOS configuration `nas-1`.
        entries = builtins.foldl' (found: manifest: found // manifest.registryEntries or { }) { } (
          builtins.filter (manifest: manifest.type or null == "nixos") (manifestsOf top.caisson.manifest)
        );
      in
      top.checks.x86_64-linux.registries.message == ""
      && builtins.any (
        definition: definition.option == "caisson.exportNote.structural" && definition.declared
      ) entries."modules.nixos.copied-core".defines;

    # An entry of `caisson.checks` with `enable = false` that annotates
    # a check the configuration does not have is not listed, and its
    # refusal fails each check of its configuration. The checks of the
    # other configurations evaluate.
    misnamedDisabledAnnotationFailsItsConfigurationAlone =
      let
        checks = misnamedDisabledAnnotationTop.checks.x86_64-linux;
        fails = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
      in
      builtins.attrNames checks == [
        "json"
        "mine"
        "registries"
      ]
      && fails checks.json.drvPath
      && fails checks.mine.drvPath
      && builtins.isString checks.registries.drvPath;

    # A package set selection that fails fails the configuration that
    # makes it alone. home-manager and hjem import modules from the
    # path of the package set, and terranix and nixidy evaluate the
    # modules on its library. caisson reads the nested configurations,
    # the exports, and the names of the checks of such a configuration
    # without that set. Each value read from the
    # configuration fails, and so does the derivation of each of its
    # checks.
    aFailingPkgSetSelectionFailsItsConfigurationAlone =
      let
        top = failingPkgSetTop;
        checks = top.checks.x86_64-linux;
        fails = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
      in
      builtins.attrNames top.nixosConfigurations == [
        "good"
        "host"
      ]
      &&
        builtins.attrNames top.homeConfigurations == [
          "alice@host"
          "failing-home-manager"
          "failing-home-manager-minimal"
        ]
      &&
        builtins.attrNames top.hjemConfigurations == [
          "alice"
          "failing-hjem"
        ]
      &&
        builtins.attrNames checks == [
          "environment"
          "failing-hjem/manifest"
          "failing-home-manager-minimal/activation"
          "failing-home-manager/activation"
          "good/toplevel"
          "host/activation"
          "host/manifest"
          "host/toplevel"
          "json"
          "registries"
        ]
      && builtins.isString top.nixosConfigurations.good.config.system.build.toplevel.drvPath
      && builtins.isString checks."good/toplevel".drvPath
      && top.nixosConfigurations.host.config.system.stateVersion == "25.05"
      && fails top.homeConfigurations."alice@host".activationPackage.drvPath
      && fails top.homeConfigurations.failing-home-manager.config.home.username
      && fails top.homeConfigurations.failing-home-manager-minimal.activationPackage.drvPath
      && fails top.hjemConfigurations.failing-hjem.caisson.activationPackage.drvPath
      && fails checks."failing-home-manager/activation".drvPath
      && fails checks."host/activation".drvPath
      && fails checks."host/manifest".drvPath
      && fails checks."failing-hjem/manifest".drvPath
      && builtins.attrNames top.terranixConfigurations == [ "failing-terranix" ]
      && builtins.attrNames top.nixidyEnvs.x86_64-linux == [ "failing-nixidy" ]
      && fails top.terranixConfigurations.failing-terranix.drvPath
      && fails top.nixidyEnvs.x86_64-linux.failing-nixidy.environmentPackage.drvPath
      && fails checks.json.drvPath
      && fails checks.environment.drvPath
      && builtins.isString checks.registries.drvPath;

    # A top configuration that knows its root and exports a treefmt-nix
    # configuration has the check `treefmt` whether or not the package
    # set and the source of that configuration evaluate. A treefmt-nix
    # configuration whose package set selection fails, or whose
    # treefmt-nix source caisson refuses, fails that check and the
    # `formatter` output. The NixOS configuration beside it and its
    # check evaluate, and the `checks` output lists every check,
    # among them the check `evaluation` of the treefmt-nix
    # configuration.
    aFailingFormatterFailsItsCheckAlone =
      let
        rootedLib = core.mkLib (hiveLibArgs // { root.outPath = ./.; });
        topWith =
          formatterArgs:
          rootedLib.caisson.structural.mkTopConfiguration {
            moduleImports = _lib: [ ];
            configModule =
              { lib, ... }:
              {
                caisson.children.treefmt-nix.formatter = lib.caisson.treefmt-nix.mkConfiguration (
                  {
                    configModule = {
                      projectRootFile = "flake.nix";
                      programs.nixfmt.enable = true;
                    };
                  }
                  // formatterArgs
                );
                caisson.children.nixos.good = lib.caisson.nixos.mkConfiguration {
                  configModule = minimalNixosBase;
                };
              };
          };
        fails = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;
        confined =
          top:
          builtins.attrNames top.checks.x86_64-linux == [
            "evaluation"
            "registries"
            "toplevel"
            "treefmt"
          ]
          && builtins.isString top.checks.x86_64-linux.toplevel.drvPath
          && builtins.isString top.checks.x86_64-linux.registries.drvPath
          && builtins.attrNames top.nixosConfigurations == [ "good" ]
          && builtins.attrNames top.formatter == [ "x86_64-linux" ]
          && fails top.checks.x86_64-linux.treefmt.drvPath
          && fails top.formatter.x86_64-linux.drvPath;
      in
      confined (topWith {
        ecosystemSrc = dependencies: dependencies.treefmt-nix;
        defaultPkgs = _pkgSets: throw "no package set";
      })
      && confined (topWith {
        ecosystemSrc = dependencies: dependencies.nixpkgs;
      })
      # The same configuration on a package set and a source that
      # evaluate builds its check.
      &&
        builtins.isString
          (topWith {
            ecosystemSrc = dependencies: dependencies.treefmt-nix;
          }).checks.x86_64-linux.treefmt.drvPath;

    # A directory reader lists every entry of the directory it reads,
    # and an entry that is not a directory holding a default.nix, or
    # in a directory of data directories an entry that is not a
    # directory, throws when it is read. A file beside the classes of a
    # modules directory is listed as a class that holds one such entry
    # under its name. An entry of a group of `configs` that names no
    # integration throws when it is read too. No configuration reads
    # the stray entries, so the top configuration lists its checks, and the
    # check `registries` reads them: it fails to build, and its message
    # names each of them by the library attribute that gives its
    # error: under the manifest for an entry that a directory
    # reader refused, and under `lib.caisson` for the entry of the group
    # that names no integration.
    registriesRefusesAnEntryThatThrowsWhenRead =
      let
        check = registriesStrayTop.checks.x86_64-linux.registries;
        has = infix: pkgs.lib.hasInfix infix check.message;
        inManifest = name: has "  lib.caisson.libManifest.${name}\n";
      in
      builtins.attrNames registriesStrayTop.checks.x86_64-linux == [ "registries" ]
      && has "caisson: these registry entries throw when they are forced or imported."
      && inManifest "configs.nixos.\"notes.md\""
      && inManifest "configs.nixos.no-default"
      && inManifest "configs.\"README.md\".\"README.md\""
      && has "  lib.caisson.configs.flake.old\n"
      && inManifest "modules.\"README.md\".\"README.md\""
      && inManifest "evalDataDirs.\"README.md\".\"README.md\""
      && inManifest "evalDataDirs.ssh-keys.\"notes.md\""
      && inManifest "sourceDirs.rust-crates.\"notes.md\""
      && !(has "configs.nixos.laptop")
      && !(has "modules.nixos.probe")
      && !(has "evalDataDirs.ssh-keys.admins")
      && !(has "sourceDirs.rust-crates.app")
      && builtins.elem "exit 1" (
        builtins.map (arg: pkgs.lib.last (pkgs.lib.splitString "; " arg)) check.args
      );

    # A directory reader reads a symlink as what it points to: a
    # symlink to a directory is an entry, and a symlink to a file or to
    # nothing is listed and throws when it is read, as a stray file
    # does. No configuration reads them, so the top configuration lists its
    # checks, and the check `registries` names each symlink that is not
    # a directory, by its attribute under the manifest, and none that
    # is.
    registriesReadsASymlinkAsWhatItPointsTo =
      let
        check = registriesSymlinksTop.checks.x86_64-linux.registries;
        has = infix: pkgs.lib.hasInfix infix check.message;
        inManifest = name: has "  lib.caisson.libManifest.${name}\n";
      in
      builtins.attrNames registriesSymlinksTop.checks.x86_64-linux == [ "registries" ]
      && inManifest "modules.\"notes.md\".\"notes.md\""
      && inManifest "modules.gone.gone"
      && inManifest "modules.nixos.\"notes.md\""
      && inManifest "modules.nixos.dangling"
      && inManifest "configs.nixos.\"notes.md\""
      && !(has "modules.nixos.linked")
      && !(has "modules.nixos.probe")
      && !(has "configs.nixos.linked")
      && !(has "configs.nixos.laptop");

    # The check `registries` fails to build where a registry entry
    # defines an option under `caisson` and imports no module that
    # declares it, as the module `undeclared` does. Its message names
    # the entry, its file, the configuration that evaluated it, the
    # option, and the file that declares the option.
    registriesRefusesAnEntryWithoutItsDeclaration =
      let
        check = (registriesTopWith "undeclared").checks.x86_64-linux.registries;
        has = infix: pkgs.lib.hasInfix infix check.message;
      in
      has "`modules.nixos.undeclared`, file tests/pinned-world/registries/modules/nixos/undeclared,"
      && has "evaluated in children.system.x86_64-linux.children.nixos.nas-1"
      && has "defines `caisson.exportNote.structural` in tests/pinned-world/registries/modules/nixos/undeclared, declared in lib-overlays/integrations/integration.nix"
      && builtins.elem "exit 1" (
        builtins.map (arg: pkgs.lib.last (pkgs.lib.splitString "; " arg)) check.args
      );

    # The check `registries` evaluates each registry entry that no
    # configuration selects alone, so it fails where such an entry
    # defines an option under `caisson` and imports no module that
    # declares it. Here the NixOS configuration `nas-1` selects none
    # of the registered modules `undeclared` and `conditional`.
    # `conditional` defines the option behind a condition on an option
    # of NixOS, which the evaluation alone does not read. The message
    # names each entry, its file, the option, and the file of caisson
    # that declares the option.
    registriesRefusesAnUnselectedEntryWithoutItsDeclaration =
      let
        check =
          (unselectedRegistriesTopWith [
            "undeclared"
            "conditional"
          ]).checks.x86_64-linux.registries;
        has = infix: pkgs.lib.hasInfix infix check.message;
      in
      has "`modules.nixos.undeclared`, file tests/pinned-world/registries/modules/nixos/undeclared, evaluated alone:\n"
      && has "  defines `caisson.exportNote.structural` in tests/pinned-world/registries/modules/nixos/undeclared, declared in lib-overlays/integrations/integration.nix"
      && has "`modules.nixos.conditional`, file tests/pinned-world/registries/modules/nixos/conditional, evaluated alone:\n"
      && has "  defines `caisson.exportNote.structural` in tests/pinned-world/registries/modules/nixos/conditional, declared in lib-overlays/integrations/integration.nix"
      && builtins.elem "exit 1" (
        builtins.map (arg: pkgs.lib.last (pkgs.lib.splitString "; " arg)) check.args
      );

    # The check `registries` passes where each registry entry that no
    # configuration selects imports the declarations of the options
    # under `caisson` it defines: `declared` imports the core module of
    # caisson, `importer` imports the declaration of its option, and
    # `plain` defines no option under `caisson`. The evaluation alone
    # of `through-modules-path`, which imports a module through
    # `modulesPath`, throws, and the check reads that entry only where
    # a configuration selects it.
    registriesEvaluatesEachUnselectedEntryAlone =
      (unselectedRegistriesTopWith [
        "declared"
        "importer"
        "plain"
        "through-modules-path"
      ]).checks.x86_64-linux.registries.message == "";

    # The evaluation of a registry entry alone gives each name that a
    # module of the entry asks for as a special argument that throws
    # when it is read, so an entry whose definitions depend on a
    # special argument, such as `osClass`, throws there and is skipped,
    # whichever evaluator passes the argument, and so is an entry that
    # imports such a module. Without the argument, the module system
    # reads it from `config`, and the evaluation recurs forever.
    registriesSkipsAnUnselectedEntryShapedByASpecialArgument =
      askingRegistriesTop.checks.x86_64-linux.registries.message == "";

    # The check `registries` names a registry entry whose file throws
    # when it is imported by the library attribute that gives its
    # error: the module `throws-on-import` under `lib.caisson`,
    # whose entry reads and whose import throws, and the lib overlay
    # `overlay-throws-on-import` under the manifest, whose entry throws
    # when it is read. It skips `throws-in-body`, whose file imports and
    # whose body throws whatever its arguments, as it skips any entry
    # whose evaluation alone throws.
    registriesRefusesAnEntryWhoseFileThrows =
      let
        check =
          (unselectedRegistriesTopWith [
            "throws-on-import"
            "throws-in-body"
            "overlay-throws-on-import"
          ]).checks.x86_64-linux.registries;
        has = infix: pkgs.lib.hasInfix infix check.message;
      in
      has "caisson: these registry entries throw when they are forced or imported."
      && has "  lib.caisson.modules.nixos.throws-on-import\n"
      && has "  lib.caisson.libManifest.libOverlays.overlay-throws-on-import\n"
      && !(has "throws-in-body")
      && (unselectedRegistriesTopWith [ "throws-in-body" ]).checks.x86_64-linux.registries.message == "";

    # A configuration that declares no check for a system carries the
    # check `evaluation` for that system, which fails where the
    # configuration misspells an option or a class, or caisson refuses
    # an argument of it. The check fails for the configuration that
    # misspells and for no other configuration: the NixOS configuration
    # `inner`, nested in the structural configuration `typo`, misspells
    # nothing, and its check `toplevel` evaluates.
    misspelledConfigurationWithoutChecksFailsItsEvaluationCheck =
      let
        checks = misspelledWithoutChecksTop.checks.x86_64-linux;
        fails = name: !(builtins.tryEval checks.${name}.drvPath).success;
        failing = [
          "class-key/evaluation"
          "per-system-typo/evaluation"
          "typo/evaluation"
        ];
        evaluating = [
          "good/toplevel"
          "registries"
          "typo/toplevel"
        ];
      in
      builtins.attrNames checks == builtins.sort builtins.lessThan (failing ++ evaluating)
      && builtins.all fails failing
      && !(builtins.any fails evaluating)
      &&
        misspelledWithoutChecksTop.caisson.manifest.checkRecord.x86_64-linux."typo/evaluation".category
        == "eval";

    # A configuration none of whose checks is enabled carries the check
    # `evaluation`, which fails where the configuration misspells an
    # option. The NixOS configuration `laptop` and the home-manager
    # configuration `alice` turn off the check of their integration.
    configurationWithItsChecksOffFailsItsEvaluationCheck =
      let
        checks = checksOffTop.checks.x86_64-linux;
        fails = name: !(builtins.tryEval checks.${name}.drvPath).success;
        failing = [
          "alice/evaluation"
          "laptop/evaluation"
        ];
        evaluating = [
          "registries"
          "toplevel"
        ];
      in
      builtins.attrNames checks == builtins.sort builtins.lessThan (failing ++ evaluating)
      && builtins.all fails failing
      && !(builtins.any fails evaluating);

    # A flake that hands its `checks` output to a partition publishes
    # the entries of `perSystem.checks` and the checks that
    # `perSystem.caisson.checks` declares with a `derivation`. An entry
    # of `caisson.checks` that annotates a default check of the
    # integration publishes nothing there, and each published check
    # evaluates.
    partitionedChecksHoldNoAnnotation =
      let
        checks = partitionedChecksTop.checks.x86_64-linux;
      in
      builtins.attrNames checks == [
        "plain"
        "smoke"
      ]
      && builtins.all (name: builtins.isString checks.${name}.drvPath) (builtins.attrNames checks);

    # A home-manager configuration evaluated with home-manager's minimal
    # module list, which imports `programs/fish.nix` and `programs/man`,
    # has its activation package and its check `activation`. The check
    # `home-manager-minimal` of the checks configuration builds the
    # activation package.
    minimalHomeConfigurationEvaluates =
      builtins.isString minimalHomeTop.homeConfigurations.alice.activationPackage.drvPath
      &&
        builtins.attrNames minimalHomeTop.checks.x86_64-linux == [
          "activation"
          "registries"
        ];

  };

  # Each result is read from a separate call of this file, so the
  # configurations a result evaluates, those bound above among them,
  # are unreachable once the result is known, and the evaluator frees
  # them before it reads the next result.
  failures = builtins.filter (name: (import ./. { inherit inputs pkgs; }).results.${name} != true) (
    builtins.attrNames results
  );

in
{
  inherit results failures classProbeRoots;
  # What the checks that build from the same world read.
  fixtures = {
    inherit
      hiveLib
      minimalHomeTop
      nixosConfigurationWithUserPackages
      pkgs
      nixops4ArgPathsOf
      nixops4Entry
      ;
    packagesHaskellProbe = packagesSet.topside.haskellPackages.topside-haskellPackages.probeHs;
  };
  ok = failures == [ ];
  summary =
    if failures == [ ] then
      "ok: ${toString (builtins.length (builtins.attrNames results))} tests passed"
    else
      throw "pinned-world suite failed: ${builtins.concatStringsSep ", " failures}";
}
