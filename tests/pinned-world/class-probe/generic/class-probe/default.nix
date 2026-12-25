# SPDX-License-Identifier: MIT
#
# The module `class-probe`, registered in the class generic: it exports
# an empty module under its name in the class `class-probe`, named by
# the `_class` the configuration that imports it gives its modules,
# `null` where that is null. The configuration's export record shows the
# `_class` its modules see.
{ ... }:
{ _class, ... }:
{
  caisson.exports.modules.class-probe.${if _class == null then "null" else _class} = { };
}
