{ config, pkgs, ... }:

{
  imports = [
    ../tools/shell.nix
    ../tools/git.nix
    ./emacs.nix
  ];

  home.username = "wadii";
  home.homeDirectory = "/Users/wadii";

  xdg.enable = true;

  home.packages = with pkgs; [
    claude-code-bin
    cmake
    delta
    enchant
    fd
    mise
    nixfmt-rfc-style
    ripgrep
    unzip
  ];

  home.stateVersion = "25.05";
}
