{ ... }:
{
  kate,
  qtbase,
  topside,
  hello,
  writeText,
}:
writeText "qt-probe" ""
// {
  inherit
    kate
    qtbase
    topside
    hello
    ;
}
