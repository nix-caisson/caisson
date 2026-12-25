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
Every part is a module registered in its class. The aspect ties those
modules together. A project registers the aspect `gaming` in the class
generic, and each part as a module of the same name in its class:

```
modules/generic/gaming/default.nix        the aspect, written with mkAspect
modules/nixos/gaming/default.nix          its NixOS part
modules/homeManager/gaming/default.nix    its home-manager part
```

```nix
# modules/generic/gaming/default.nix
{ closure-lib, ... }:
closure-lib.caisson.denish.mkAspect {
  nixos = closure-lib.caisson.modules.nixos.gaming;
  homeManager = closure-lib.caisson.modules.homeManager.gaming;
}
```

Each part is named through `closure-lib.caisson.modules.<class>.<name>`.
`mkAspect` refuses a part that is not a registered module of its class,
and the error names the class.

A module of the class generic may be imported in a configuration of any
class. Imported in a configuration, the aspect imports the part of the
class of that configuration. In a configuration of the class nixos,
darwin or systemManager, it also adds the homeManager part and the hjem
part to `caisson.forChildren.extraDefaultModuleImports` of their
classes. The aspect reads the class of the configuration from the
`_class` argument of its modules. The evaluation of every caisson
integration gives its modules the class of the integration as
`_class`. An evaluation that gives its modules no class refuses the
aspect, and the error names the configuration. A NixOS configuration
selects the aspect from the generic registry:

```nix
lib.caisson.nixos.mkConfiguration {
  extraModuleImports = lib: [ lib.caisson.modules.generic.gaming ];
}
```

The selection record of the NixOS configuration shows the aspect as
`modules.generic.gaming`. Every home-manager configuration nested in
that NixOS configuration then gets the home-manager part with its
default. Its selection record shows the part with the name path of the
NixOS configuration as its level and `modules/generic/gaming` as its
file. A home-manager configuration that passes `moduleImports` does not
get it.

The same aspect with a `darwin` part, registered as
`modules/darwin/gaming`, gives its home-manager part to the
home-manager configurations nested in a nix-darwin configuration that
selects it. With a `systemManager` part, registered as
`modules/systemManager/gaming`, it gives that part to a system-manager
configuration that selects it, and its home-manager and hjem parts to
the home-manager and hjem configurations nested in that system-manager
configuration.

A consumer that lists the project selects the aspect as
`modules.generic."<project>/gaming"`. The parts come from the registry of the
project, since the aspect reads them through `closure-lib`.

## The features of den and how they map

| den | caisson with `denish` |
|---|---|
| An aspect, `den.aspects.<name>`, with a module per class (`nixos`, `darwin`, `homeManager`, `hjem`, ...) | `mkAspect` registered under the name in the class generic, with each part registered under the name in its class. |
| An entry of `den.hosts` includes an aspect (`den.aspects.<name>.includes`) | A NixOS configuration selects the aspect: `extraModuleImports = lib: [ lib.caisson.modules.generic.gaming ]`. |
| An entry of `den.hosts` gives the `homeManager` part of an aspect to its users | The aspect adds the part through `caisson.forChildren.extraDefaultModuleImports.homeManager`. |
| `includes` between aspects | A part imports another registered module or aspect through `imports`, read from `closure-lib.caisson.modules`. |
| `den.default` and `den.schema.<kind>.includes`, aspects that every entry of `den.hosts` or user takes | A level adds the aspect to the default of a class with `caisson.forChildren.extraDefaultModuleImports.<class>`, or with `caisson.forNearestChildren` for the nearest configurations of the class. The `default` module of a class that a project registers adds it for every consumer. |
| `excludes`, removing an aspect from a subtree | A configuration that passes `moduleImports` replaces its default, which drops the aspect and its parts. |
| `den.hosts.<system>.<name>.users.<user>` | NixOS, nix-darwin and system-manager configurations, and their child home-manager or hjem configurations. The systems are those of the level the configuration is declared at (`caisson.forChildren.systems`). |
| `den.homes`, home-manager configurations outside `den.hosts` | A home-manager configuration declared outside any NixOS configuration. It selects the home-manager part, or the aspect, which imports that part. |
| Batteries (`den.batteries`, ready-made aspects) | Modules a project registers, selected by name. The `nixos-parent` module of caisson already gives a home-manager configuration nested in a NixOS configuration its account and Nix. |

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
  child configuration gets the result of the childless evaluation
  of its parent and does not define its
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
  `den.policies`). A value that configurations share is a lib overlay
  entry, or an option of the configuration they are nested in.
