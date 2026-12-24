# SPDX-License-Identifier: MIT
# The flake of the project: its library carries the manifest of
# default.nix as the last phase manifest filled in.
{
  outputs = _: {
    lib.caisson-core = {
      libManifest = null;
      pkgsManifest = null;
      evalManifest = (import ./default.nix).caisson.manifest;
    };
  };
}
