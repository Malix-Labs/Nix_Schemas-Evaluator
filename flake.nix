{
  description = "Pure, lazy, and failure-tolerant Nix Schemas Evaluator";

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    template-nix = {
      url = "github:Malix-Labs/Template-Nix";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        flake-parts.follows = "flake-parts";
      };
    };

    flake-schemas.url = "github:DeterminateSystems/flake-schemas";
    nixpkgs-pr553364.url = "github:NixOS/nixpkgs/pull/553364/head";
  };

  nixConfig = {
    extra-experimental-features = [
      "nix-command"
      "flakes"
      "pipe-operators"
    ];
    lint-url-literals = "warn";
    log-lines = 50;
  };

  outputs =
    inputs@{ flake-parts, template-nix, ... }:
    let
      lib-extended =
        if inputs.nixpkgs.lib.options ? optionToDoc then
          inputs.nixpkgs.lib
        else
          inputs.nixpkgs-pr553364.lib;

      evalLib = import ./lib {
        inherit (inputs) nixpkgs flake-schemas;
        optionToDoc = lib-extended.options;
      };
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        flake-parts.flakeModules.partitions
        template-nix.flakeModules.default
      ];

      partitionedAttrs.checks = "fixtures";

      partitions.fixtures = {
        extraInputsFlake = ./checks;
        module = import ./checks/flake-module.nix;
      };

      perSystem =
        {
          config,
          pkgs,
          ...
        }:
        let
          inherit (pkgs) lib;
          evaluation = import ./src/evaluation.nix { inherit lib; };

          testSuites = [
            (import ./test/nested-failure.nix { inherit lib evaluation; })
            (import ./test/serialization.nix { inherit lib evaluation; })
            (import ./test/inventory.nix {
              inherit lib;
              inherit (evalLib) flake;
            })
            (import ./test/manifest.nix {
              inherit lib;
              inherit (evalLib) flake;
            })
            (import ./test/manifest-selection.nix {
              inherit lib;
              inherit (evalLib) flake;
            })
            (import ./test/derivations.nix {
              inherit lib;
              inherit (evalLib) flake;
            })
            (import ./test/options.nix {
              inherit lib;
              inherit (evalLib) flake;
            })
            (import ./test/frameworks.nix {
              inherit lib;
              inherit (evalLib) flake;
            })
          ];

          allPassing = lib.all (suite: lib.all (v: v == "pass") (lib.attrValues suite)) testSuites;

          unit-tests =
            assert allPassing;
            pkgs.runCommand "unit-tests" { } "touch $out";
        in
        {
          pre-commit.settings.hooks = {
            shfmt.enable = true;
            shellcheck.enable = true;
            rumdl.excludes = [
              "^docs/PLAN\\.md$"
            ];
          };

          packages = {
            inherit unit-tests;
            default = unit-tests;
          };

          checks = {
            inherit (config.packages) unit-tests;
          };
        };

      flake = {
        lib = {
          inherit (evalLib) flake select;
        };
      };
    };
}
