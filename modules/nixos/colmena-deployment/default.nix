# SPDX-License-Identifier: MIT
#
# A NixOS module for a NixOS configuration that colmena deploys. It
# declares colmena's `deployment` options, the settings of a node that
# colmena uses: its address, its tags and the keys its services need.
# It also imports colmena's modules that act on those settings: the
# assertions on them and the services that install the keys.
#
# The default module of the `caisson-colmena` class adds this module to
# the nearest NixOS configurations nested in a caisson-colmena
# configuration, its nodes. A NixOS
# configuration that is also deployed some other way, and sets these
# options, imports this module itself.
#
# colmena's `deploymentOptions` takes the node's name as a module
# argument, and `deployment.targetHost` defaults to it. A NixOS
# configuration has no such argument, so this module passes `null`, and
# defines `deployment.targetHost` as the node's
# `networking.fqdnOrHostName` at `mkDefault` priority. The node
# `nas-1` has the target host `nas-1`, and the node `db.example.org`
# has the target host `db.example.org`, since its host name is `db`
# and its domain `example.org`. A node published under a name that
# names its parent too, such as `a/web`, has the target host `web`. A
# node evaluated without NixOS's networking module has the name it is
# declared under as its target host. A definition of
# `deployment.targetHost` in a module of the node replaces the default,
# and `null` there leaves the node to local deployment, as it does in
# colmena.
#
# The colmena source is the source of the caisson-colmena configuration
# that the node is nested in, which that configuration's `ecosystemSrc`
# selects, so these options match the colmena that builds the hive.
# That configuration checks the source. A NixOS configuration nested in
# no caisson-colmena configuration takes the source the composition
# declares or pins under the name `colmena`, from the NixOS
# configuration's library.
{ ... }:
{
  config,
  lib,
  options,
  ...
}:
let
  # The caisson-colmena configuration the node is nested in, or null.
  deploying = lib.caisson-core.evalManifest.nearest.caisson-colmena or null;

  found = lib.caisson-core.ecosystemSrc "colmena";

  ecosystem = {
    name = "colmena";
    context = "caisson's `colmena-deployment` NixOS module";
    # The source this record resolves comes from the composition
    # alone.
    argument = null;
    holds = [ ];
    publishes =
      builtins.map
        (module: [
          "nixosModules"
          module
        ])
        [
          "deploymentOptions"
          "assertionModule"
          "keyChownModule"
          "keyServiceModule"
        ];
  };

  src =
    if deploying != null then
      deploying.outputs.ecosystemSrc
    else if found == null then
      throw ''
        caisson's `colmena-deployment` NixOS module needs the colmena source.
        Return a `colmena` from the `defaultEcosystemSrc` function of the mkLib
        call, or pin a source named `colmena` in the `dependencies` passed to
        mkLib.
      ''
    else
      lib.caisson.integrations.resolveEcosystemSrc ecosystem { };

  # The refusal of a source of the wrong kind, which refuses this NixOS
  # configuration alone (`refusalModule`), or null.
  refusal =
    if deploying != null || found == null then
      null
    else
      lib.caisson.integrations.ecosystemSrcRefusalOf ecosystem { };

  upstream = src.nixosModules.deploymentOptions;

  # `deploymentOptions` with `name` passed as `null`. The module system
  # passes a module the arguments its pattern names, so the wrapper has
  # the pattern of upstream's module without `name`.
  deploymentOptions = lib.setFunctionArgs (args: upstream (args // { name = null; })) (
    builtins.removeAttrs (lib.functionArgs upstream) [ "name" ]
  );
in
{
  _file = "caisson:colmena-deployment";
  imports =
    if refusal != null then
      [ (lib.caisson.integrations.refusalModule refusal) ]
    else
      [
        deploymentOptions
        src.nixosModules.assertionModule
        src.nixosModules.keyChownModule
        src.nixosModules.keyServiceModule
      ];
  config.deployment.targetHost = lib.mkDefault (
    if options ? networking.fqdnOrHostName then
      config.networking.fqdnOrHostName
    else
      lib.caisson-core.evalManifest.name or null
  );
}
