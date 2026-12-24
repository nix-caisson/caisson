# Aspects: the `denish` lib overlay

[den](https://github.com/denful/den) organizes a Nix configuration
around aspects. An aspect is a name with a module per class. An entry of
`den.hosts` takes the parts of the aspects it includes for itself and
for the users declared in it. caisson's lib overlay `denish` gives caisson
configurations the same shape with the options caisson already has.
This page lists the features of den it provides, how each maps onto
caisson, and the features it leaves out.

## Enabling it

`denish` is registered among the lib overlays of caisson, and caisson's
`default` entry does not import it. A composition that lists caisson in
`projects` has it in its registry and composes it once a selection
names it:

```nix
extraLibOverlayImports = lib: [ lib.caisson-core.libManifest.libOverlays."caisson/denish" ];
```

The selection puts `lib.caisson.denish.mkAspect` in the library of the
composition and of every configuration nested in it.

## What `mkAspect` does

`mkAspect` takes the parts of an aspect by class and returns a module.
A project registers the aspect `gaming` as a NixOS module, and its
home-manager part as a home-manager module of the same name:

```
modules/nixos/gaming/default.nix          the aspect, written with mkAspect
modules/homeManager/gaming/default.nix    its home-manager part
```

```nix
# modules/nixos/gaming/default.nix
{ closure-lib, ... }:
closure-lib.caisson.denish.mkAspect {
  nixos =
    { ... }:
    {
      programs.steam.enable = true;
    };
  homeManager = closure-lib.caisson.modules.homeManager.gaming;
}
```

A part of the class nixos, darwin or systemManager is a module. A part
of the class homeManager or hjem is a module registered in that class,
since the default selection of a class holds registered modules.

Imported in a configuration, the module imports the part of the class
of that configuration. In a configuration of the class nixos, darwin or
systemManager, it also adds the homeManager part and the hjem part to
`caisson.forChildren.extraDefaultModuleImports` of their classes. A
NixOS configuration selects the aspect like any NixOS module:

```nix
lib.caisson.nixos.mkConfiguration {
  extraModuleImports = lib: [ lib.caisson.modules.nixos.gaming ];
}
```

Every home-manager configuration declared inside that NixOS
configuration then gets the home-manager part with its default. Its
selection record shows the part with the name path of the NixOS
configuration as its level and `modules/nixos/gaming` as its file. A
home-manager configuration that passes `moduleImports` does not get it.

The same aspect registered as a nix-darwin module, with a `darwin`
part, gives its home-manager part to the home-manager configurations
declared inside a nix-darwin configuration. Registered as a
system-manager module, with a `systemManager` part, it gives its parts
to the home-manager and hjem configurations declared inside a
system-manager configuration.

A consumer that lists the project selects the aspect as
`modules."<project>/gaming"`. The parts come from the registry of the
project, since the aspect reads them through `closure-lib`.

## The features of den and how they map

| den | caisson with `denish` |
|---|---|
| An aspect, `den.aspects.<name>`, with a module per class (`nixos`, `darwin`, `homeManager`, `hjem`, ...) | `mkAspect` with a part per class, registered under the name in each parent class, with the home-manager and hjem parts registered under the name in their classes. |
| An entry of `den.hosts` includes an aspect (`den.aspects.<name>.includes`) | A NixOS configuration selects the aspect: `extraModuleImports = lib: [ lib.caisson.modules.nixos.gaming ]`. |
| An entry of `den.hosts` gives the `homeManager` part of an aspect to its users | The aspect adds the part through `caisson.forChildren.extraDefaultModuleImports.homeManager`. |
| `includes` between aspects | A part imports another registered module or aspect through `imports`, read from `closure-lib.caisson.modules`. |
| `den.default` and `den.schema.<kind>.includes`, aspects that every entry of `den.hosts` or user takes | A level adds the aspect to the default of a class with `caisson.forChildren.extraDefaultModuleImports.<class>`, or with `caisson.forNearestChildren` for the nearest configurations of the class. The `default` module of a class that a project registers adds it for every consumer. |
| `excludes`, removing an aspect from a subtree | A configuration that passes `moduleImports` replaces its default, which drops the aspect and its parts. |
| `den.hosts.<system>.<name>.users.<user>` | NixOS, nix-darwin and system-manager configurations, and their child home-manager or hjem configurations. The systems are those of the level the configuration is declared at (`caisson.forChildren.systems`). |
| `den.homes`, home-manager configurations outside `den.hosts` | A home-manager configuration declared outside any NixOS configuration. It selects the home-manager part, or the aspect, which imports that part. |
| Batteries (`den.batteries`, ready-made aspects) | Modules a project registers, selected by name. The `nixos-parent` module of caisson already gives a home-manager configuration inside a NixOS configuration its account and Nix. |

## What it leaves out

- **Parametric aspects**, an aspect as a function of `{ host, user }`
  that den calls once per entry of `den.hosts` or user. A module of a caisson
  configuration reads where it is declared from
  `lib.caisson-core.evalManifest`, through `name` and
  `nearest.<integration>`. A home-manager part that needs the name of
  the NixOS configuration reads
  `lib.caisson-core.evalManifest.nearest.nixos.name`, so `denish` adds
  no calling convention.
- **Contributions from a user to its entry of `den.hosts`**
  (`provides.to-hosts`). A
  configuration declared inside another reads the result of the
  childless evaluation of that configuration and does not define its
  options. A home-manager configuration therefore cannot add NixOS
  modules to its parent NixOS configuration.
- **`provides` and nested aspects** (`den.aspects.foo.bar`). A registry
  name is flat. A project names related aspects `foo-bar` and registers
  each.
- **Aspects given down from a structural or flake-parts level.** The
  aspect gives its parts to the child configurations of a
  configuration of the class nixos, darwin or systemManager. A
  structural level that wants a part in its child configurations adds
  the part through `caisson.forChildren` or
  `caisson.forNearestChildren`.
- **Attributes, pipes and policies** (`den.attributes`,
  `den.policies`). A value that several configurations read is a lib
  overlay entry or an option of the configuration they are declared
  inside.
