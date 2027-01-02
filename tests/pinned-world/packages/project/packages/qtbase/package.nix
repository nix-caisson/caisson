# A root package named as a member of `kdePackages`.
{ ... }:
{ writeText }:
writeText "root-qtbase" "" // { rootQtbase = true; }
