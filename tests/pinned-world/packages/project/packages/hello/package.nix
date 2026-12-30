# A root package that shadows `hello` of the package set.
{ ... }:
{ writeText }: writeText "project-hello" "" // { projectHello = true; }
