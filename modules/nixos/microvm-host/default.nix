# SPDX-License-Identifier: MIT
#
# A NixOS module for a NixOS configuration, called the host below, that
# runs the microvm.nix guests nested in the host. A host selects it by
# name, as `microvm-host`, or as `caisson/microvm-host` in a flake that lists caisson in `projects`.
#
# It imports microvm.nix's `host` module and defines
# `microvm.vms.<guest>` for every guest that belongs to the host. The
# guests are the NixOS configurations nested in the host's
# caisson-microvm configurations and the NixOS configurations of the
# microvm integration nested in the host. This module tells those from
# other NixOS configurations by their output `runner`. A guest belongs
# to the host when no other NixOS configuration is between the guest and
# the host (`lib.caisson.integrations.belongsHere`), so a guest nested in
# another guest belongs to that other guest. Each guest is taken from
# the configurations the host exports, so the host's
# `caisson.exported.<integration>` selectors decide which guests it
# runs. A guest is named in `microvm.vms` after its attribute name in
# its parent, such as `web` for `caisson.children.nixos.web`.
#
# For each guest, `evaluatedConfig` is caisson's evaluation of the
# guest, the configuration published as `nixosConfigurations.<guest>`.
# A guest of a caisson-microvm configuration gets `autostart` and
# `restartIfChanged` from that configuration. A guest of the microvm
# integration keeps the default `autostart` of microvm.nix and gets
# `restartIfChanged` true. These are at `mkDefault` priority, so a host
# module that sets them replaces them. The host refuses microvm.nix's
# `config` and `flake` forms for these names, since each evaluates the
# guest a second way. microvm.nix's host module turns `microvm.vms`
# into the units `microvm@<guest>.service` and the working directories
# of the guests under `microvm.stateDir`.
#
# The module takes the guests from the full evaluation of the host. The
# guests get the result of the childless evaluation of the host, and
# there the host has no guests.
#
# microvm.nix's host module is imported from the source the
# composition declares or pins under the name `microvm`. A guest runs on
# the microvm.nix source its configuration resolved: the source of its
# caisson-microvm configuration, or the `microvmSrc` of a guest of the
# microvm integration. The host refuses a guest whose source differs
# from the host module's source, so a guest's guest module and the host
# module come from the same microvm.nix. The host's imports cannot use
# the guests, because the guests are taken from the evaluation that those
# imports are part of.
{ ... }:
{
  config,
  lib,
  ...
}:
let
  manifest = lib.caisson-core.evalManifest;
  integrations = lib.caisson.integrations;

  context = "caisson's `microvm-host` NixOS module";

  found = lib.caisson-core.ecosystemSrc "microvm";

  ecosystem = {
    name = "microvm";
    inherit context;
    # The source this module resolves comes from the composition
    # alone.
    argument = null;
    holds = [ "nixos-modules/host/default.nix" ];
  };

  src =
    if found == null then
      throw ''
        ${context} needs the microvm.nix source.
        Return a `microvm` from the `defaultEcosystemSrc` function of the mkLib
        call, or pin a source named `microvm` in the `dependencies` passed to
        mkLib.
      ''
    else
      integrations.resolveEcosystemSrc ecosystem { };

  # The refusal of a source of the wrong kind, which refuses this NixOS
  # configuration alone (`refusalModule`), or null.
  refusal = if found == null then null else integrations.ecosystemSrcRefusalOf ecosystem { };

  # Whether a configuration that this NixOS configuration exports
  # is nested in a caisson-microvm configuration of this NixOS
  # configuration.
  inCaissonMicrovm =
    entry: builtins.any (segment: segment.type == "caisson-microvm") (lib.init entry.path);

  # Whether a configuration that this NixOS configuration exports
  # is a guest of it, evaluated for its system: a NixOS configuration
  # nested in a caisson-microvm configuration of this NixOS
  # configuration, or a NixOS
  # configuration the microvm integration evaluated, the only kind that
  # publishes a `runner`.
  isGuest =
    entry:
    entry.integration == "nixos"
    && (entry.manifest.type or null) == "nixos"
    && (entry.system or null) == (manifest.system or null)
    && integrations.belongsHere "nixos" entry
    && (inCaissonMicrovm entry || entry.manifest.outputs ? runner);

  # How the host starts a guest.
  startOf =
    entry:
    if inCaissonMicrovm entry then
      entry.manifest.nearest.caisson-microvm.outputs.start
    else
      {
        autostart = null;
        restartIfChanged = true;
      };

  # The microvm.nix source a guest runs on: the source of its
  # caisson-microvm configuration, or the `microvmSrc` of a guest of the
  # microvm integration.
  sourceOf =
    entry:
    if inCaissonMicrovm entry then
      entry.manifest.nearest.caisson-microvm.outputs.ecosystemSrc
    else
      entry.manifest.outputs.microvmSrc;

  entries =
    if manifest == null || manifest.childless then
      [ ]
    else
      builtins.filter isGuest config.caisson.exports.configurations;

  nameOf = entry: (lib.last entry.namePath).name;

  names = builtins.map nameOf entries;

  repeated = builtins.filter (
    name: builtins.length (builtins.filter (other: other == name) names) > 1
  ) (lib.unique names);

  # The guests of the host, by name.
  guests =
    if repeated != [ ] then
      throw ''
        caisson's `microvm-host` NixOS module names each guest after its attribute
        name in its parent, and more than one guest of this host is declared as
        ${lib.concatMapStringsSep ", " (name: "`${name}`") repeated}.
      ''
    else
      builtins.listToAttrs (
        builtins.map (entry: {
          name = nameOf entry;
          value = {
            inherit (entry.manifest) value;
            start = startOf entry;
            src = sourceOf entry;
          };
        }) entries
      );
in
{
  _file = "caisson:microvm-host";

  imports =
    if refusal != null then
      [ (integrations.refusalModule refusal) ]
    else
      [ "${src}/nixos-modules/host" ];

  config = {
    microvm.vms = builtins.mapAttrs (
      _name: guest:
      {
        evaluatedConfig = guest.value;
        restartIfChanged = lib.mkDefault guest.start.restartIfChanged;
      }
      // (
        if guest.start.autostart == null then { } else { autostart = lib.mkDefault guest.start.autostart; }
      )
    ) guests;

    assertions =
      builtins.map (name: {
        assertion = config.microvm.vms.${name}.config == null && config.microvm.vms.${name}.flake == null;
        message = ''
          The guest `${name}` of this host is a configuration nested in this host, and
          caisson's `microvm-host` NixOS module gives microvm.nix its evaluation result as
          `microvm.vms.${name}.evaluatedConfig`. Leave `microvm.vms.${name}.config`
          and `microvm.vms.${name}.flake` unset.
        '';
      }) (builtins.attrNames guests)
      ++ builtins.map (name: {
        assertion = toString guests.${name}.src == toString src;
        message = ''
          The guest `${name}` of this host runs on the microvm.nix source
          `${toString guests.${name}.src}`, and ${context} imports microvm.nix's
          host module from `${toString src}`, the source the composition declares or
          pins under the name `microvm`. Give the guest that source, or return the
          guest's source as `microvm` from the `defaultEcosystemSrc` function of the
          mkLib call.
        '';
      }) (builtins.attrNames guests);
  };
}
