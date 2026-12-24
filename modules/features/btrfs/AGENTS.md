# btrfs — btrfs support and scheduled scrub on every btrfs filesystem

## Purpose

Enables btrfs system support (`boot.supportedFilesystems.btrfs`) and NixOS'
`services.btrfs.autoScrub` (monthly) for every btrfs filesystem the host
declares in `config.fileSystems`. NIXPC imports it
(`modules/hosts/NIXPC/default.nix`): `/`, `/home`, `/nix` share the NVMe
volume and the two SATA data disks (`/mnt/2tb-storage`, `/mnt/2tb-ext4`) are
each their own device. Import IS enabling (`../AGENTS.md`).

## Ownership

- `default.nix` — `flake.nixosModules.btrfs` only.

## Local Contracts

- **`services.btrfs.autoScrub.fileSystems` is not set here.** Nixpkgs'
  default computes it from `config.fileSystems`: all `fsType = "btrfs"`
  entries, reduced to one mount point per unique `.device` (the first mount
  point for the device in attribute order wins). Subvolumes on one volume
  scrub once; each btrfs data disk is listed by its own mount point. Declare
  disks in `fileSystems` and the scrub timer follows — do not add a second
  list in this module.
- **`interval` is `lib.mkDefault "monthly"`.** A host overrides
  `services.btrfs.autoScrub.interval` directly (e.g. `"weekly"`); the feature
  declares no option of its own.
- **A host with no btrfs filesystem fails the nixpkgs assertion**
  (`enable -> fileSystems != []`) when importing this module. That is the
  correct signal: only import it on a host with at least one btrfs
  `fileSystems` entry (or add one explicitly to
  `services.btrfs.autoScrub.fileSystems`, which also accepts a block device
  path).
- **An absent `nofail` data disk fails its scrub unit, not boot.** The
  generated `btrfs-scrub@<escaped-mount>.timer` runs
  `btrfs-scrub@<escaped-mount>.service` with `RequiresMountsFor=<path>` and
  `Persistent = true`; the timer retries at the next interval. Expected for
  NIXPC's removable `data1`/`data2` mounts.

## Work Guidance

- New btrfs disks need only a `fileSystems` entry with `fsType = "btrfs"` —
  a scrub timer appears on the next switch. Do not list disks here.
- If a host needs a different cadence or an explicit path list, override
  `services.btrfs.autoScrub.{interval,fileSystems}` in that host's module;
  do not fork the feature.

## Verification

```sh
nix-instantiate --parse modules/features/btrfs/default.nix
nix eval .#nixosConfigurations.NIXPC.config.services.btrfs.autoScrub --impure
nix eval .#nixosConfigurations.NIXPC.config.systemd.targets.timers.wants --impure
```

The eval proves the option resolves to the expected fileSystems list and the
timer wants are scheduled; it does not prove a scrub started (`btrfs scrub
status` after the first timer run does).

## Child DOX Index

None.
