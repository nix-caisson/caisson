# SPDX-License-Identifier: MIT
#
# A home-manager module for a home-manager configuration that is
# nested in a NixOS configuration. It sets the options of the
# home-manager configuration that come from the NixOS configuration.
#
# home-manager has a NixOS module that embeds home-manager
# configurations in a NixOS configuration. For each home-manager
# configuration, that module sets a few options of the home-manager
# configuration from the NixOS configuration: the home directory and
# the user ID from the account the NixOS configuration declares, and
# the Nix package the NixOS configuration runs. caisson does
# not use that NixOS module. A home-manager configuration nested in a
# NixOS configuration is a caisson configuration, and this
# module gives it the same settings.
#
# A NixOS configuration adds this module to the modules that the
# home-manager configurations declared in it import by default,
# directly or through structural configurations.
# caisson's `default` NixOS module does that, through
# `caisson.forDirectChildren`. A home-manager configuration that passes
# `moduleImports` selects its modules itself, and gets this module only
# if it lists it. A system-manager configuration does the same with
# this file.
#
# The module reads the NixOS or system-manager configuration through
# the manifest of the home-manager configuration, so it can only be
# imported by a home-manager configuration that has a NixOS or
# system-manager configuration above it.
{ ... }:
# `lib` is the library of the home-manager configuration, and `config`
# holds the evaluated options of the home-manager configuration.
{
  lib,
  config,
  options,
  ...
}:
let
  # The evaluated options of the nearest NixOS or system-manager
  # configuration above the home-manager configuration. The home-manager
  # configuration gets the result of the childless evaluation of that
  # NixOS or system-manager configuration. That result leaves out the
  # configurations nested in the NixOS or system-manager configuration.
  # The home-manager configuration is one of those nested configurations,
  # so it cannot get an evaluation result that includes it.
  parentConfig =
    (lib.caisson.integrations.nearestOf [
      "nixos"
      "system-manager"
    ] lib.caisson.evalManifest).value.config;

  # The account of the user of the home-manager configuration, when the
  # NixOS configuration declares one in `users.users`. It is null when
  # the NixOS configuration declares no such account. That is the case
  # for an
  # account that systemd-homed manages. It is also null in a NixOS
  # configuration that has no `users` options, which the nixos-minimal
  # integration can produce.
  account = (parentConfig.users.users or { }).${config.home.username} or null;
in
{
  options.caisson.useUserPackages = lib.mkOption {
    type = lib.types.bool;
    default = false;
    example = true;
    description = ''
      This option makes the NixOS configuration install this
      home-manager configuration's packages in
      `/etc/profiles/per-user/<user>`, so they change with each system
      switch.

      A home-manager configuration declares the option when it imports
      `caisson/nixos-parent`, which a home-manager configuration declared
      in a NixOS or system-manager configuration imports by default.

      When it is false, the home-manager activation installs the
      packages, `home.path`, into a Nix profile in the home directory,
      `~/.nix-profile`. The activation runs as the user, and it can
      write the home directory only while the home directory is mounted
      and unlocked. On a computer whose home directories are encrypted,
      or managed by systemd-homed, that is only while the user is logged
      in. A switch to the NixOS configuration then changes the packages
      on the next login.

      When it is true, the NixOS configuration builds
      `/etc/profiles/per-user/<user>` from `home.path` as part of the
      system. Every switch to the NixOS configuration changes the
      packages, whether the user is logged in or not. NixOS puts
      `/etc/profiles/per-user/$USER` on the `PATH` of every login shell:

      ```nix
      { lib, ... }:
      {
        services.homed.enable = true;

        caisson.home-manager.activation.usersDeclaredElsewhere = [ "alice" ];

        caisson.children.home-manager = {
          alice = lib.caisson.home-manager.mkConfiguration {
            configModule = {
              home.homeDirectory = "/home/alice";
              home.stateVersion = "25.11";
              caisson.useUserPackages = true;
            };
          };
        };
      }
      ```

      The `home-manager.useUserPackages` option, which home-manager adds
      to NixOS, does the same for every home-manager configuration it
      embeds. The caisson option sets
      `submoduleSupport.externalPackageInstall` in a single home-manager
      configuration, and the NixOS configuration installs `home.path`
      for that home-manager configuration.

      With the option set, the home-manager commands show this:

      | Command | What it shows or does |
      | --- | --- |
      | `home-manager generations` | the generations of the home-manager profile in the home directory, as without the option; the activation records a generation each time it activates a new version |
      | `home-manager switch` | links the files of the version it builds and records its generation; the packages of that version are installed for the user on the next switch to the NixOS configuration. When that version is the version the NixOS configuration activated, it activates the same generation and warns of nothing. When its `home.path` differs from the `home.path` the NixOS configuration installed, the activation prints a warning that the `packages` profile holds another version (see [`caisson.drift.warn`](#caissondriftwarn)) |
      | `home-manager expire-generations` | removes generations of the home-manager profile; the packages are kept by the system generations |
      | `home-manager news` | the news of the home-manager configuration, as without the option |
      | `home-manager packages` | nothing, and it exits with status 1, because it looks for `home-manager-path` in `~/.nix-profile` |

      The first activation with the option set removes
      `home-manager-path` from `~/.nix-profile`, which an earlier
      activation installed there.

      A system-manager configuration refuses a home-manager
      configuration that sets this option. `topside profile list` prints
      where the profiles for a home-manager configuration are and what
      sets each.
    '';
  };

  config = lib.mkMerge [
    {
      # home-manager reads this option to tell that the home-manager
      # configuration is activated by its parent configuration.
      submoduleSupport.enable = true;
      # When it is false, the activation of the home-manager
      # configuration installs the packages of the home-manager
      # configuration into a profile in the home directory. When it is
      # true, the NixOS configuration installs them (`caisson.useUserPackages`).
      submoduleSupport.externalPackageInstall = config.caisson.useUserPackages;
    }

    # The home-manager configuration is activated with the Nix that the
    # NixOS or system-manager configuration runs. A NixOS configuration
    # from the nixos-minimal integration may have no `nix` options, and
    # then the home-manager configuration keeps the settings it has.
    (lib.mkIf (parentConfig ? nix) {
      nix.enable = parentConfig.nix.enable;
      nix.package = lib.mkIf parentConfig.nix.enable parentConfig.nix.package;
    })

    # The home directory and the user ID come from the account, when
    # the NixOS configuration declares the account. A home-manager
    # configuration whose account the NixOS configuration does not
    # declare sets its home directory itself. The NixOS configuration
    # refuses such a home-manager configuration unless it lists the
    # user in `caisson.home-manager.activation.usersDeclaredElsewhere`
    # (caisson's `home-manager-activation` module).
    (lib.mkIf (account != null) {
      home.homeDirectory = account.home;
      home.uid = lib.mkIf (account.uid != null) account.uid;
    })

    # home-manager leaves its command-line program out of a
    # home-manager configuration that has `submoduleSupport.enable` set.
    # The program is how the user activates the home-manager
    # configuration by hand, with `home-manager switch`, so it is put
    # back. A home-manager configuration evaluated with home-manager's
    # minimal module list has the program only where it imports
    # `programs/home-manager.nix`.
    (lib.mkIf (options.programs ? home-manager && config.programs.home-manager.enable) {
      home.packages = [ config.programs.home-manager.package ];
    })
  ];
}
