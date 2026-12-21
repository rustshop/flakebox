{
  lib,
  fetchCrate,
  rustPlatform,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "cargo-gamma";
  version = "0.9.3";

  src = fetchCrate {
    inherit (finalAttrs) pname version;
    hash = "sha256-bCZj+ILCDWLWn33kQmErbBiyRIHSYj63j9a6enXNbR4=";
  };

  cargoHash = "sha256-NxrzvDhxyWG6kFGi5NM5tGL3h6bmlepyurJFZRE5x/8=";

  meta = {
    description = "Mutation testing for Rust projects";
    homepage = "https://github.com/microsoft/ox-tools/tree/main/crates/cargo-gamma";
    license = lib.licenses.mit;
    mainProgram = "cargo-gamma";
  };
})
