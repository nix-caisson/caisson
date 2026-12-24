# SPDX-License-Identifier: MIT
# The fixture of `projects` fed by each pin reader: the project in
# ./project as a flake input and as a source tree that is not a flake,
# both relative path inputs, which pins.flake-compat reads without
# fetching.
{
  inputs = {
    project.url = "path:./project";
    tree.url = "path:./project";
    tree.flake = false;
  };
  outputs = _: { };
}
