# SPDX-License-Identifier: MIT
#
# The option types the core module declares its options with. The
# core module imports this file, and the integrations overlay
# publishes it as `lib.caisson.types`.
{ lib }:
let
  # The key of an item of the walk below: `key:<key>` for an entry with a
  # key, and `fallback` for one without.
  idOf =
    fallback: e:
    if builtins.isAttrs e && builtins.isString (e.key or null) then "key:${e.key}" else fallback;
  startIdOf = idOf "entry";

  # The first item of the walk from `v` that is not shaped as a library
  # overlay, as `{ key, entry }`, or null. A library overlay is an
  # attribute set whose `overlay` is a function and whose `imports` is a
  # list of library overlays.
  # The check visits each key once, the first time the walk comes to the key,
  # so imports that form a cycle of keys end the check as they end the
  # walk of caisson-core, and an import that many entries share is
  # checked once. An import without a key is checked where it is imported.
  # caisson-core checks every entry it composes, including an entry
  # that replaces another under the same key.
  misshapenOf =
    v:
    let
      shaped =
        e:
        builtins.isAttrs e && builtins.isFunction (e.overlay or null) && builtins.isList (e.imports or [ ]);
      reached = builtins.genericClosure {
        startSet = [
          {
            key = startIdOf v;
            entry = v;
          }
        ];
        operator =
          item:
          if shaped item.entry then
            builtins.genList (
              index:
              let
                imported = builtins.elemAt item.entry.imports index;
              in
              {
                key = idOf "${item.key}#${builtins.toString index}" imported;
                entry = imported;
              }
            ) (builtins.length item.entry.imports)
          else
            [ ];
      };
    in
    lib.findFirst (item: !shaped item.entry) null reached;

  isLibOverlay = v: misshapenOf v == null;

  # What is wrong with a value that is not a library overlay.
  describeOverlay =
    e:
    if !builtins.isAttrs e then
      "${if builtins.isInt e then "an" else "a"} ${builtins.typeOf e}"
    else if !builtins.isFunction (e.overlay or null) then
      "an attribute set without a function `overlay`"
    else
      "an attribute set whose `imports` is ${
        if builtins.isInt e.imports then "an" else "a"
      } ${builtins.typeOf e.imports}, not a list";

  # How a message names an item of the walk: `b` for `key:b`, "the
  # entry" for `entry`, and "the import 0 of `b`" for `key:b#0`.
  itemName =
    id:
    let
      parts = builtins.match "(.*)#([0-9]+)" id;
    in
    if parts != null then
      "the import ${builtins.elemAt parts 1} of ${itemName (builtins.head parts)}"
    else if id == "entry" then
      "the entry"
    else
      "`${lib.removePrefix "key:" id}`";

  # What `caisson.exports.libOverlays` says of an entry that is not a
  # library overlay, or null: the entry itself, or the first import the
  # walk from it comes to that is not one.
  libOverlayFaultOf =
    entry:
    let
      item = misshapenOf entry;
      noun = "library overlay ({ imports ? [ ], overlay })";
    in
    if item == null then
      null
    else if item.key == startIdOf entry then
      "is not a ${noun}: it is ${describeOverlay entry}"
    else
      "imports ${itemName item.key}, which is not a ${noun}: it is ${describeOverlay item.entry}";

  isPkgOverlay = v: builtins.isAttrs v && builtins.isFunction (v.overlay or null);

  # An attribute set of registered entries, merged as one attribute set.
  # The definitions are joined with `//`, and an entry is checked when
  # it is forced. Every configuration other than a package config defines
  # the exports of its library, so merging each entry as a separate
  # option would cost a merge per entry in each such configuration.
  #
  # caisson defines an option of such a type once, in the module of the
  # selector of the export (exports.nix). Another module of the
  # configuration can define it too, and where two definitions hold an
  # entry under the same name, the definition the module system lists
  # last gives the entry.
  entries =
    {
      name,
      description,
      constructor,
      # What is wrong with an entry, as the text that follows its name
      # in the refusal, or null for an entry that is well formed.
      faultOf,
    }:
    lib.mkOptionType {
      inherit name;
      description = "attribute set of ${description}";
      descriptionClass = "composite";
      check = builtins.isAttrs;
      merge =
        loc: defs:
        builtins.mapAttrs (
          entryName: entry:
          let
            fault = faultOf entry;
          in
          if fault == null then
            entry
          else
            throw "The entry `${entryName}` of `${lib.showOption loc}` ${fault}. Make it with `${constructor}`."
        ) (builtins.foldl' (merged: def: merged // def.value) { } defs);
    };
in
{

  libOverlay = lib.mkOptionType {
    name = "libOverlay";
    description = "library overlay ({ imports ? [ ], overlay })";
    descriptionClass = "noun";
    check = isLibOverlay;
  };

  # A registered package overlay, as a configuration exports it.
  pkgOverlay = lib.mkOptionType {
    name = "pkgOverlay";
    description = "package overlay ({ imports ? [ ], overlay })";
    descriptionClass = "noun";
    check = isPkgOverlay;
  };

  # The registered library overlays and package overlays, by name, as a
  # configuration exports them.
  libOverlays = entries {
    name = "libOverlays";
    description = "library overlays ({ imports ? [ ], overlay })";
    constructor = "lib.caisson.mkLibOverlay ./dir";
    faultOf = libOverlayFaultOf;
  };
  pkgOverlays = entries {
    name = "pkgOverlays";
    description = "package overlays ({ imports ? [ ], overlay })";
    constructor = "lib.caisson.mkPkgOverlay ./dir";
    faultOf =
      entry:
      if isPkgOverlay entry then
        null
      else
        "is not a package overlay ({ imports ? [ ], overlay }): it is ${
          if builtins.isAttrs entry then
            "an attribute set without a function `overlay`"
          else
            "${if builtins.isInt entry then "an" else "a"} ${builtins.typeOf entry}"
        }";
  };

  # The registered data directories, by kind and then name, as a
  # configuration exports them: each a path, or a string that names
  # a store path. The definitions are joined kind by kind with `//`,
  # as the entries above are, the definition listed last giving an
  # entry two definitions hold, and an entry is checked when it is
  # forced.
  dataDirs = lib.mkOptionType {
    name = "dataDirs";
    description = "attribute set of kinds of directories (path)";
    descriptionClass = "composite";
    check = builtins.isAttrs;
    merge =
      loc: defs:
      builtins.mapAttrs
        (
          kind:
          builtins.mapAttrs (
            entryName: entry:
            if builtins.isPath entry || (builtins.isString entry && builtins.hasContext entry) then
              entry
            else
              throw "The entry `${kind}.${entryName}` of `${lib.showOption loc}` is not a path or a string that names a store path: it is ${
                if builtins.isString entry then
                  "a string without store-path context"
                else
                  "${if builtins.isInt entry then "an" else "a"} ${builtins.typeOf entry}"
              }. Make it with the entry constructor, such as `lib.caisson.mkSourceDir ./dir`."
          )
        )
        (
          builtins.foldl' (
            merged: def:
            merged // builtins.mapAttrs (kind: kindEntries: (merged.${kind} or { }) // kindEntries) def.value
          ) { } defs
        );
  };

  # A check a configuration declares, an entry of `caisson.checks`. In
  # a NixOS configuration, `caisson.checks.toplevel.enable = false;`
  # turns off the default check `toplevel` of the nixos integration. An
  # entry that names no `derivation` annotates the check of the same
  # name that the configuration already has: a default check of its
  # integration, or, under `perSystem` in flake-parts, the entry of the
  # same name in `checks`. An entry with a `top` declares the checks of
  # a test top configuration under `<name>-`.
  check = lib.types.submodule {
    options = {
      derivation = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = null;
        example = lib.literalExpression ''pkgs.runCommand "smoke" { } "touch $out"'';
        description = ''
          The derivation that is the check, for the system of the
          evaluation result that declares it: the check passes when the
          derivation builds. Null for an entry that annotates a check the
          configuration already has, and for an entry with a `top`. A
          check in a volatile category (`caisson.checkCategories`) has a
          fixed-output derivation, such as the derivation
          `lib.caisson.mkVolatileCheck` returns.
        '';
      };
      top = lib.mkOption {
        type = lib.types.nullOr (lib.types.addCheck lib.types.raw builtins.isAttrs);
        default = null;
        example = lib.literalExpression ''
          lib.caisson.callConsumerFlake {
            path = ../../../tests/integration/basic-composition;
            pool = { inherit (inputs) flake-parts nixpkgs; };
          }
        '';
        description = ''
          A test top configuration, as a flake that `lib.caisson.callConsumerFlake`
          evaluates from source returns it, or any value with a `checks`
          output. Each check in that output for this evaluation result's
          system is a check here, named `<name>-<check>`, where `<name>`
          is the name of this entry. When the value is a top configuration, its
          `caisson.manifest.checkRecord` gives each check its category and
          its description, and the check record of the configuration that
          declares this entry keeps that record entry under `top`. Where
          this entry is enabled, the categories that its
          `caisson.manifest.checkCategories` records are declared for
          every check that the top configuration above gathers, as this
          configuration's categories are. This entry's `category` and
          `description`, where they are given, apply to every check in
          the test top configuration, and a check that neither names falls in
          the category `build`. An entry with a `top` sets no
          `derivation`. A test top configuration that has no `checks`, whose
          `checks` are not an attribute set, or whose checks for the
          system throw when they are forced or are not an attribute set,
          gives a single check named `<name>`, which fails with that
          error.
        '';
      };
      category = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "eval";
        description = ''
          The name of the check's category, a category declared in
          `caisson.checkCategories`. A check that sets a `derivation` names
          its category. An annotation that leaves it null keeps the
          category that the check it annotates has.
        '';
      };
      description = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "the jellyfin data migrates from the last confirmed release to the pinned release";
        description = ''
          A clause that completes "which checks this:" and says what the
          check checks. It begins in lowercase and has no final period.
        '';
      };
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        example = false;
        description = ''
          Whether the check is a check of the configuration. A check with
          `enable = false` stays in the manifest's `checks` record with
          the definition that turned it off, and it is not gathered. A
          configuration that has no check enabled for a system has the
          check `evaluation` for that system.
        '';
      };
    };
  };

  # A category of checks, an entry of `caisson.checkCategories`.
  checkCategory = lib.types.submodule {
    options = {
      description = lib.mkOption {
        type = lib.types.str;
        example = "The machine boots on the hardware it is declared for.";
        description = "A sentence saying what the category's checks check.";
      };
      volatile = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          Whether a check in the category has a result that depends on
          something outside the build, such as a network, a service, or
          a piece of hardware. A check in a volatile category has a
          fixed-output derivation, the kind of derivation that Nix lets
          use the network, and its output is a pass marker.
          `lib.caisson.mkVolatileCheck` builds it from the program the
          check runs. The check record of a top configuration refuses a check
          in a volatile category, when its `volatile` field is forced, if
          the `drvAttrs` of its derivation declare no `outputHash`.
        '';
      };
    };
  };

  # A stage, an entry of `caisson.checkStages`.
  checkStage = lib.types.submodule {
    options = {
      description = lib.mkOption {
        type = lib.types.str;
        example = "The checks pass that a pull request builds before it merges.";
        description = "A sentence saying what the checks the stage selects establish.";
      };
      select = lib.mkOption {
        type = lib.types.functionTo lib.types.bool;
        example = lib.literalExpression ''entry: entry.category != "vm"'';
        description = ''
          The function that says whether the stage selects a check. It
          receives an entry of the check record, `checkRecord` in the
          top configuration's manifest, and returns true for a check the stage
          selects.
        '';
      };
    };
  };

  # The manifest type: structural, checked on the export side only.
  # A producer validates the manifest it publishes in its CI;
  # consumers assume shape.
  manifest = lib.mkOptionType {
    name = "caissonManifest";
    description = "caisson lib manifest ({ dependencies, root, modules, libOverlays, defaultEcosystemSrc, projects, systems })";
    descriptionClass = "noun";
    check =
      v:
      builtins.isAttrs v
      && builtins.isAttrs (v.dependencies or null)
      && ((v.root or null) == null || (builtins.isAttrs v.root && v.root ? outPath))
      && builtins.isAttrs (v.defaultEcosystemSrc or { })
      && builtins.isAttrs (v.projects or { })
      && (
        (v.systems or null) == null
        || (builtins.isList v.systems && builtins.all builtins.isString v.systems)
      )
      && builtins.isAttrs (v.modules or null)
      && builtins.all builtins.isAttrs (builtins.attrValues v.modules)
      && builtins.isAttrs (v.configs or { })
      && builtins.all builtins.isAttrs (builtins.attrValues (v.configs or { }))
      && builtins.isAttrs (v.libOverlays or null);
  };

}
