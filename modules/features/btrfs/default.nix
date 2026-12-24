# Btrfs system support and a scheduled scrub on every btrfs filesystem.
#
# Import IS enabling (`../AGENTS.md`): NIXPC imports this module. ASAHI can
# import it too once it declares a btrfs filesystem — nixpkgs asserts at
# least one when `services.btrfs.autoScrub.enable` is true.
#
# `fileSystems` is deliberately left to the nixpkgs default: every
# `config.fileSystems` entry with `fsType = "btrfs"`, reduced to one mount
# point per unique `.device` (the first mount point for that device in
# attribute order). Subvolumes mounted at `/`, `/home`, `/nix` on one volume
# therefore scrub once through `/`, and every btrfs data disk gets its own
# mount point and timer without naming disks here. `interval` is `mkDefault`
# so a host overrides `services.btrfs.autoScrub.interval` directly.
{ ... }:
{
  flake.nixosModules.btrfs =
    { lib, ... }:
    {
      boot.supportedFilesystems.btrfs = lib.mkDefault true;

      services.btrfs.autoScrub = {
        enable = true;
        interval = lib.mkDefault "monthly";
      };
    };
}
