{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    matchBlocks = {
      exondation = {
        user = "wadii";
        hostname = "65.108.216.101";
        forwardAgent = true;
      };

      github = {
        hostname = "github.com";
        user = "git";
        forwardAgent = true;
      };

      balerion = {
        user = "wadii";
        forwardAgent = true;
      };
    };
  };
}
