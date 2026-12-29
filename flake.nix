{
  description = "Toolkit for building Nix Flake development environments for Rust projects";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";

    systems.url = "github:nix-systems/default";
    flake-utils.url = "github:numtide/flake-utils";
    flake-utils.inputs.systems.follows = "systems";

    crane = {
      url = "github:ipetkov/crane/v0.24.0";
    };

    fenix = {
      url = "github:nix-community/fenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    android-nixpkgs = {
      # Keep the emulator build fix and use stable platform-tools 37.0.1,
      # whose archives match Google's repository metadata.
      url = "github:tadfisher/android-nixpkgs?rev=1d5e41f183a3e69cc99678bfa82483adf3a60b0a";
      inputs.flake-utils.follows = "flake-utils";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs =
    {
      flake-utils,
      nixpkgs,
      crane,
      fenix,
      android-nixpkgs,
      ...
    }@inputs:
    let
      overlays.default = final: prev: {
        cargo-crap = final.callPackage ./lib/pkgs/cargo-crap.nix { };

        # Use upstream's agent-aware pager before the change reaches a release.
        # https://github.com/nextest-rs/nextest/pull/3798
        cargo-nextest = prev.cargo-nextest.overrideAttrs (
          old:
          {
            version = "0.9.154-unstable-2026-12-29";
            src = prev.fetchFromGitHub {
              owner = "nextest-rs";
              repo = "nextest";
              rev = "a2516eecead2a5c580a833bc06d6029bf999cbfe";
              hash = "sha256-XPrFHbtgmcJzEybVVZnTQ4b5RGHCjIICh+A6VU7rmRY=";
            };
            # Pin dependencies too: consumers can follow an older nixpkgs.
            cargoHash = "sha256-6SsGH3H5x7r0jXW4oLL+CJ7kTb3rJ+xE5eP4tLprctY=";
          }
          // prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
            # The nixpkgs dtrace patch no longer applies. At this revision,
            # default-no-update only enables USDT, which nixpkgs disables on macOS.
            patches = builtins.filter (patch: baseNameOf patch != "no-dtrace-macos.patch") (old.patches or [ ]);
            buildFeatures = [ ];
          }
        );

        wild-unwrapped =
          let
            version = "0.9.0";
            src = prev.fetchFromGitHub {
              owner = "wild-linker";
              repo = "wild";
              rev = version;
              hash = "sha256-v4lPgZDPvRTAekkU9Vku9llgpOsaVtKt91VFUGrEeKw=";
            };
            cargo = fenix.packages.${final.stdenv.hostPlatform.system}.latest.cargo;
            rustc = fenix.packages.${final.stdenv.hostPlatform.system}.latest.rustc;
            rustPlatform = final.makeRustPlatform {
              inherit cargo rustc;
            };
          in
          prev.wild-unwrapped.overrideAttrs (old: {
            inherit version src;
            cargoDeps = rustPlatform.fetchCargoVendor {
              inherit src;
              name = "wild-unwrapped-${version}-vendor";
              hash = "sha256-ADJLtTRXcVWcbvgwXvCs0wxcGp2XP1LZJUJ4hpuzVHQ=";
            };
            buildInputs = (old.buildInputs or [ ]) ++ [ final.zstd ];
            postFixup = (old.postFixup or "") + ''
              patchelf --add-rpath ${final.lib.makeLibraryPath [ final.zstd ]} $out/bin/wild
            '';
            nativeBuildInputs = [
              cargo
              rustc
              rustPlatform.cargoSetupHook
              rustPlatform.cargoBuildHook
              rustPlatform.cargoInstallHook
            ]
            ++ final.lib.filter (
              input:
              let
                inputString = toString input;
              in
              !(final.lib.hasInfix "cargo-setup-hook" inputString)
              && !(final.lib.hasInfix "cargo-build-hook" inputString)
              && !(final.lib.hasInfix "cargo-install-hook" inputString)
            ) (old.nativeBuildInputs or [ ]);
          });

        wild = prev.wild.override {
          bintools = final.wild-unwrapped;
        };
      };

      mkLib =
        pkgs:
        import ./lib {
          inherit
            pkgs
            crane
            fenix
            android-nixpkgs
            nixpkgs
            ;
        };

    in
    {
      inherit overlays;

      templates = {
        default = {
          path = ./templates/default;
          description = "Flakebox default project template";
        };
      };

      lib = {
        inherit mkLib;
      };
    }
    // flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ overlays.default ];
        };

        flakeboxLib = mkLib pkgs {
          config = {
            github.ci = {
              enable = true;
              cachixRepo = "rustshop";
              # nixos-26.11 is intentionally ahead of flake-checker's supported branch list.
              flakeSelfCheck.checkSupported = false;
            };
            just.importPaths = [
              "justfile.custom"
            ];
            motd = {
              enable = true;
              command = ''
                >&2 echo "Welcome to Flakebox dev env"
              '';
            };
          };
        };

        src = flakeboxLib.source.fromPaths {
          root = ./.;
          paths = [
            "Cargo.toml"
            "Cargo.lock"
            ".cargo"
            "flakebox-bin"
          ];
          filter = flakeboxLib.source.filters.excludeDirectoriesNamed [ "specs" ];
        };

        outputs = (flakeboxLib.craneMultiBuild { }) (
          craneLib':
          let
            craneLib = (
              craneLib'.overrideArgs {
                pname = "flexbox";
                nativeBuildInputs = [
                  pkgs.mold
                ];
                inherit src;
              }
            );
          in
          rec {
            workspaceDeps = craneLib.buildWorkspaceDepsOnly { };
            workspaceBuild = craneLib.buildWorkspace {
              cargoArtifacts = workspaceDeps;
            };
            flakebox = craneLib.buildPackage { };
            flakeboxGroup = craneLib.buildPackageGroup {
              packages = [ "flakebox" ];
              mainProgram = "flakebox";
            };
          }
        );

        checks =
          pkgs.callPackages ./checks {
            inherit pkgs;
            mkLib = mkLib;
          }
          // {
            flakebox = flakeboxLib.flakeboxBin;
            docs = flakeboxLib.docs;
          };
      in
      nixpkgs.lib.optionalAttrs (builtins.elem system nixpkgs.lib.systems.flakeExposed) {
        inherit checks;

        packages = {
          cargo-crap = pkgs.cargo-crap;
          cargo-gamma = pkgs.callPackage ./lib/pkgs/cargo-gamma.nix {
            # cargo-gamma needs Rust 1.97 even when a consumer follows older nixpkgs.
            rustPlatform = pkgs.makeRustPlatform {
              inherit (fenix.packages.${system}.stable) cargo rustc;
            };
          };
          bootstrap = pkgs.writeShellScriptBin "flakebox-bootstrap" "exec ${pkgs.bash}/bin/bash ${./bin/bootstrap.sh} ${./bin/bootstrap.flake.nix} \"$@\"";
          root = flakeboxLib.root;
          default = flakeboxLib.flakeboxBin;
          docs = flakeboxLib.docs;
        };

        legacyPackages = outputs // {
          fullChecks =
            (pkgs.callPackages ./checks {
              inherit pkgs;
              mkLib = mkLib;
              full = true;
            }).workspaceCross;
        };

        devShells = flakeboxLib.mkShells {
          packages = [ pkgs.mdbook ];
        };

      }
    );
}
