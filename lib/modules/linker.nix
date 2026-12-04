{ lib, config, ... }:
let
  inherit (lib) types;
in
{
  options.linker = {
    bald.enable = lib.mkEnableOption ''
      experimental Bald ELF linking for native x86-64 and AArch64 GNU/Linux
      Rust targets. On those targets it takes precedence over Wild and Mold.
      This prototype runs full links without Bald's relink cache. Other targets
      and the shell's C/C++ linker keep their existing settings
    '';
    wild = {
      enable = lib.mkEnableOption "wild linker support" // {
        default = true;
      };
    };
    mold = {
      enable = lib.mkEnableOption "mold linker support" // {
        default = false;
      };
    };
  };
}
