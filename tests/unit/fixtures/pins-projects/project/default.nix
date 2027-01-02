# SPDX-License-Identifier: MIT
# The top configuration of the project, as a reader that is not a flake
# reads it: a value carrying the manifest under `caisson.manifest`,
# which exports the lib overlay `default` and the module `service`.
{
  caisson.manifest = {
    _type = "caisson-manifest";
    outputs.exports = {
      libOverlays.default = {
        imports = [ ];
        overlay = _final: _prev: {
          fromTheProject = true;
        };
      };
      pkgOverlays = { };
      modules.nixos.service = {
        config.origin = "project";
      };
    };
  };
}
