{ lib, config, ... }:
{

  options.cargo = {
    trimPaths.enable = lib.mkEnableOption "Cargo release-profile object path trimming" // {
      default = true;
      description = ''
        Set Cargo's release profile to `trim-paths = "object"` in Flakebox
        shells and Crane builds. This remaps source paths in compiled
        artifacts and can affect debuggers and profilers. The dev profile
        is unchanged.

        This environment default overrides the release-profile setting in
        `Cargo.toml`. Set this to `false` to let Cargo use the project's
        own settings.
      '';
    };

    pre-commit = {
      cargo-lock.enable = lib.mkEnableOption "cargo lock check in pre-commit hook" // {
        default = true;
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf config.cargo.pre-commit.cargo-lock.enable {
      git.pre-commit.hooks = {
        cargo_lock = ''
          # https://users.rust-lang.org/t/check-if-the-cargo-lock-is-up-to-date-without-building-anything/91048/5
          flakebox-in-each-cargo-workspace cargo update --workspace --locked -q
        '';
      };
    })
  ];
}
