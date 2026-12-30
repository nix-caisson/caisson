{ ... }:
{
  innerMember,
  outerMember,
  atOuter,
  shared,
  topside,
  writeText,
}:
writeText "at-inner" ""
// {
  inherit
    innerMember
    outerMember
    atOuter
    shared
    topside
    ;
}
