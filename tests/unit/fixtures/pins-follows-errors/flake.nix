# SPDX-License-Identifier: MIT
# pins.flake-compat test fixture: follows paths the lock cannot
# resolve. `missing` steps into an input that `dependency` does not
# have, `cycleA` and `cycleB` follow each other, and the input `loop`
# of `dependency` follows itself.
{
  inputs = {
    dependency.url = "path:./dependency";
    missing.follows = "dependency/nothing";
    cycleA.follows = "cycleB";
    cycleB.follows = "cycleA";
  };
  outputs = _: { };
}
