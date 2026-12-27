{
  pkgs,
  mergeArgs,
  withCargoProfileEnv,
  ...
}:
let
  lib = pkgs.lib;
in
craneLib:
craneLib.overrideScope (
  self: prev: {
    cargoProfile = "release";
    toolchainName = null;

    args = {
      # https://github.com/ipetkov/crane/issues/76#issuecomment-1296025495
      installCargoArtifactsMode = "use-zstd";
      doCheck = false;

      # without this any buildInputs and nativeBuildInputs can cause cargo's ./target invalidations
      strictDeps = true;
      buildInputs = lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
        pkgs.libiconv
        # pkgs.darwin.apple-sdk.frameworks.Security
      ];
    };

    argsDepsOnly = { };

    mkCargoDerivation =
      args:
      let
        mergedArgs = {
          CARGO_PROFILE = self.cargoProfile;
        }
        // (mergeArgs self.args args);

        argsWithBuildTarget =
          mergedArgs
          // (lib.optionalAttrs (mergedArgs ? CARGO_BUILD_TARGET) {
            pname = "${mergedArgs.pname}-${mergedArgs.CARGO_BUILD_TARGET}";
          });
        argsWithBuildProfile =
          argsWithBuildTarget
          // (lib.optionalAttrs (mergedArgs.CARGO_PROFILE or "release" != "release") {
            pname = "${argsWithBuildTarget.pname}-${mergedArgs.CARGO_PROFILE}";
          });
      in
      prev.mkCargoDerivation (withCargoProfileEnv argsWithBuildProfile);

    # functions that don't lower to `mkCargoDerivation` or lower too late it requires `args.src`
    buildDepsOnly =
      args:
      let
        mergedArgs = {
          CARGO_PROFILE = self.cargoProfile;
        }
        // mergeArgs (mergeArgs self.args self.argsDepsOnly) args;
      in
      prev.buildDepsOnly (
        # get rid of `warning: buildDepsOnly will ignore `src` when `dummySrc` is specified` warning,
        # in particular when combining args and argsDepsOnly
        lib.attrsets.removeAttrs mergedArgs (if mergedArgs ? dummySrc then [ "src" ] else [ ])
      );

    crateNameFromCargoToml = args: prev.crateNameFromCargoToml (mergeArgs self.args args);

    mkDummySrc = args: prev.mkDummySrc (mergeArgs self.args args);

    buildPackage =
      args:
      prev.buildPackage (
        let
          mergedArgs = mergeArgs self.args args;
        in
        (
          mergedArgs
          // {
            # implicit deps building is breaking caching somehow, so we need to do it ourselves here
            cargoArtifacts =
              mergedArgs.cargoArtifacts or (self.buildDepsOnly (
                mergedArgs
                // {
                  installCargoArtifactsMode = mergedArgs.installCargoArtifactsMode or "use-zstd";
                  # NB: we intentionally don't run any caller-provided hooks here since they might fail
                  # if they require any files that have been omitted by the source dummification.
                  # However, we still _do_ want to run the installation hook with the actual artifacts
                  installPhase = "prepareAndInstallCargoArtifactsDir";
                }
              ));
          }
        )
      );

    buildTrunkPackage = args: prev.buildTrunkPackage (mergeArgs self.args args);

    cargoNextest =
      args:
      prev.cargoNextest (
        mergeArgs {
          env = {
            NEXTEST_SHOW_PROGRESS = "none";
            NEXTEST_STATUS_LEVEL = "none";
          };
        } args
      );

    # causes issues
    vendorCargoDeps = args: prev.vendorCargoDeps (mergeArgs self.args args);

    buildWorkspaceDepsOnly =
      origArgs:
      let
        args = builtins.removeAttrs origArgs [ "pname" ];
        pname =
          if builtins.hasAttr "pname" origArgs then
            "${origArgs.pname}-workspace"
          else if builtins.hasAttr "pname" self.args then
            "${self.args.pname}-workspace"
          else
            null;
      in
      self.buildDepsOnly (
        (lib.optionalAttrs (pname != null) {
          inherit pname;
        })
        // {
          buildPhaseCargoCommand = "cargoWithProfile check --workspace --all-targets --locked ; cargoWithProfile doc --workspace --locked --no-deps; cargoWithProfile build --locked --workspace --all-targets";
        }
        // args
      );

    buildWorkspace =
      origArgs:
      let
        args = builtins.removeAttrs origArgs [ "pname" ];
        pname =
          if builtins.hasAttr "pname" origArgs then
            "${origArgs.pname}-workspace"
          else if builtins.hasAttr "pname" self.args then
            "${self.args.pname}-workspace"
          else
            null;
      in
      self.mkCargoDerivation (
        (
          (lib.optionalAttrs (pname != null) {
            inherit pname;
          })
          // {
            buildPhaseCargoCommand = "cargoWithProfile check --workspace --all-targets --locked ; cargoWithProfile doc --workspace --locked --no-deps; cargoWithProfile build --locked --workspace --all-targets";
            doCheck = false;
          }
          // args
        )
      );

    buildCommand =
      origArgs:
      self.mkCargoDerivation (
        let
          args = builtins.removeAttrs origArgs [
            "cmd"
            "buildPhaseCargoCommand"
          ];
        in
        (
          {
            doInstallCargoArtifacts = false;
          }
          // {
            pname =
              if builtins.hasAttr "pname" origArgs then
                "${origArgs.pname}-cmd"
              else if builtins.hasAttr "pname" self.args then
                "${self.args.pname}-cmd"
              else
                null;
            buildPhaseCargoCommand = origArgs.cmd;
            doCheck = false;
          }
          // args
        )
      );

    # Compile a group of packages together
    #
    # This unifies their cargo features and avoids building common dependencies multiple
    # times, but will produce a derivation with all listed packages.
    buildPackageGroup =
      {
        pname ? null,
        packages,
        mainProgram ? null,
        ...
      }@origArgs:
      let
        args = builtins.removeAttrs origArgs [
          "mainProgram"
          "pname"
          "packages"
        ];
        pname =
          if builtins.hasAttr "pname" origArgs then
            "${origArgs.pname}-group"
          else if builtins.hasAttr "pname" self.args then
            "${self.args.pname}-group"
          else
            null;
        # "--package x --package y" args passed to cargo
        pkgsArgs = lib.strings.concatStringsSep " " (builtins.map (name: "--package ${name}") packages);

        deps = self.buildDepsOnly (
          args
          // (lib.optionalAttrs (pname != null) {
            inherit pname;
          })
          // {
            cargoExtraArgs = "${pkgsArgs}";
          }
        );
      in
      self.buildPackage (
        args
        // (lib.optionalAttrs (pname != null) {
          inherit pname;
        })
        // {
          cargoArtifacts = deps;
          meta = lib.optionalAttrs (mainProgram != null) {
            inherit mainProgram;
          };
          cargoExtraArgs = "${pkgsArgs}";
        }
      );

    overrideArgs = args: self.overrideScope (self: prev: { args = mergeArgs prev.args args; });
    overrideArgs' = f: self.overrideScope (self: prev: { args = prev.args // f prev.args; });
    overrideArgs'' = f: self.overrideScope (self: prev: { args = prev.args // f self prev.args; });
    overrideArgsDepsOnly =
      args: self.overrideScope (self: prev: { argsDepsOnly = mergeArgs prev.argsDepsOnly args; });
    overrideArgsDepsOnly' =
      f: self.overrideScope (self: prev: { argsDepsOnly = prev.argsDepsOnly // f prev.argsDepsOnly; });
    overrideArgsDepsOnly'' =
      f:
      self.overrideScope (self: prev: { argsDepsOnly = prev.argsDepsOnly // f self prev.argsDepsOnly; });
    overrideProfile = cargoProfile: self.overrideScope (self: prev: { inherit cargoProfile; });
    overrideToolchainName = toolchainName: self.overrideScope (self: prev: { inherit toolchainName; });
    mapWithProfiles =
      f: profiles:
      builtins.listToAttrs (
        builtins.map (cargoProfile: {
          name = cargoProfile;
          value = f (self.overrideProfile cargoProfile);
        }) profiles
      );
    mapWithToolchains =
      f: toolchains:
      builtins.mapAttrs (
        toolchainName: toolchain: f ((self.overrideToolchainName toolchainName).overrideArgs toolchain.args)
      ) toolchains;
    mapWithToolchains' =
      f: toolchains:
      builtins.mapAttrs (
        toolchainName: toolchain:
        f toolchainName (
          (self.overrideToolchainName toolchainName).overrideArgs (
            { inherit toolchainName; } // toolchain.args
          )
        )
      ) toolchains;
  }
)
