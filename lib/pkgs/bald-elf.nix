{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:
let
  assets = {
    x86_64-linux = {
      arch = "x64";
      hash = "sha256-Lni7Wb7jjxd5jNKJKuEphfsp+mISdm0Hz9BYFEzhM4M=";
    };
    aarch64-linux = {
      arch = "arm64";
      hash = "sha256-hM204x7gQ/fpflcQM6xvWoIT61yt9X0YbahDUG4Qz0E=";
    };
  };
  asset = assets.${stdenv.hostPlatform.system};
in
stdenv.mkDerivation (finalAttrs: {
  pname = "bald-elf";
  version = "1.0.1";
  src = fetchurl {
    url = "https://github.com/kevinheavey/bald/releases/download/v${finalAttrs.version}/bald-linker-bald-elf-linux-${asset.arch}-gnu-${finalAttrs.version}.tgz";
    inherit (asset) hash;
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 bin/bald-elf "$out/bin/bald-elf"
    install -Dm644 LICENSE "$out/share/licenses/bald-elf/LICENSE"
    cp -r licenses "$out/share/licenses/bald-elf/dependencies"
    runHook postInstall
  '';

  meta = {
    description = "Bald linker for ELF";
    homepage = "https://github.com/kevinheavey/bald";
    license = lib.licenses.mit;
    mainProgram = "bald-elf";
    platforms = builtins.attrNames assets;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
