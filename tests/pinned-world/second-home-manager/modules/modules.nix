# SPDX-License-Identifier: MIT
#
# The module list of a home-manager source other than the one the
# compositions of the pinned world declare. A configuration that
# selects this source is refused before the source is read, so the
# file only needs to exist.
_: throw "the module list of the second home-manager source is read"
