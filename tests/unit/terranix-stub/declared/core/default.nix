# SPDX-License-Identifier: MIT
#
# A stand-in for terranix's core, `core/default.nix`: it returns the
# core's attributes, `config` and `_meta`, and records the name of
# the stub source tree as `stubbed` and the arguments of the call as
# `evaluatorArgs`.
evaluatorArgs: {
  config = { };
  _meta = { };
  stubbed = "declared";
  inherit evaluatorArgs;
}
