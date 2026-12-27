{
  pkgs,
  mkLib,
  full ? false,
}:
let
  inherit (pkgs) lib;

  onlyDrvs = lib.filterAttrs (_: lib.isDerivation);
in
onlyDrvs (
  lib.makeScope pkgs.newScope (
    self:
    let
      flakeboxLib = mkLib pkgs { };
      callPackage = self.newScope { inherit flakeboxLib; };
    in
    {
      workspaceSanity = callPackage ./workspace-sanity { };
      workspaceCross = callPackage ./workspace-cross-compile { inherit full; };
      customStdenv = callPackage ./custom-stdenv { };
      nextest = callPackage ./nextest { };
      sourceTests = callPackage ./source-tests.nix { };
      mergeArgsTests = callPackage ./mergeArgs-tests.nix { };
      craneMultiBuildTests = callPackage ./crane-multi-build-tests.nix { };
      cargoCrapModule = callPackage ./cargo-crap-module.nix { inherit mkLib; };
      cargoTrimPaths = callPackage ./cargo-trim-paths.nix { inherit mkLib; };
      astGrepModule = callPackage ./ast-grep-module.nix { inherit mkLib; };
      astGrepRules = callPackage ./ast-grep-rules.nix { };
      valeModule = callPackage ./vale-module.nix { inherit mkLib; };
      gitHooks = callPackage ./git-hooks.nix { inherit mkLib; };
    }
    //
      lib.optionalAttrs
        (lib.elem pkgs.stdenv.hostPlatform.config [
          "x86_64-unknown-linux-gnu"
          "aarch64-unknown-linux-gnu"
        ])
        {
          baldLinker = callPackage ./bald-linker.nix { inherit mkLib; };
        }
    // lib.optionalAttrs (pkgs.stdenv.buildPlatform.system == "x86_64-linux") {
      crossLinkerCompression = callPackage ./cross-linker-compression.nix { };
      linkerCompatibility = callPackage ./linker-compatibility.nix { inherit mkLib; };
      cellAwareCrossInputs = callPackage ./cell-aware-cross-inputs { };
    }
  )
)
