# SPDX-License-Identifier: MIT
#
# A stand-in for nix-darwin's evaluator, which the nix-darwin
# integration checks a nix-darwin source for. The cases refuse the
# configuration before this file is read.
_: throw "the stub nix-darwin evaluator is not called"
