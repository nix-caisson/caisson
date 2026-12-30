# Scopes the package set lacks, for the packages of the project to
# extend: a `makeScope` scope with a `makeScope` scope in it, and an
# attribute set that is not a scope holding a scope.
{ ... }:
{
  overlay = final: prev: {
    probeOuter = final.lib.makeScope final.newScope (self: {
      outerMember = "outer";
      shared = "outer";
      probeInner = final.lib.makeScope self.newScope (_inner: {
        innerMember = "inner";
        shared = "inner";
      });
    });
    probeNonScope = {
      untouched = "kept";
      packages = {
        probeSet = final.lib.makeScope final.newScope (_self: {
          setMember = "set";
        });
      };
    };
  };
}
