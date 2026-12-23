# SPDX-License-Identifier: MIT
#
# A nixidy configuration of the registered world. It names the
# repository and branch nixidy renders the environment for, which the
# environment its default check builds requires.
{ ... }:
{ ... }:
{
  nixidy.target.repository = "https://example.com/manifests.git";
  nixidy.target.branch = "main";
}
