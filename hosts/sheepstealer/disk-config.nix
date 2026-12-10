# Framework Laptop 13 Pro (Intel Core Ultra Series 3): single NVMe drive.
#
#   nvme0n1
#   ├─ ESP   1G   vfat   /boot
#   └─ luks  rest LUKS2 "cryptroot"
#      └─ btrfs
#         ├─ @root  /
#         ├─ @home  /home
#         ├─ @nix   /nix
#         └─ @swap  /.swapvol  (swapfile, sized for hibernation)
#
# disko asks for the LUKS passphrase when formatting; it is typed at boot.
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/nvme0n1";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          priority = 1;
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        luks = {
          size = "100%";
          content = {
            type = "luks";
            name = "cryptroot";
            settings.allowDiscards = true;
            content = {
              type = "btrfs";
              extraArgs = [ "-f" ];
              subvolumes = {
                "@root" = {
                  mountpoint = "/";
                  mountOptions = [
                    "compress=zstd"
                    "noatime"
                  ];
                };
                "@home" = {
                  mountpoint = "/home";
                  mountOptions = [
                    "compress=zstd"
                    "noatime"
                  ];
                };
                "@nix" = {
                  mountpoint = "/nix";
                  mountOptions = [
                    "compress=zstd"
                    "noatime"
                  ];
                };
                "@swap" = {
                  mountpoint = "/.swapvol";
                  mountOptions = [ "noatime" ];
                  # Hibernation needs room for the RAM image: matches the 32G of RAM.
                  swap.swapfile.size = "32G";
                };
              };
            };
          };
        };
      };
    };
  };
}
