# A member of the subscope named as a member of `kdePackages`.
{ ... }:
{ writeText }:
writeText "project-kate" "" // { projectKate = true; }
