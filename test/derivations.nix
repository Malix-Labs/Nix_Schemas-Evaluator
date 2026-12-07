{ lib, flake }:
let
  targetFlake = "path:" + toString ./_fixtures/minimal-complete-flake;
  evaluator = flake { inherit targetFlake; };

  # Full collection in safe mode
  allDerivationsSafe = evaluator.derivations {
    safe = true;
  };

  # Path-selected collection
  selectedDerivations = evaluator.derivations {
    paths = [
      [
        "packages"
        "x86_64-linux"
        "hello"
      ]
    ];
    safe = true;
  };

  # Verify hello derivation
  helloDrv = allDerivationsSafe.packages.x86_64-linux.hello;

  tests = {
    # 1. Preserves raw derivation thunk (type = "derivation", drvPath, outPath)
    testPreservesRawDerivationThunk = {
      expr = {
        isDrv = lib.isDerivation helloDrv;
        inherit (helloDrv) type;
        hasDrvPath = lib.isString helloDrv.drvPath;
        hasOutPath = lib.isString helloDrv.outPath;
      };
      expected = {
        isDrv = true;
        type = "derivation";
        hasDrvPath = true;
        hasOutPath = true;
      };
    };

    # 2. Output shape preserves flake hierarchy (packages.x86_64-linux.<name>)
    testPreservesHierarchy = {
      expr = allDerivationsSafe.packages ? x86_64-linux;
      expected = true;
    };

    # 3. Fault tolerance: broken packages and throwing packages are omitted in safe mode
    testFaultToleranceInSafeMode = {
      expr = {
        hasHello = allDerivationsSafe.packages.x86_64-linux ? hello;
        hasTestPkg = allDerivationsSafe.packages.x86_64-linux ? test-package;
        # throwing-package threw in its derivation name or attributes, so it should not crash the collector
        hasThrowing = allDerivationsSafe.packages.x86_64-linux ? throwing-package;
        # not-a-derivation was an attrset without type = derivation, must be omitted
        hasNotDrv = allDerivationsSafe.packages.x86_64-linux ? not-a-derivation;
      };
      expected = {
        hasHello = true;
        hasTestPkg = true;
        hasThrowing = false;
        hasNotDrv = false;
      };
    };

    # 4. Path selection returns only requested derivations
    testPathSelection = {
      expr = {
        hasHello = selectedDerivations.packages.x86_64-linux ? hello;
        hasTestPkg = selectedDerivations.packages.x86_64-linux ? test-package;
      };
      expected = {
        hasHello = true;
        hasTestPkg = false;
      };
    };

    # 5. Flat select adapter flattens paths and filters by system
    testSelectFlattensAndFiltersBySystem =
      let
        selectedFlat = evaluator.select { system = "x86_64-linux"; };
      in
      {
        expr = {
          hasHello = selectedFlat ? "packages.x86_64-linux.hello";
          hasHelloDarwin = selectedFlat ? "packages.x86_64-darwin.hello";
          isDrv = lib.isDerivation selectedFlat."packages.x86_64-linux.hello";
        };
        expected = {
          hasHello = true;
          hasHelloDarwin = false;
          isDrv = true;
        };
      };

    # 6. Flat select adapter defaults to system = null (preserves all systems)
    testSelectDefaultPreservesAllSystems =
      let
        selectedFlat = evaluator.select { };
      in
      {
        expr = {
          hasHello = selectedFlat ? "packages.x86_64-linux.hello";
          hasHelloArm = selectedFlat ? "packages.aarch64-linux.hello";
          hasHelloDarwin = selectedFlat ? "packages.aarch64-darwin.hello";
        };
        expected = {
          hasHello = true;
          hasHelloArm = true;
          hasHelloDarwin = true;
        };
      };

    # 7. Lazy systems collector returns sorted systems and respects paths filter
    testSystemsCollector = {
      expr = {
        all = evaluator.systems { };
        linuxPkgOnly = evaluator.systems {
          paths = [
            [
              "packages"
              "x86_64-linux"
              "hello"
            ]
          ];
        };
        darwinPkgOnly = evaluator.systems {
          paths = [
            [
              "packages"
              "aarch64-darwin"
              "hello"
            ]
          ];
        };
        missingLeaf = evaluator.systems {
          paths = [
            [
              "packages"
              "x86_64-linux"
              "does-not-exist"
            ]
          ];
        };
      };
      expected = {
        all = [
          "aarch64-darwin"
          "aarch64-linux"
          "riscv64-linux"
          "x86_64-darwin"
          "x86_64-linux"
        ];
        linuxPkgOnly = [ "x86_64-linux" ];
        darwinPkgOnly = [ "aarch64-darwin" ];
        missingLeaf = [ ];
      };
    };
  };

  results = lib.mapAttrs (
    name: test:
    if test.expr == test.expected then
      "pass"
    else
      throw "Test '${name}' failed: expected ${builtins.toJSON test.expected}, got ${builtins.toJSON test.expr}"
  ) tests;
in
results
