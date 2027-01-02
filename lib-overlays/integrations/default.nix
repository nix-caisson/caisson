# SPDX-License-Identifier: MIT
#
# What an integration is written from: the functions every integration
# overlay shares, under `lib.caisson.integrations`. Each integration
# imports this overlay by key, so composing any of them composes
# this, and takes the functions through `final`. `mkIntegration` and
# `mkAltIntegration` generate an integration from its declaration
# (design section 8) out of these pieces.
#
#   mkEvaluation         a helper that composes an evaluator call from
#                        `compose` and `evaluate`. No integration uses
#                        it. Every integration's entry points take
#                        caisson-shaped arguments, drawn from
#                        configModule, moduleImports,
#                        extraModuleImports, excludedDefaultModuleImports,
#                        tags, extraTags, excludedDefaultTags,
#                        defaultPkgs, and ecosystemSrc as the
#                        integration needs them, plus the few of its
#                        ecosystem (a package config takes no tags),
#                        and compose the
#                        evaluator's call from them. Nothing else is forwarded: an
#                        evaluator argument handed in directly would be
#                        silently overwritten, silently dropped, or
#                        surface as a conflict deep inside the
#                        evaluator. The `...WithEcosystemArgs` variant of
#                        each entry point is the way to the evaluator's
#                        full surface: the same arguments plus
#                        `ecosystemArgs`, merged over the composed call
#                        verbatim, last. Its special arguments are the
#                        one exception (`ecosystemSpecialArgsOf`): they
#                        join those caisson supplies, and a name caisson
#                        supplies is refused.
#
#                        The signature is the pattern of the entry
#                        point. An entry point is a function of an
#                        attribute set pattern with no `...`, so Nix
#                        matches the call against the pattern before any
#                        of the body exists: a missing or unexpected
#                        argument is Nix's error, named after the
#                        entry point and raised at the call site, with
#                        no frame of the composition or the evaluator
#                        above it. The pattern names every argument the
#                        entry point takes and marks the optional arguments
#                        with `? null`; the composition supplies the
#                        value of an omitted argument, so the pattern
#                        binds `@args` and hands the call on as it came.
#                        `builtins.functionArgs` returns the signature
#                        back as data.
#   resolveEcosystemSrc  the layered ecosystem-source resolution:
#                        caisson-core's `resolve` (the explicit
#                        argument, then the `<name>` that the
#                        `defaultEcosystemSrc` function of the mkLib
#                        call returns, then the pinned
#                        source with exactly the declared name), with
#                        the miss interpreted here, where the
#                        integration has the context for the message; the resolver
#                        itself never formats a message, because a miss
#                        is the plain value null. The declarations and
#                        dependencies are taken from the manifest the
#                        caller passes: a configuration passes its own
#                        manifest, which records the dependencies the
#                        configurations it is declared inside add, and
#                        what is declared on the lib itself (its
#                        package configs and library entries) uses
#                        the manifest of the lib, the default. A
#                        manifest-less composition resolves only the
#                        explicit argument.
#   coreModules          the selections every integration draws
#   defaultModuleImports from the registry of its class, by entry name:
#                        every entry named `core` (the local `core` and
#                        a consumed project's `<project>/core`) is the
#                        framework module of the class, forced into
#                        the modules of every configuration of the
#                        class before anything the configuration
#                        selects; every entry named `default`,
#                        likewise, is the default default, what
#                        `moduleImports` selects when the
#                        configuration names nothing. Any project a
#                        composition lists may register either, for any
#                        class: a `core` is the big hammer, for a module
#                        the class cannot function without; a `default`
#                        is what the project gives every configuration
#                        of the class unless it selects otherwise.
#   frameworkModules     the framework module of a class, forced into
#                        the modules of every configuration of the
#                        class: the core of caisson
#                        itself for the class, which declares the
#                        manifest, the options that declare child
#                        configurations and `caisson.exports`, followed by
#                        `coreModules` of the registry.
#   mkModuleConfiguration
#                        a configuration that is a module evaluation,
#                        from the evaluator step of an integration.
#                        Configurations of any integration can be
#                        nested in a module configuration: the
#                        configurations its modules declare are its
#                        children, and it exports to its parent
#                        those it selects.
#
# The functions live in the files beside this one, by subject:
#
#   activation.nix            the activation of home configurations and
#                             their profiles
#   checks.nix                the checks of a configuration and of a
#                             top configuration, and the check record
#   dependency-record.nix     the dependency record of a configuration
#   display.nix               how messages and the record write files,
#                             positions, paths, and code
#   ecosystem-sources.nix     the ecosystem source of a configuration
#   evaluator-args.nix        the evaluator call of an entry point
#   integration.nix           the constructors of an integration, its
#                             types, and the `caisson.children` options
#   module-configuration.nix  `mkModuleConfiguration`
#   pkg-sets.nix              the package sets of a configuration and
#                             the package set placeholder
#   publication.nix           what a configuration exports and what a
#                             top configuration publishes
#   record.nix                the declaration events, additions, and
#                             namespaces of a configuration
#   refusals.nix              refusal modules and the deferred option
#                             check
#   registries-check.nix      the check `registries`
#   selection.nix             the selection of registered modules
#   check-ecosystem-src.nix   the check of an ecosystem source
#
# Each file in `files` below is a function of
# `{ final, closure-lib, h }` that returns an attribute set of
# functions. check-ecosystem-src.nix is not among them. It is a
# function of the source and what to check, and it uses builtins
# alone. ecosystem-sources.nix and the nixpkgs-lib entry import it
# directly, so the nixpkgs-lib entry can apply it before a library
# exists. `h` is the attribute set of the functions
# of every file, and a file takes every function it uses from `h`,
# including the functions of the same file. The names of the set a file
# returns do not depend on `h`, so `h` can be built from the files that
# take it.
{ closure-lib, mkLibOverlay, ... }:
{

  # These functions use `builtins`, the list, attribute set, string and
  # function helpers of caisson-core (`caisson-core.lists` and its
  # neighbours), and functions of the library of nixpkgs that they
  # take from the composed library, such as `splitString`, `hasPrefix`,
  # and `escapeShellArg`. So this overlay imports the library of
  # nixpkgs by the key `nixpkgs-lib`, and a library that holds it needs
  # a source for that library, the `nixpkgs-lib` of its dependencies.
  # It also imports the names of the framework under `lib.caisson`, so
  # a library that holds an integration holds those names.
  imports = [
    ((mkLibOverlay ../nixpkgs-lib) // { key = "nixpkgs-lib"; })
    ((mkLibOverlay ../framework) // { key = "framework"; })
  ];

  overlay =
    final: prev:
    let

      files = [
        ./activation.nix
        ./checks.nix
        ./dependency-record.nix
        ./display.nix
        ./ecosystem-sources.nix
        ./evaluator-args.nix
        ./integration.nix
        ./module-configuration.nix
        ./pkg-sets.nix
        ./publication.nix
        ./record.nix
        ./refusals.nix
        ./registries-check.nix
        ./selection.nix
      ];

      h = builtins.foldl' (
        functions: file: functions // import file { inherit final closure-lib h; }
      ) { } files;

    in
    {
      caisson = (prev.caisson or { }) // {
        # The option types that caisson's core module declares its
        # options with (modules/generic/caisson/types.nix), built on the
        # nixpkgs library that this library holds.
        types =
          ((prev.caisson or { }).types or { })
          // import ../../modules/generic/caisson/types.nix { lib = final; };
        integrations = ((prev.caisson or { }).integrations or { }) // {
          inherit (h)
            checkCategoryRecordOf
            checkDeclarationsOf
            checkNodesOf
            checkRecordOf
            checksOf
            checksOutputOf
            childrenOf
            classOfModule
            deferOptionCheck
            deferOptionCheckFollowing
            deferOptionCheckOf
            deferOptionCheckBeside
            pkgSetPlaceholder
            pkgSetPlaceholderWithLib
            pkgsArgumentModule
            modulesOverPkgSetPlaceholder
            moduleOverPkgSetPlaceholder
            isCaissonTop
            configurationTextOf
            uncheckedModule
            refusalModule
            refusalModuleRaising
            nixpkgsOptionsRefusalModule
            isRefusalModule
            raiseRefusal
            definitionCodeOf
            definitionFileOf
            definitionPositionOf
            showCode
            displayName
            declarationEventsOf
            ecosystemUnit
            inEcosystem
            exportedSelectionOf
            exportsOf
            entriesOf
            positionAt
            positionOf
            projectOfFile
            childrenModuleFor
            integrationsOfLib
            childrenModuleOfLib
            configurationClasses
            integrationsIn
            integrationsDeclaringIn
            nearestOf
            belongsHere
            recordOf
            rootChecksOf
            activatingAncestorOf
            profilesSetBySystemConfiguration
            systemConfigurationActivation
            markerFileName
            markerOf
            activatedByOf
            checkedAncestorsOf
            activatedApartOf
            checksMarkerOf
            driftCheckOf
            standaloneActivationOf
            safeName
            profileOf
            profileTopValue
            profilesActivatedBy
            profileClashAssertionOf
            profileFontDirsOf
            profileFontsConfOf
            mkEvaluation
            ecosystemSpecialArgsOf
            ecosystemArgsBeside
            evaluatedModulesOf
            publish
            publicationOf
            namedByPath
            topValue
            resolveEcosystemSrc
            ecosystemSrcRefusalOf
            selectedEcosystemSrc
            flakeSourceOf
            ecosystemAccountOf
            pkgSetAccountOf
            namespacesOf
            mkIntegration
            mkAltIntegration
            findsModuleByName
            configurationsOf
            typesOf
            typeOfFinalized
            frameworkModules
            configModuleOf
            inlineModuleFile
            showDefinitionFile
            caissonModule
            classCheckedModule
            mkModuleConfiguration
            moduleImportsOf
            named
            select
            selectionAccountOf
            showPath
            showNamePath
            pkgSetOf
            pkgSetsForSystem
            ;
          /**
            The entries named `core` in a class registry, which form the
            class's framework module. Each integration applies them
            to each evaluation of its class. See
            [Core and default](../concepts/module-classes.md#core-and-default).

            `coreModules` takes a class registry,
            `lib.caisson.modules.<class>`, and returns each entry named
            `core`: `core` and the `<project>/core` entry of each listed
            project. These are the keys that
            [`namedKeys`](lib-caisson.md#lib.caisson.namedKeys) gives over
            the manifest of the library that the function is taken from.
            An entry that a listed project re-exports, such as
            `<project>/<other>/core`, is not among them. `coreModules` is
            [`select "core"`](lib-caisson-integrations.md#lib.caisson.integrations.select).

            # Inputs

            `registry`

            : A class registry, such as `lib.caisson.modules.nixos`.

            # Type

            ```
            coreModules :: AttrSet -> [Module]
            ```
          */
          coreModules = h.select "core";
          /**
            The entries named `default` in a class registry, which form
            the class's default selection. An evaluation gets the
            default selection when it passes no `moduleImports`. See
            [Core and default](../concepts/module-classes.md#core-and-default).

            `defaultModuleImports` takes a class registry,
            `lib.caisson.modules.<class>`, and returns each entry named
            `default`: `default` and the `<project>/default` entry of each
            listed project, the keys that
            [`namedKeys`](lib-caisson.md#lib.caisson.namedKeys) gives. It
            is
            [`select "default"`](lib-caisson-integrations.md#lib.caisson.integrations.select).

            # Inputs

            `registry`

            : A class registry, such as `lib.caisson.modules.nixos`.

            # Type

            ```
            defaultModuleImports :: AttrSet -> [Module]
            ```
          */
          defaultModuleImports = h.select "default";
        };
      };
    };

}
