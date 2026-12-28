# SPDX-License-Identifier: MIT
#
# A flake that declares one input in `inputs` and takes another from
# the formal arguments of `outputs` alone, as Nix takes an input
# declared with no ref.
{
  inputs.declared.url = "github:example/declared";

  outputs =
    {
      self,
      declared,
      formal,
    }:
    {
      value = "${declared.text} ${formal.text}";
    };
}
