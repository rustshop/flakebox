{ pkgs, mkLib }:
let
  inherit (pkgs) lib;
  target = pkgs.stdenv.hostPlatform.config;
  cargoPrefix = "CARGO_TARGET_" + lib.toUpper (builtins.replaceStrings [ "-" ] [ "_" ] target);
  flakebox = mkLib pkgs {
    config.linker = {
      bald.enable = true;
      wild.enable = true;
      mold.enable = true;
    };
  };

  targetArgs = ((flakebox.mkStdTargets { }).default { }).args;
  clang = targetArgs."${cargoPrefix}_LINKER";
  rustFlags = targetArgs."${cargoPrefix}_RUSTFLAGS";
  ldPathArg = lib.removePrefix "link-arg=" (
    lib.findFirst (lib.hasPrefix "link-arg=--ld-path=") (throw "Bald must set Clang's --ld-path") (
      lib.splitString " " rustFlags
    )
  );

  crossTarget = if target == "x86_64-unknown-linux-gnu" then "aarch64-linux" else "x86_64-linux";
  crossCargoPrefix =
    if target == "x86_64-unknown-linux-gnu" then
      "CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU"
    else
      "CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU";
  crossRustFlags = f: ((f.mkStdTargets { }).${crossTarget} { }).args."${crossCargoPrefix}_RUSTFLAGS";
in
assert lib.assertMsg (
  crossRustFlags flakebox == crossRustFlags (mkLib pkgs { config.linker.mold.enable = true; })
) "Bald must not change the configured cross linker";
pkgs.runCommand "bald-linker"
  {
    nativeBuildInputs = [
      pkgs.binutils
      pkgs.rustc
    ];
  }
  ''
    cat > main.rs <<'EOF'
    fn main() {
        println!("linked with Bald");
    }
    EOF
    # Clang runs the same wrapped linker that the Rust link will use.
    ${clang} ${ldPathArg} -Wl,--version | grep -F '(bald-'
    rustc -C linker=${clang} -C debuginfo=2 ${rustFlags} main.rs
    test "$(./main)" = "linked with Bald"
    readelf -SW main | grep -E '[.]debug_info .* C +0'
    test ! -e main.bald-cache
    touch "$out"
  ''
