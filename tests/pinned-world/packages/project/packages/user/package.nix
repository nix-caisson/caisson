{ ... }:
{
  topside,
  hello,
  writeText,
}:
writeText "user" "" // { inherit topside hello; }
