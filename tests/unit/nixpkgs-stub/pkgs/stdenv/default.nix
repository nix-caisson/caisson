# SPDX-License-Identifier: MIT
#
# A single stdenv stage that records the lib it was booted on.
{ lib, ... }: [ (_prevStage: { stdenvLib = lib; }) ]
