# SPDX-License-Identifier: MIT
#
# The pin readers and the flake callers under `lib.caisson`. Each case
# is a boolean, turned into a test that expects true.
#
# The suite fetches nothing: see the comment on the pin readers below.
{ lib, parent }:
let

  inherit (lib.caisson) pins roots callFlake;

  # The pure parts of the pin readers, read directly.
  flakeLock = import (parent + "/lib-overlays/framework/pins/flake-lock.nix");
  npinsData = import (parent + "/lib-overlays/framework/pins/npins.nix");

  throws = expr: !(builtins.tryEval (builtins.deepSeq expr true)).success;

  # Whether a library composed with the project of the pins-projects
  # fixture in `projects` holds what the project exports: the lib
  # overlay `default`, applied, and the module `service`.
  contributed =
    composed:
    composed.fromTheProject or false
    && composed.caisson-core.libManifest.modules.nixos."project/service".config.origin == "project";

  # The inputs a flake's `outputs` would receive, for the pins-flake
  # fixture: `self` points at its source tree, whose flake.lock is
  # read, and each input has what Nix puts on a resolved input.
  pinsFlakeInputs = rec {
    self = {
      outPath = ./fixtures/pins-flake;
      rev = "0000000000000000000000000000000000000abc";
      shortRev = "0000000";
      lastModified = 1;
      lastModifiedDate = "19700101000001";
      narHash = "sha256-SELF";
    };
    nixpkgs = {
      outPath = "/nix/store/00000000000000000000000000000000-source";
      rev = "1111111111111111111111111111111111111111";
      narHash = "sha256-NIXPKGS";
      lastModified = 10;
      lib = "nixpkgs-lib-marker";
    };
    follower = nixpkgs;
    nonflake = {
      outPath = "/nix/store/11111111111111111111111111111111-source";
      rev = "2222222222222222222222222222222222222222";
      narHash = "sha256-NONFLAKE";
      lastModified = 20;
    };
    overridden = {
      outPath = "/nix/store/22222222222222222222222222222222-source";
      narHash = "sha256-OVERRIDE";
      lastModified = 31;
    };
    unlocked = {
      outPath = "/nix/store/33333333333333333333333333333333-source";
    };
  };

  results = {

    callFlakeWiresInputsAndSelf =
      let
        wired = callFlake {
          src = ./fixtures/hello-flake;
          inputs.greeting = {
            text = "hello";
          };
          sourceInfo.rev = "fixture";
        };
      in
      wired.message == "hello, kernel"
      && wired.viaSelf == "hello, kernel"
      && wired.selfPath == ./fixtures/hello-flake
      && wired.rev == "fixture"
      && wired._type == "flake"
      && wired.inputs.greeting.text == "hello";

    # `follows = ""` is the flake itself, as in Nix, and a follows path
    # through it steps into the inputs of the flake.
    callConsumerFlakeFollowsTheFlakeItself =
      let
        called = lib.caisson.callConsumerFlake {
          path = ./fixtures/follows-self;
          pool.dependency = {
            text = "dependency";
          };
        };
      in
      called.meIsTheFlake && called.throughMe == "dependency";

    # An input taken from a formal argument of `outputs` alone resolves
    # from `pool` by name, as an input `inputs` declares does.
    callConsumerFlakeResolvesFormalArguments =
      let
        called = lib.caisson.callConsumerFlake {
          path = ./fixtures/formal-inputs;
          pool = {
            declared.text = "declared";
            formal.text = "formal";
          };
        };
      in
      called.value == "declared formal" && called.inputs.formal.text == "formal";

    # A name in `overrides` that the flake does not declare is ignored
    # with a warning, as Nix warns of an `--override-input` that matches
    # no input.
    callConsumerFlakeIgnoresUndeclaredOverrides =
      let
        called = lib.caisson.callConsumerFlake {
          path = ./fixtures/strict-inputs;
          pool.nixpkgs.text = "nixpkgs";
          overrides.extra = 1;
        };
      in
      called.value == "nixpkgs" && builtins.attrNames called.inputs == [ "nixpkgs" ];

    # `follows = ""` is the flake itself, as Nix and flake-compat
    # resolve it, and a follows path through it steps into the inputs
    # of the flake. An input of an input may follow the flake itself
    # too. The lock records no ref for the flake itself.
    pinsFlakeCompatFollowsTheFlakeItself =
      let
        s = pins.flake-compat ./fixtures/pins-follows-self;
      in
      builtins.attrNames s == [
        "dependency"
        "me"
        "throughMe"
      ]
      && s.me.outPath == ./fixtures/pins-follows-self
      && s.me.marker == "pins-follows-self"
      && s.me.pin.follows == [ ]
      && s.me.pin.url == null
      && s.me.pin.dir == ./fixtures/pins-follows-self
      && s.throughMe.text == "dependency"
      &&
        s.throughMe.pin.follows == [
          "me"
          "dependency"
        ]
      && s.throughMe.pin.url == "path:./dependency"
      && s.dependency.backMarker == "pins-follows-self";

    # `pins.flake` records the same of an input that follows the flake
    # itself, whose tree Nix resolved to `self`.
    pinsFlakeFollowsTheFlakeItself =
      let
        self = {
          outPath = ./fixtures/pins-follows-self;
          narHash = "sha256-SELF";
        };
        dependency = {
          outPath = ./fixtures/pins-follows-self/dependency;
        };
        s = pins.flake {
          inherit self dependency;
          me = self;
          throughMe = dependency;
        };
      in
      s.me.pin == {
        system = "flake";
        files = {
          refs = "flake.nix";
          revisions = "flake.lock";
        };
        overridden = false;
        narHash = "sha256-SELF";
        url = null;
        follows = [ ];
      }
      && s.throughMe.pin.url == "path:./dependency";

    # A lockfile'd flake with no inputs has no dependencies.
    pinsFlakeCompatNoInputs = pins.flake-compat ./fixtures/deps-flake == { };

    # The pin readers. The suite fetches nothing: `pins.flake` reads a
    # fake inputs attrset and the fixture's lock; `pins.flake-compat` is
    # exercised on a relative path input, which is located, not fetched,
    # and its remote inputs through the lock descriptors; `pins.npins`
    # through its descriptors and the `pin` record of tarball pins,
    # whose fetch is not forced by reading the record.
    pinsFlakeSourcesAndRoot =
      let
        s = pins.flake pinsFlakeInputs;
      in
      builtins.attrNames s == [
        "follower"
        "nixpkgs"
        "nonflake"
        "overridden"
        "unlocked"
      ]
      &&
        roots.flake pinsFlakeInputs ./fixtures/pins-flake == {
          path = ./fixtures/pins-flake;
          outPath = ./fixtures/pins-flake;
          dirty = false;
          rev = "0000000000000000000000000000000000000abc";
          shortRev = "0000000";
          revCount = null;
          dirtyRev = null;
          dirtyShortRev = null;
          lastModified = 1;
          lastModifiedDate = "19700101000001";
          narHash = "sha256-SELF";
          submodules = null;
        }
      # The source is the input itself, outputs included, plus `pin`.
      && s.nixpkgs.lib == "nixpkgs-lib-marker"
      &&
        s.nixpkgs.pin == {
          system = "flake";
          files = {
            refs = "flake.nix";
            revisions = "flake.lock";
          };
          overridden = false;
          url = "github:NixOS/nixpkgs/nixos-unstable";
          follows = null;
          rev = "1111111111111111111111111111111111111111";
          narHash = "sha256-NIXPKGS";
          lastModified = 10;
        };

    pinsFlakeFollowsNonFlakeAndOverride =
      let
        s = pins.flake pinsFlakeInputs;
      in
      # A follows is the tree it lands on, with the path it follows.
      s.follower.pin.follows == [ "nixpkgs" ]
      && s.follower.pin.url == "github:NixOS/nixpkgs/nixos-unstable"
      && s.follower.pin.rev == s.nixpkgs.pin.rev
      && s.nixpkgs.pin.follows == null
      && s.nonflake.pin.url == "git+https://example.com/nonflake.git?ref=main"
      && !s.nonflake.pin.overridden
      # The resolved tree differs from the lock: an override was passed.
      && s.overridden.pin.overridden
      && s.overridden.pin.narHash == "sha256-OVERRIDE"
      # An input the lock does not name has no ref.
      && s.unlocked.pin.url == null
      && !s.unlocked.pin.overridden;

    # A relative path input has no narHash in the lock. Nix gives it the
    # source information of the flake that declares it, so it is
    # overridden when its narHash differs from that of the tree it lies
    # in: `self` for an input of the flake itself (`local`), and the
    # locked tree of `remote` for its input `inner`, which `nested`
    # follows. Where `self` has no narHash, the tree is unknown and the
    # input is not overridden.
    pinsFlakeRelativeInputOverride =
      let
        tree = narHash: {
          outPath = "/nix/store/66666666666666666666666666666666-source";
          inherit narHash;
        };
        read =
          self: inputs:
          pins.flake (
            {
              self = {
                outPath = ./fixtures/pins-flake-compat;
              }
              // self;
            }
            // inputs
          );
        resolved = read { narHash = "sha256-SELF"; } {
          local = tree "sha256-SELF";
          nested = tree "sha256-REMOTE";
        };
        replaced = read { narHash = "sha256-SELF"; } {
          local = tree "sha256-OTHER";
          nested = tree "sha256-OTHER";
        };
        unknown = read { } { local = tree "sha256-OTHER"; };
      in
      !resolved.local.pin.overridden
      && !resolved.nested.pin.overridden
      && replaced.local.pin.overridden
      && replaced.nested.pin.overridden
      && !unknown.local.pin.overridden;

    # Inside a flake's `outputs`, `self` cannot be read while the
    # outputs are being computed, and the lock is read from `self`. A
    # source's `pin` has names known without reading the lock, so
    # asking what a pin holds leaves `self` unread.
    pinsFlakePinNamesDoNotReadTheLock =
      builtins.attrNames
        (pins.flake {
          self = throw "self forced";
          nixpkgs = pinsFlakeInputs.nixpkgs;
        }).nixpkgs.pin == [
        "files"
        "follows"
        "lastModified"
        "narHash"
        "overridden"
        "rev"
        "system"
        "url"
      ];

    # The dependencies a reader returns, passed to mkLib with
    # `upgrades`: the manifest records each default updater at
    # `upgrade`, beside the `pin` the reader read and the outputs of the
    # input, and the native default on a dependency `upgrades` does not
    # name.
    pinsFlakeDependenciesCarryTheirUpgradeBesideTheirPin =
      let
        recorded =
          (lib.caisson.mkLib {
            dependencies = pins.flake pinsFlakeInputs;
            root = roots.flake pinsFlakeInputs ./fixtures/pins-flake;
            projects = _dependencies: { };
            upgrades.nixpkgs = {
              updater = "tag";
              args.pattern = "^[0-9]{2}\\.[0-9]{2}$";
            };
          }).caisson-core.libManifest.dependencies;
      in
      recorded.nixpkgs.upgrade.updater == "tag"
      && recorded.nixpkgs.upgrade.args == { pattern = "^[0-9]{2}\\.[0-9]{2}$"; }
      && recorded.nixpkgs.upgrade.position.line > 0
      && recorded.nixpkgs.pin.rev == "1111111111111111111111111111111111111111"
      && recorded.nixpkgs.lib == "nixpkgs-lib-marker"
      &&
        recorded.nonflake.upgrade == {
          updater = "native";
          args = { };
          position = null;
        }
      && recorded.follower.upgrade.updater == "native";

    # mkLib checks `upgrades` and builds the library without reading the
    # lock or `self`, which the outputs of a flake cannot read while
    # they are being computed, and the names of the `upgrade` of each
    # dependency are fixed. A field of the `upgrade` of a dependency
    # that `upgrades` names is read with its `pin.follows`, which
    # `pins.flake` reads from the lock.
    pinsFlakeUpgradesAreCheckedWithoutReadingTheLock =
      let
        manifest =
          (lib.caisson.mkLib {
            dependencies = pins.flake {
              self = throw "self forced";
              nixpkgs = pinsFlakeInputs.nixpkgs;
            };
            root = roots.flake { self = throw "self forced"; } ./fixtures/pins-flake;
            projects = _dependencies: { };
            upgrades.nixpkgs.updater = "release";
          }).caisson-core.libManifest;
      in
      builtins.attrNames manifest.dependencies == [ "nixpkgs" ]
      &&
        builtins.attrNames manifest.dependencies.nixpkgs.upgrade == [
          "args"
          "position"
          "updater"
        ];

    # An `upgrades` entry for an input declared as a `follows` is
    # refused where its `upgrade` is read, and the entries for other
    # inputs are recorded.
    pinsFlakeUpgradeOfFollowsIsRefused =
      let
        recorded =
          (lib.caisson.mkLib {
            dependencies = pins.flake pinsFlakeInputs;
            root = roots.flake pinsFlakeInputs ./fixtures/pins-flake;
            projects = _dependencies: { };
            upgrades = {
              nixpkgs.updater = "release";
              follower.updater = "tag";
            };
          }).caisson-core.libManifest.dependencies;
      in
      recorded.nixpkgs.upgrade.updater == "release"
      && recorded.follower.pin.follows != null
      && !(builtins.tryEval recorded.follower.upgrade.updater).success;

    # A flake with no flake.lock in its source, which Nix locks in
    # memory: the lock names no input, and each input's ref is the one
    # its flake.nix declares, as a url, as ref attributes, or as an
    # indirect ref to its name when it declares neither. No input is
    # overridden, since there is no lock to compare with.
    pinsFlakeUnlockedUrlFromDeclarations =
      let
        tree = "/nix/store/55555555555555555555555555555555-source";
        s = pins.flake {
          self.outPath = ./fixtures/pins-flake-unlocked;
          declared.outPath = tree;
          attributes.outPath = tree;
          indirect.outPath = tree;
          undeclared.outPath = tree;
        };
      in
      s.declared.pin.url == "github:example/declared"
      && s.declared.pin.follows == null
      && s.attributes.pin.url == "github:example/attributes"
      && s.indirect.pin.url == "flake:indirect"
      && s.undeclared.pin.url == null
      && !s.declared.pin.overridden;

    # The same flake's input declared with both a `type` and a `url`:
    # Nix reads the declaration as ref attributes, `url`, `ref`, and
    # `submodules` among them, and the ref is the one the evaluator
    # renders for those attributes.
    pinsFlakeUnlockedTypedUrlIsRefAttributes =
      let
        s = pins.flake {
          self.outPath = ./fixtures/pins-flake-unlocked;
          typed-url.outPath = "/nix/store/55555555555555555555555555555555-source";
        };
      in
      s.typed-url.pin.url == builtins.flakeRefToString {
        type = "git";
        url = "https://example.org/typed.git";
        ref = "dev";
        submodules = true;
      }
      && s.typed-url.pin.url == "git+https://example.org/typed.git?ref=dev&submodules=1";

    # The same flake's relative path inputs: each is the `path:` ref
    # Nix writes for it in a lock, whether flake.nix declares it as a
    # bare relative path or as a `path:` ref.
    pinsFlakeUnlockedRelativePathUrls =
      let
        tree = "/nix/store/55555555555555555555555555555555-source";
        s = pins.flake {
          self.outPath = ./fixtures/pins-flake-unlocked;
          relative.outPath = tree;
          relative-parent.outPath = tree;
          relative-here.outPath = tree;
          relative-dir.outPath = tree;
          relative-path.outPath = tree;
        };
      in
      s.relative.pin.url == "path:./sub"
      && s.relative-parent.pin.url == "path:../sub"
      && s.relative-here.pin.url == "path:."
      && s.relative-dir.pin.url == "path:./sub?dir=inner"
      && s.relative-path.pin.url == "path:./sub";

    # The same flake's input that only a formal argument of its
    # `outputs` names: Nix locks it as an indirect ref to its name.
    pinsFlakeUnlockedFormalArgumentUrl =
      let
        s = pins.flake {
          self.outPath = ./fixtures/pins-flake-unlocked;
          formal.outPath = "/nix/store/55555555555555555555555555555555-source";
        };
      in
      s.formal.pin.url == "flake:formal" && s.formal.pin.follows == null;

    # The same flake's `follows` inputs: the path each declares, with
    # the ref of the input it lands on when that is an input of the
    # flake, and no ref when it steps into the inputs of an input or
    # lands on the flake itself.
    pinsFlakeUnlockedFollowsFromDeclarations =
      let
        tree = "/nix/store/55555555555555555555555555555555-source";
        s = pins.flake {
          self.outPath = ./fixtures/pins-flake-unlocked;
          declared.outPath = tree;
          follower.outPath = tree;
          nested.outPath = tree;
          self-follower.outPath = tree;
        };
      in
      s.follower.pin.follows == [ "declared" ]
      && s.follower.pin.url == "github:example/declared"
      &&
        s.nested.pin.follows == [
          "declared"
          "inner"
        ]
      && s.nested.pin.url == null
      && s.self-follower.pin.follows == [ ]
      && s.self-follower.pin.url == null;

    # A bare path or string input is a tree with that out path.
    pinsFlakeBareInput =
      let
        s = pins.flake {
          self.outPath = ./fixtures/pins-plain-dir;
          bare = "/nix/store/44444444444444444444444444444444-source";
        };
      in
      s.bare.outPath == "/nix/store/44444444444444444444444444444444-source"
      && s.bare.pin.system == "flake"
      && !s.bare.pin.overridden;

    rootsFlakeDirtyRoot =
      roots.flake {
        self = {
          outPath = ./fixtures/pins-flake;
          dirtyRev = "0000000000000000000000000000000000000abc-dirty";
          lastModified = 2;
          submodules = false;
        };
      } ./fixtures/pins-flake == {
        path = ./fixtures/pins-flake;
        outPath = ./fixtures/pins-flake;
        dirty = true;
        rev = null;
        shortRev = null;
        revCount = null;
        dirtyRev = "0000000000000000000000000000000000000abc-dirty";
        dirtyShortRev = null;
        lastModified = 2;
        lastModifiedDate = null;
        narHash = null;
        submodules = false;
      };

    # A root carries the revision count and `submodules` of a clean git
    # flake's `self`.
    rootsFlakeRevCountAndSubmodules =
      let
        root = roots.flake {
          self = {
            outPath = ./fixtures/pins-flake;
            rev = "0000000000000000000000000000000000000abc";
            revCount = 7;
            submodules = false;
          };
        } ./fixtures/pins-flake;
      in
      root.revCount == 7 && root.submodules == false;

    # `roots.mkRoot` refuses info without `outPath`, and an `outPath`
    # that is null when it is read.
    rootsMkRootRefusesInfoWithoutOutPath =
      throws (roots.mkRoot { } ./fixtures/pins-flake)
      && throws (roots.mkRoot "/src" ./fixtures/pins-flake)
      && throws (roots.mkRoot { outPath = null; } ./fixtures/pins-flake).outPath
      && (roots.mkRoot { outPath = null; } ./fixtures/pins-flake).path == ./fixtures/pins-flake;

    # Inside a flake's `outputs`, asking which attributes `self` has
    # forces the outputs being computed. The root's names are fixed and
    # its `path` is the path given, so a root read from inputs whose
    # `self` must not be forced is a set whose names and `path` can be
    # read.
    rootsFlakeNamesAndPathDoNotForceSelf =
      let
        root = roots.flake { self = throw "self forced"; } ./fixtures/pins-flake;
      in
      builtins.attrNames root == [
        "dirty"
        "dirtyRev"
        "dirtyShortRev"
        "lastModified"
        "lastModifiedDate"
        "narHash"
        "outPath"
        "path"
        "rev"
        "revCount"
        "shortRev"
        "submodules"
      ]
      && root.path == ./fixtures/pins-flake
      && throws root.outPath
      && throws root.rev;

    # A flake whose output names depend on the root's `path` evaluates:
    # `self` is the outputs with the source information beside them, as
    # Nix makes it, and the root reads the revision from `self` only
    # when the revision is read.
    rootsFlakeOutputNamesFromThePath =
      let
        self = outputs // {
          outPath = ./fixtures/pins-flake;
          rev = "0000000000000000000000000000000000000abc";
        };
        root = roots.flake { inherit self; } ./fixtures/pins-flake;
        outputs = {
          ${baseNameOf (toString root.path)} = root.rev;
        };
      in
      self.pins-flake == "0000000000000000000000000000000000000abc";

    # `roots.flake inputs` and `roots.git` are functions of the path,
    # and a path that is neither a path value nor null is refused when
    # it is read.
    rootsTakeThePathLast =
      let
        atPath = roots.flake { self.outPath = ./fixtures/pins-flake; };
      in
      (atPath ./fixtures/pins-flake).path == ./fixtures/pins-flake
      && builtins.isFunction roots.git
      && (roots.mkRoot { outPath = ./fixtures/pins-flake; } null).path == null
      && (roots.mkRoot { outPath = ./fixtures/pins-flake; } null).dirty == false
      && throws (atPath "./fixtures/pins-flake").path;

    # A flake that passes its `self` in place of its `inputs`, whose
    # output names come from the root's path: the path is read, and
    # the fields read from `inputs.self` are refused.
    rootsFlakeReadsThePathOfSelfInPlaceOfInputs =
      let
        self = outputs // {
          outPath = ./fixtures/pins-flake;
        };
        root = roots.flake self ./fixtures/pins-flake;
        outputs = {
          ${baseNameOf (toString root.path)} = true;
        };
      in
      self.pins-flake && throws root.outPath && throws root.dirty && throws root.rev;

    # The directory readers take an absolute path in a string as they
    # take the path value.
    pinsReadersTakeAnAbsoluteString =
      builtins.attrNames (pins.flake-compat (toString ./fixtures/pins-flake-compat))
      == builtins.attrNames (pins.flake-compat ./fixtures/pins-flake-compat)
      &&
        builtins.attrNames (pins.npins (toString ./fixtures/pins-npins))
        == builtins.attrNames (pins.npins ./fixtures/pins-npins);

    pinsFlakeRefusesMissingSelfAndOldLock =
      throws (pins.flake { nixpkgs = { }; })
      &&
        throws
          (pins.flake {
            self.outPath = ./fixtures/pins-flake-v4;
            x.narHash = "sha256-X";
          }).x.pin;

    pinsFlakeCompatRelativeInput =
      let
        s = pins.flake-compat ./fixtures/pins-flake-compat;
      in
      builtins.attrNames s == [
        "alias"
        "local"
        "localFlake"
        "nested"
        "remote"
      ]
      && s.local.outPath == ./fixtures/pins-flake-compat/sub
      && builtins.pathExists (s.local.outPath + "/marker")
      # The `sourceInfo` of the flake that declares it, as Nix's
      # call-flake.nix gives it: the flake in the directory.
      && s.local.sourceInfo == { outPath = ./fixtures/pins-flake-compat; }
      &&
        s.local.pin == {
          system = "flake";
          files = {
            refs = "flake.nix";
            revisions = "flake.lock";
          };
          dir = ./fixtures/pins-flake-compat;
          url = "path:./sub";
          follows = null;
        }
      && s.alias.outPath == s.local.outPath
      && s.alias.pin.follows == [ "local" ];

    # A flake input comes with its outputs, as Nix hands it over, so a
    # partition's `extraInputs` can read `inputs.<name>.flakeModule`.
    pinsFlakeCompatFlakeInputCarriesOutputs =
      let
        s = pins.flake-compat ./fixtures/pins-flake-compat;
      in
      s.localFlake.flakeModule == "the-module"
      && s.localFlake._type == "flake"
      && s.localFlake.outputs.flakeModule == "the-module"
      && s.localFlake.outPath == ./fixtures/pins-flake-compat/subflake
      && s.localFlake.pin.url == "path:./subflake"
      && !(s.local ? outputs);

    # A relative path input inside another input is located relative
    # to the tree of the input that declares it, as flake-compat
    # locates it, whether it is read through that input or through a
    # `follows`.
    pinsFlakeCompatNestedRelativeInput =
      let
        s = pins.flake-compat ./fixtures/pins-flake-compat-nested;
      in
      s.inner.outPath == ./fixtures/pins-flake-compat-nested/outer/inner
      && builtins.pathExists (s.inner.outPath + "/marker")
      # The `sourceInfo` of `outer`, which is that of the flake in the
      # directory, as Nix's call-flake.nix gives it.
      && s.inner.sourceInfo == { outPath = ./fixtures/pins-flake-compat-nested; }
      && s.outer.sourceInfo == s.inner.sourceInfo
      &&
        s.inner.pin.follows == [
          "outer"
          "inner"
        ]
      && s.inner.pin.url == "path:./inner"
      && s.outer.innerPath == ./fixtures/pins-flake-compat-nested/outer/inner
      && s.outer.inputs.inner.outPath == s.inner.outPath;

    pinsFlakeCompatRefusals =
      throws (pins.flake-compat ./fixtures/pins-plain-dir)
      && throws (pins.flake-compat ./fixtures/pins-flake-v4);

    pinsFlakeLockDescriptors =
      let
        d = flakeLock.descriptors {
          reader = "pins.flake-compat";
          file = "flake.lock";
        } (flakeLock.readLock ./fixtures/pins-flake-compat);
      in
      d.remote == {
        node = "remote";
        locked = {
          dir = "pkg";
          lastModified = 40;
          narHash = "sha256-REMOTE";
          owner = "example";
          repo = "remote";
          rev = "4444444444444444444444444444444444444444";
          type = "github";
        };
        original = {
          dir = "pkg";
          owner = "example";
          ref = "v1";
          repo = "remote";
          type = "github";
        };
        flake = true;
        relative = false;
        parent = [ ];
      }
      && d.nested.node == "inner"
      &&
        d.nested.follows == [
          "remote"
          "inner"
        ]
      && d.nested.relative
      && d.nested.parent == [ "remote" ]
      && flakeLock.refToString d.remote.original == "github:example/remote/v1?dir=pkg";

    # The fallback renderer, used where the evaluator has no
    # flakeRefToString, renders as the evaluator does.
    pinsFlakeRefFallbackRenders =
      builtins.map flakeLock.renderRef [
        {
          type = "github";
          owner = "NixOS";
          repo = "nixpkgs";
        }
        {
          type = "github";
          owner = "NixOS";
          repo = "nixpkgs";
          ref = "nixos-unstable";
        }
        {
          type = "github";
          owner = "a";
          repo = "b";
          ref = "main";
          dir = "sub";
        }
        {
          type = "github";
          owner = "a";
          repo = "b";
          host = "git.example.com";
        }
        {
          type = "git";
          url = "https://example.com/x.git";
          ref = "main";
          submodules = true;
        }
        {
          type = "path";
          path = "./sub";
        }
        {
          type = "indirect";
          id = "nixpkgs";
          ref = "nixos-24.05";
        }
        {
          type = "tarball";
          url = "https://example.com/x.tar.gz";
        }
      ] == [
        "github:NixOS/nixpkgs"
        "github:NixOS/nixpkgs/nixos-unstable"
        "github:a/b/main?dir=sub"
        "github:a/b?host=git.example.com"
        "git+https://example.com/x.git?ref=main&submodules=1"
        "path:./sub"
        "flake:nixpkgs/nixos-24.05"
        "https://example.com/x.tar.gz"
      ];

    # The fallback renderer renders a ref of each type a lock records as
    # the evaluator renders it: the parameters each type writes, in
    # order, percent-encoded, merged with the query of a URL, and
    # without the parameters a type does not write. The evaluator that
    # runs the suite has the flakes feature, and its renderer.
    pinsFlakeRefFallbackRendersEveryType =
      let
        narHash = "sha256-47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=";
        rev = "0000000000000000000000000000000000000001";
        refs = [
          {
            type = "indirect";
            id = "nixpkgs";
            ref = "release/24.05";
            inherit rev narHash;
            dir = "pkgs";
          }
          {
            type = "path";
            path = "./sub dir/é😀€";
            inherit rev narHash;
            revCount = 2;
            lastModified = 5;
            dir = "a+b";
          }
          {
            type = "git";
            url = "https://example.org/r.git?x=a%20b&ref=old";
            ref = "refs/heads/a+b";
            inherit rev narHash;
            shallow = true;
            submodules = false;
            lfs = true;
            exportIgnore = true;
            allRefs = true;
            revCount = 3;
            lastModified = 4;
            dir = "d";
          }
          {
            type = "git";
            url = "/tmp/r";
          }
          {
            type = "git";
            url = "git://example.org/r#frag";
          }
          {
            type = "tarball";
            url = "https://example.org/download?y=2";
            inherit rev narHash;
            lastModified = 4;
            unpack = true;
            dir = "d";
          }
          {
            type = "file";
            url = "file:///tmp/a.txt";
            inherit narHash;
            unpack = false;
          }
          {
            type = "github";
            owner = "o";
            repo = "r";
            ref = "feature/x";
            host = "ghe.example.org";
            inherit narHash;
            lastModified = 4;
            dir = "pkg";
          }
          {
            type = "gitlab";
            owner = "o";
            repo = "r";
            inherit rev;
          }
          # A subgroup owner, and a `/` in each place the evaluator
          # encodes one: the owner, the repository, and the ref.
          {
            type = "gitlab";
            owner = "veloren/dev";
            repo = "rfcs";
          }
          {
            type = "gitlab";
            owner = "a/b/c";
            repo = "r/s";
            ref = "x/y";
            dir = "d/e";
          }
          {
            type = "github";
            owner = "a/b";
            repo = "c/d";
            inherit rev;
          }
          {
            type = "sourcehut";
            owner = "~o";
            repo = "r";
            ref = "main";
            host = "git.example.org";
            dir = "d e";
          }
          {
            type = "sourcehut";
            owner = "~a/b";
            repo = "c/d";
            ref = "e/f";
          }
          {
            type = "hg";
            url = "https://example.org/hg";
            ref = "default";
            inherit rev narHash;
            revCount = 3;
            dir = "d";
          }
          {
            type = "hg";
            url = "https://example.org/hg?x=1";
          }
        ];
      in
      builtins.map flakeLock.renderRef refs == builtins.map builtins.flakeRefToString refs;

    pinsNpinsDescriptors =
      let
        d = npinsData.describe "test" (
          builtins.fromJSON (builtins.readFile ./fixtures/pins-npins/sources.json)
        );
      in
      d.github == {
        type = "Git";
        hash = "sha256-GITHUB";
        url = "https://github.com/nixos/nixpkgs.git";
        rev = "5555555555555555555555555555555555555555";
        narHash = "sha256-GITHUB";
        fetch.tarball = {
          url = "https://github.com/nixos/nixpkgs/archive/5555555555555555555555555555555555555555.tar.gz";
          sha256 = "sha256-GITHUB";
        };
      }
      # Submodules take the git fetch, as npins does, under the store
      # name npins' generated default.nix gives it.
      &&
        d.plain-git.fetch.git == {
          url = "https://example.com/plain.git";
          submodules = true;
          rev = "6666666666666666666666666666666666666666";
          narHash = "sha256-PLAIN";
          name = "plain.git-6666666";
        }
      && d.channel.narHash == "sha256-CHANNEL"
      && !(d.channel ? rev)
      # A file that is not unpacked has a flat hash, no narHash, and is
      # fetched under the name `source`, as npins fetches it.
      &&
        d.file.fetch == {
          file = {
            url = "https://example.com/file.txt";
            sha256 = "sha256-FILE";
            name = "source";
          };
        }
      && !(d.file ? narHash);

    pinsNpinsSourceRecord =
      let
        s = pins.npins ./fixtures/pins-npins;
      in
      s.github.pin == {
        system = "npins";
        files = {
          refs = "sources.json";
          revisions = "sources.json";
        };
        dir = ./fixtures/pins-npins;
        overridden = false;
        url = "https://github.com/nixos/nixpkgs.git";
        hash = "sha256-GITHUB";
        rev = "5555555555555555555555555555555555555555";
        narHash = "sha256-GITHUB";
      };

    # Each pin of every type the builtin fetchers produce is fetched
    # with the arguments npins' generated default.nix gives the same
    # builtin fetcher, so the store path and its name are the ones
    # npins gives. Both files are read with fetchers that return their
    # arguments, so nothing is fetched.
    pinsNpinsFetchesAsNpins =
      let
        recorded = builtins // {
          fetchTarball = arguments: { tarball = arguments; };
          fetchurl = arguments: { file = arguments; };
          fetchGit = arguments: {
            outPath.git = arguments;
          };
        };
        fixture = ./fixtures/pins-npins-types;
        viaNpins = scopedImport { builtins = recorded; } (fixture + "/default.nix") { };
        npinsReader = scopedImport { builtins = recorded; } (
          parent + "/lib-overlays/framework/pins/npins.nix"
        );
        viaCaisson = builtins.mapAttrs (_name: descriptor: (npinsReader.fetch descriptor).outPath) (
          npinsReader.describe "test" (builtins.fromJSON (builtins.readFile (fixture + "/sources.json")))
        );
      in
      builtins.mapAttrs (_name: pin: pin.outPath) viaNpins == viaCaisson
      &&
        builtins.attrNames viaCaisson == [
          "channel"
          "file"
          "forgejo"
          "github"
          "gitlab-release"
          "mutable-file"
          "mutable-tarball"
          "plain-git"
          "pypi"
          "tarball"
        ];

    pinsNpinsRefusals =
      throws (pins.npins ./fixtures/pins-npins).container.pin
      && throws (pins.npins ./fixtures/pins-npins-v5)
      && throws (pins.npins ./fixtures/pins-plain-dir);

    # `projects` selects from the dependencies each reader returns,
    # and the project's exports reach the registries.
    #
    # Under `pins.flake` a dependency is the flake input itself, its
    # outputs beside `pin`, so it is the project.
    pinsFlakeFeedsProjects =
      let
        composed = lib.caisson.mkLib {
          dependencies = pins.flake {
            inherit (pinsFlakeInputs) self;
            project = callFlake { src = ./fixtures/pins-projects/project; };
          };
          projects = dependencies: { inherit (dependencies) project; };
        };
      in
      contributed composed;

    # Under `pins.flake-compat` a flake input is the flake as
    # flake-compat evaluates it, outputs included, so it is the
    # project as under `pins.flake`. An input that is not a flake is
    # its source tree, and importing it gives its default.nix.
    pinsFlakeCompatFeedsProjects =
      let
        composedWith =
          projects:
          lib.caisson.mkLib {
            dependencies = pins.flake-compat ./fixtures/pins-projects;
            inherit projects;
          };
      in
      contributed (
        composedWith (dependencies: {
          inherit (dependencies) project;
        })
      )
      && contributed (
        composedWith (dependencies: {
          project = import dependencies.tree;
        })
      );

    # Under `pins.npins` a dependency is the source tree npins fetches,
    # `{ outPath; pin; }`, and the project is its default.nix,
    # imported. The tree below stands in for the fetch, which the
    # suite does not perform, with the `pin` the reader records.
    pinsNpinsFeedsProjects =
      let
        read = (pins.npins ./fixtures/pins-projects).project;
        composed = lib.caisson.mkLib {
          dependencies.project = {
            outPath = ./fixtures/pins-projects/project;
            inherit (read) pin;
          };
          projects = dependencies: { project = import dependencies.project; };
        };
      in
      contributed composed
      && composed.caisson-core.libManifest.dependencies.project.pin.system == "npins";

    # Every input, and every input of an input, under the path of
    # names `--override-input` takes. `self` is left out at each
    # level, and only its store path is read. A source tree and a bare
    # path have no inputs.
    realizeInputsNamesEveryLevel =
      let
        leaf = {
          outPath = "/nix/store/00000000000000000000000000000000-leaf";
        };
        middle = {
          outPath = "/nix/store/11111111111111111111111111111111-middle";
          inputs = {
            inherit leaf;
            self = throw "self of an input is not read";
          };
        };
        top = {
          outPath = "/nix/store/22222222222222222222222222222222-top";
          inputs = {
            inherit middle;
            # a `follows`: the same input under a second path
            alias = leaf;
          };
        };
      in
      lib.caisson.realizeInputs {
        inherit top;
        sourceTree = {
          outPath = "/nix/store/33333333333333333333333333333333-source";
        };
        barePath = "/nix/store/44444444444444444444444444444444-path";
        self = {
          outPath = "/nix/store/88888888888888888888888888888888-self";
          inputs = throw "the inputs of self are not read";
        };
      } == {
        "top" = top.outPath;
        "top/middle" = middle.outPath;
        "top/middle/leaf" = leaf.outPath;
        "top/alias" = leaf.outPath;
        "sourceTree" = "/nix/store/33333333333333333333333333333333-source";
        "barePath" = "/nix/store/44444444444444444444444444444444-path";
      };

    realizeInputsOfNothing = lib.caisson.realizeInputs { } == { };

    # An input that follows the root flake (`sub.inputs.parent.follows
    # = ""`) leads back to the root, whose inputs hold `sub` again.
    # Given `self`, the walk leaves out `sub/parent`. Without `self`,
    # it walks the root once and leaves out `sub/parent/sub`.
    realizeInputsStopsAtCycles =
      let
        root = {
          outPath = "/nix/store/55555555555555555555555555555555-root";
          inputs = {
            inherit sub other;
          };
        };
        sub = {
          outPath = "/nix/store/66666666666666666666666666666666-sub";
          inputs.parent = root;
        };
        other = {
          outPath = "/nix/store/77777777777777777777777777777777-other";
        };
      in
      lib.caisson.realizeInputs (root.inputs // { self = root; }) == {
        "sub" = sub.outPath;
        "other" = other.outPath;
      }
      &&
        lib.caisson.realizeInputs { inherit sub; } == {
          "sub" = sub.outPath;
          "sub/parent" = root.outPath;
          "sub/parent/other" = other.outPath;
        };

    rootsGitOutsideGit =
      roots.git ./fixtures/pins-plain-dir == {
        path = ./fixtures/pins-plain-dir;
        outPath = ./fixtures/pins-plain-dir;
        dirty = false;
        rev = null;
        shortRev = null;
        revCount = null;
        dirtyRev = null;
        dirtyShortRev = null;
        lastModified = null;
        lastModifiedDate = null;
        narHash = null;
        submodules = null;
      };

  };

  # Follows paths a lock cannot resolve, each refused with the input
  # that declares the path.
  followsErrors = pins.flake-compat ./fixtures/pins-follows-errors;
  errors = {
    # A set without `self` is refused when a field read from
    # `inputs.self` is read.
    "test: roots.flake refuses a set without self and names inputs.self" = {
      expr = (roots.flake pinsFlakeInputs.self ./fixtures/pins-flake).outPath;
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.roots\\.flake takes the inputs that a flake's `outputs` function\\s+receives, and takes the revision from `inputs\\.self`, but got\\s+a set without `self`";
      };
    };
    "test: roots.flake refuses a value that is not a set" = {
      expr = (roots.flake "inputs" ./fixtures/pins-flake).outPath;
      expectedError = {
        type = "ThrownError";
        msg = "takes the revision from `inputs\\.self`, but got\\s+a string";
      };
    };
    "test: roots.flake refuses a revision field of a set without self" = {
      expr = (roots.flake pinsFlakeInputs.self ./fixtures/pins-flake).rev;
      expectedError = {
        type = "ThrownError";
        msg = "takes the revision from `inputs\\.self`, but got\\s+a set without `self`";
      };
    };
    "test: roots.flake refuses a location that is not a path and names itself" = {
      expr = (roots.flake pinsFlakeInputs "./.").path;
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.roots\\.flake takes the location of the tree as a path value, such\\s+as `\\./\\.`, or null, but got a string";
      };
    };
    "test: roots.mkRoot refuses a location that is not a path and names itself" = {
      expr = (roots.mkRoot { outPath = ./fixtures/pins-flake; } "./.").path;
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.roots\\.mkRoot takes the location of the tree as a path value, such\\s+as `\\./\\.`, or null, but got a string";
      };
    };
    "test: roots.git refuses a location that is not a path" = {
      expr = (roots.git "./.").path;
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.roots\\.git takes the location of the tree as a path value, such\\s+as `\\./\\.`, but got a string";
      };
    };
    "test: roots.git calls an integer location an int" = {
      expr = (roots.git 3).path;
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.roots\\.git takes the location of the tree as a path value, such\\s+as `\\./\\.`, but got an int\\.";
      };
    };
    "test: pins.flake refuses a value that is not a set" = {
      expr = builtins.attrNames (pins.flake "inputs");
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.pins\\.flake takes the inputs a flake's `outputs` receives, as an\\s+attribute set, but got a string";
      };
    };
    "test: pins.npins refuses a relative path in a string" = {
      expr = builtins.attrNames (pins.npins "./npins");
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.pins\\.npins takes the directory that holds npins' sources\\.json as a path value,\\s+such as `\\./npins`, or as an absolute path in a string, but got the relative path `\\./npins` in a string";
      };
    };
    "test: pins.npins refuses a value that is neither a path nor a string" = {
      expr = builtins.attrNames (pins.npins { });
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.pins\\.npins takes the directory that holds npins' sources\\.json as a path value,\\s+such as `\\./npins`, or as an absolute path in a string, but got a set";
      };
    };
    "test: pins.flake-compat refuses a relative path in a string" = {
      expr = builtins.attrNames (pins.flake-compat "./.");
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.pins\\.flake-compat takes the directory that holds flake\\.nix and flake\\.lock as a path value,\\s+such as `\\./\\.`, or as an absolute path in a string, but got the relative path `\\./\\.` in a string";
      };
    };
    "test: pins.flake-compat refuses a value that is neither a path nor a string" = {
      expr = builtins.attrNames (pins.flake-compat true);
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.pins\\.flake-compat takes the directory that holds flake\\.nix and flake\\.lock as a path value,\\s+such as `\\./\\.`, or as an absolute path in a string, but got a bool";
      };
    };
    "test: pins.flake-compat calls an integer an int" = {
      expr = builtins.attrNames (pins.flake-compat 3);
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.pins\\.flake-compat takes the directory that holds flake\\.nix and flake\\.lock as a path value,\\s+such as `\\./\\.`, or as an absolute path in a string, but got an int";
      };
    };
    "test: a follows path into an input that does not exist is refused with the input" = {
      expr = followsErrors.missing.outPath;
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.pins\\.flake-compat: in `[^`]*/flake\\.lock`, the input `missing` follows `dependency/nothing`, and the input `dependency` has no input `nothing`";
      };
    };
    "test: follows paths that form a cycle are refused with the inputs" = {
      expr = followsErrors.cycleA.outPath;
      expectedError = {
        type = "ThrownError";
        msg = "lib\\.caisson\\.pins\\.flake-compat: in `[^`]*/flake\\.lock`, the input `cycleA` follows `cycleB`, through the input `cycleB`, which follows `cycleA`, and the\\s+follows paths of the input `cycleA`, the input `cycleB`, the input `cycleA`\\s+form a cycle";
      };
    };
    "test: a follows path of an input of an input that leads back to it is refused with the input" = {
      expr = followsErrors.dependency.inputs.loop.outPath;
      expectedError = {
        type = "ThrownError";
        msg = "the input `loop` of the lock node `dependency` follows `dependency/loop`, and the\\s+follows paths of the input `loop` of the lock node `dependency`, the input `loop` of the lock node `dependency`\\s+form a cycle";
      };
    };
  };

in
builtins.listToAttrs (
  builtins.map (name: {
    name = "test: ${name}";
    value = {
      expr = results.${name};
      expected = true;
    };
  }) (builtins.attrNames results)
)
// errors
