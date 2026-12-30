# SPDX-License-Identifier: MIT
#
# A lib overlay file that throws when it is imported. The check
# `registriesRefusesAnEntryWhoseFileThrows` of the pinned-world suite
# registers it unselected and reads that the check `registries` names
# the attribute that gives its error.
throw "a lib overlay whose file throws"
