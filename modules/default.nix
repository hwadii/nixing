{ config, pkgs, ... }:

{
  imports = [
    ./gui
    ./tools
  ];

  home.username = "wadii";
  home.homeDirectory = "/home/wadii";
  home.sessionVariables.GOPATH = "$HOME/.local/share/go";

  xdg.userDirs = {
    enable = true;
    setSessionVariables = true;
    createDirectories = true;
    desktop = null;
    documents = "${config.home.homeDirectory}/docs";
    download = "${config.home.homeDirectory}/downloads";
    pictures = "${config.home.homeDirectory}/pics";
    music = "${config.home.homeDirectory}/music";
    videos = "${config.home.homeDirectory}/videos";
    projects = "${config.home.homeDirectory}/dev";
    templates = null;
    publicShare = null;
  };

  home.packages = with pkgs; [
    cmake
    fd
    firefox
    git
    hledger
    hunspell
    hunspellDicts.en_US
    hunspellDicts.fr-any
    mise
    mpv
    nixfmt
    nixfmt-tree
    qbittorrent
    ripgrep
    spotify
    unzip
    xdg-user-dirs
    xdg-utils
    zathura
    zip
  ];

  # This value determines the home Manager release that your
  # configuration is compatible with. This helps avoid breakage
  # when a new home Manager release introduces backwards
  # incompatible changes.
  #
  # You can update home Manager without changing this value. See
  # the home Manager release notes for a list of state version
  # changes in each release.
  home.stateVersion = "25.05";
}
