{
  pkgs,
  flakeboxLib,
  mkLib,
}:
let
  src = pkgs.runCommand "cargo-trim-paths-source" { } ''
    mkdir -p "$out/src"
    cat > "$out/Cargo.toml" <<'EOF'
    [package]
    name = "cargo-trim-paths"
    version = "0.1.0"
    edition = "2024"

    [profile.release]
    trim-paths = "none"
    EOF
    echo 'fn main() {}' > "$out/src/main.rs"
  '';
  disabledLib = mkLib pkgs {
    config.cargo.trimPaths.enable = false;
  };
  check =
    flakebox: name: args: expected:
    (flakebox.mkStdToolchains { }).default.craneLib.buildCommand (
      {
        pname = "cargo-trim-paths-${name}";
        version = "0.1.0";
        inherit src;
        cargoArtifacts = null;
        cargoVendorDir = null;
        cmd = ''
          cargoWithProfile build --offline -vv > cargo.log 2>&1 || {
            cat cargo.log >&2
            exit 1
          }
          if grep -Fq -- '--remap-path-scope=object' cargo.log; then
            actual=enabled
          else
            actual=disabled
          fi
          test "$actual" = ${expected} || {
            cat cargo.log >&2
            exit 1
          }
        '';
      }
      // args
    );
in
pkgs.linkFarmFromDrvs "cargo-trim-paths" [
  (check flakeboxLib "enabled" { } "enabled")
  (check disabledLib "disabled" { } "disabled")
  (check flakeboxLib "override" { CARGO_PROFILE_RELEASE_TRIM_PATHS = "none"; } "disabled")
  (check flakeboxLib "env-override" { env.CARGO_PROFILE_RELEASE_TRIM_PATHS = "none"; } "disabled")
]
