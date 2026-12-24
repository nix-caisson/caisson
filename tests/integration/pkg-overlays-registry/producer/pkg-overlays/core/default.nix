# SPDX-License-Identifier: MIT
#
# The project's core entry: what every package set of a consumer
# applies, whatever its package config selects.
{ ... }:
{
  overlay = _final: _prev: {
    producerCore = "ok";
  };
}
