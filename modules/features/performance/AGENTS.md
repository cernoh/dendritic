# performance — NIXPC full-performance profile

## Purpose
NIXPC-only feature that makes the machine boot and stay at its full performance
envelope. Counterpart to `system/watt` (ASAHI-only, battery-life first). Import
is enabling; `hosts/NIXPC/default.nix` is the only consumer.

## Ownership
`default.nix` exports `flake.nixosModules.performance` and owns every knob it
sets. No home-manager half, no `_*.pkg.nix`, no config tree.

## Local Contracts
- **Export is `performance`, not `desktop`.** `attrs/desktop` already publishes
  `flake.nixosModules.desktop`; a second module with that name breaks the
  flake-parts `lazyAttrsOf raw` merge. The directory name is `performance` so
  export, folder and option prefix agree.
- **Never import on ASAHI.** `system/watt` force-disables PPD and runs TLP for
  battery life there; importing this feature would fight it. NIXPC has no
  battery, and this is the only host that imports it.
- **PPD/TLP/auto-cpufreq are force-disabled, not merely unset.** PPD's unit is
  `After=multi-user.target` and re-applies its saved profile after other units,
  so leaving it enabled can undo these settings. The Dux shell's profile
  switcher will show no daemon; that is the accepted cost of "always maximum".
- **The governor is NixOS's, EPP/boost are ours.** `powerManagement.cpuFreqGovernor`
  is the only option that owns a governor. `energy_performance_preference` and
  `cpufreq/boost` have no NixOS option, so `performance-cpu.service` writes them
  per thread with `|| true` (an offline CPU or a kernel without the sysfs file
  must not fail the boot).
- **The GPU limit is read from hardware, not hardcoded.** `performance-nvidia.service`
  queries `power.max_limit` through the `nvidia-smi` of
  `config.hardware.nvidia.package.bin` — the driver channel is chosen in
  `hosts/NIXPC/nixpcConfiguration.nix` and floats with the pin. A non-numeric
  answer leaves the limit unchanged instead of failing the unit. `nvidia-smi`
  lives in the driver's `bin` output, never in `pkgs.nvidia_x11` (no such attr).
- **No kernel flags.** `idle=halt`, `processor.max_cstate=1`, `pcie_aspm=off`
  and `amd_pstate=active` are deliberately absent: they buy latency headroom at
  the cost of stability/heat and are not needed for a desktop that already runs
  `amd-pstate-epp`. Revisit only with measurements, not by default.
- **`hardware.nvidia.dynamicBoost.enable` is off on purpose.** `nvidia-powerd`
  is a laptop Dynamic Boost daemon; NIXPC is a single-GPU desktop, so the
  service has no power budget to borrow from. Raising the card's own limit is
  the desktop-correct way to use all of its power.

## Work Guidance
- Adding another knob: prefer an existing NixOS option; otherwise a oneshot
  that writes sysfs and tolerates missing files, ordered after the driver unit.
- Keep the two oneshots idempotent — they run on every boot.
- Do not add battery-oriented tunables here; that is `system/watt`'s scope.

## Verification
- `nix-instantiate --parse modules/features/performance/default.nix`
- `nix eval --impure --raw .#nixosConfigurations.NIXPC.config.powerManagement.cpuFreqGovernor` → `performance`
- `nix eval --impure --json .#nixosConfigurations.NIXPC.config.services.power-profiles-daemon.enable` → `false`
- `nix eval --impure --json .#nixosConfigurations.NIXPC.config.hardware.nvidia.nvidiaPersistenced` → `true`
- `nix eval --impure --json .#nixosConfigurations.NIXPC.config.services.irqbalance.enable` → `true`
- `nix flake check --impure`
- After a switch on NIXPC: `systemctl is-active performance-cpu performance-nvidia nvidia-persistenced irqbalance`;
  `cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor` and
  `…/energy_performance_preference` are `performance`, `/sys/devices/system/cpu/cpufreq/boost` is `1`;
  `nvidia-smi --query-gpu=power.limit,power.max_limit,persistence_mode --format=csv,noheader` shows equal limits and `Enabled`.
- ASAHI must not see any of it: `nix eval --impure --json .#nixosConfigurations.ASAHI.config.services.irqbalance.enable` stays at its own value and `services.power-profiles-daemon.enable` stays `false` via `watt`, not via this feature.

## Child DOX Index
None.
