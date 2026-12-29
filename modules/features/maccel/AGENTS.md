# maccel — mouse acceleration driver and CLI/TUI

## Purpose
NIXPC-only feature for [Gnarus-G/maccel](https://github.com/Gnarus-G/maccel):
the out-of-tree `maccel` kernel module plus the `maccel` CLI/TUI for real-time
parameter tuning. Import is enabling; `hosts/NIXPC/default.nix` is the only
consumer.

## Ownership
- `default.nix` — imports upstream's `nixosModules.default` and sets this
  machine's switches (`enable`, `enableCli`, group membership).
- `_maccel-kernel.pkg.nix` — patched out-of-tree kernel module derivation
  (kbuild build/install), appended to `boot.extraModulePackages`; the module
  tree filters out upstream's raw package instead of forcing the shared list.
- `flake.nix` — the `maccel` input (follows `nixpkgs`).

## Local Contracts
- **Upstream's module owns the driver options; this feature owns the module
  package installation.** `hardware.maccel.*` comes from
  `inputs.maccel.nixosModules.default`; it adds `boot.kernelModules =
  [ "maccel" ]`, `boot.extraModprobeConfig`, the udev rules, and
  `users.groups.maccel`. Do not set `hardware.maccel.parameters` from a
  second module; tune it in this feature's `hardware.maccel` block.
- **The kernel module must go through kbuild's `modules_install`.** Current
  nixpkgs kernels enable `CONFIG_MODULE_COMPRESS_XZ` and
  `CONFIG_MODULE_SIG_ALL`. Upstream's module.nix copies a raw `maccel.ko`,
  skipping kbuild's `XZ`/`SIGN` steps, so the NixOS `linux-*-modules`
  aggregator aborts with `cat: kernel/drivers/usb/maccel.ko.cer: No such
  file or directory`. `_maccel-kernel.pkg.nix` installs through
  `modules_install` (`INSTALL_MOD_DIR=kernel/drivers/usb`), producing the
  `.ko.xz` + `.ko.cer` pair the aggregator expects. `default.nix` appends it
  to `boot.extraModulePackages` and overrides `system.modulesTree` to drop
  upstream's raw `maccel-dkms` entry; never `mkForce` the shared
  `boot.extraModulePackages` list because that removes nvidia-open and
  hid-tmff2 from the booted system. Re-check this when bumping the `maccel`
  input.
- **`enableCli = true` is what makes live tuning possible.** It installs the
  `maccel` binary (CLI, `maccel tui`), the `/var/opt/maccel/resets` tmpfiles
  directory, and the udev rules that `chgrp -R maccel`
  `/sys/module/maccel/parameters` and give `/dev/maccel` group `maccel`.
  Without it the driver is declarative-only.
- **Group membership is the non-sudo channel.** `users.groups.maccel.members`
  adds `config.dendritic.userName`. A new login session is needed for the
  group to appear in `id`, and the udev rule runs when the module is added, so
  after the first switch reboot (or `sudo modprobe maccel`) before running the
  TUI.
- **Live edits are session-only.** `maccel tui` / `maccel set` write the
  driver's sysfs attributes and revert at reboot. To persist a tuned curve,
  copy the values into `hardware.maccel.parameters` in `default.nix` and
  rebuild. Parameters left `null` keep the driver's defaults (mode `linear`,
  `sensMultiplier` 1.0, `accel` 0, ...); upstream converts floats to 64-bit
  fixed point at modprobe time.
- **No GUI exists upstream.** The TUI with its sensitivity graph is the only
  interactive frontend. `sy3c4ll/maccel-gui` is an abandoned WIP prototype:
  unlicensed, pinned to an old `maccel-core` revision, and its `main` runs on
  a mock store instead of sysfs. Do not package it as "the GUI".
- **No `hardware.maccel` option declarations belong here.** The docs options
  generator statically scans feature `*.nix` files; upstream owns the options,
  so this feature's generated options page stays empty and the NixOS manual
  covers `hardware.maccel.*`.

## Work Guidance
- Tune interactively as the normal user: `maccel tui` (or `maccel get all` /
  `maccel set ...`). `maccel --help` lists the CLI; the TUI switches modes
  between Linear, Natural, and Synchronous screens with its own key hints.
- Persist a curve by moving values into `hardware.maccel.parameters`; rebuild
  with the normal NIXPC switch.

## Verification
```sh
nix-instantiate --parse modules/features/maccel/default.nix
nix eval .#nixosConfigurations.NIXPC.config.hardware.maccel.enable --impure
nix eval .#nixosConfigurations.NIXPC.config.users.groups.maccel.members --impure
nix eval --raw .#nixosConfigurations.NIXPC.config.system.build.toplevel.drvPath --impure
nix build .#nixosConfigurations.NIXPC.config.system.build.toplevel --impure
```
An eval proves the module wiring; building the NIXPC toplevel proves the
kernel module compiles, compresses/signs through kbuild, and merges into
`linux-7.3.9-modules` cleanly.

## Child DOX Index
None.
