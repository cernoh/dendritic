# Apple Silicon platform support via nix-community/nixos-apple-silicon:
# Asahi kernel + m1n1/U-Boot boot chain, SMC/NVMe initrd modules, schedutil,
# peripheral firmware extraction from the ESP.
#
# No GPU toggles needed at the locked input revision: Asahi support lives in
# mainline mesa now (useExperimentalGPUDriver/withRust were removed upstream).
#
# Peripheral firmware is extracted AT BOOT, upstream's recommended mode:
# `peripheralFirmwareDirectory = null` + `extractPeripheralFirmware = true`
# makes the initrd mount the ESP and unpack its `firmware.cpio` in early
# boot (the asahi-peripheral-firmware units). Evaluation never probes a
# host path, so pure, user-mode and cross-machine evaluations are
# identical — which is what lets a user-mode `nh os switch --impure`
# build the same generation a root `nixos-rebuild` does. The retired
# build-time mode (directory = the root-only /boot/vendorfw) broke that
# equivalence: `builtins.pathExists` on it throws for non-root users, so
# nh-built generations silently shipped without Wi-Fi/webcam/ALS
# firmware. Do not reintroduce it.
#
# No GPU toggles needed at the locked input revision: Asahi support lives in
# mainline mesa now (useExperimentalGPUDriver/withRust were removed upstream).
{
  self,
  inputs,
  ...
}:
{
  flake.nixosModules.asahiPlatform =
    {
      lib,
      ...
    }:
    {
      imports = [ inputs.asahi.nixosModules.apple-silicon-support ];

      hardware.asahi.enable = true;

      # Boot-time extraction is the contract (see NOTE): extraction on, no
      # build-time directory. mkDefault so a host may still choose
      # otherwise deliberately — but read the warning before doing so.
      hardware.asahi.peripheralFirmwareDirectory = lib.mkDefault null;
      hardware.asahi.extractPeripheralFirmware = lib.mkDefault true;

      # Reboot-required signalling (issue #72). An asahi input bump ships a
      # new kernel/U-Boot/m1n1, but `switch` keeps them inert until reboot, so
      # switched-but-unbooted generations can silently accumulate. Compare the
      # booted vs current kernel at every activation (after the /etc
      # regeneration so the banner survives etc-cleanup):
      #   - switch: /run/current-system already points at the new generation
      #     while /run/booted-system still points at the old one → flag set
      #   - boot:   activation runs with booted == current            → cleared
      # Consumers: the /run/reboot-required flag file, a TTY banner under
      # /etc/issue.d (agetty ≥ 2.38), and the asahi-reboot-notify desktop
      # notification declared in hosts/ASAHI/asahiConfiguration.nix.
      system.activationScripts.asahiRebootRequired = {
        deps = [ "etc" ];
        text = ''
                    booted="$(readlink -f /run/booted-system/kernel 2>/dev/null || true)"
                    current="$(readlink -f /run/current-system/kernel 2>/dev/null || true)"
                    if [ -n "$current" ] && [ "$booted" != "$current" ]; then
                      mkdir -p /etc/issue.d
                      cat > /etc/issue.d/50-reboot-required.issue <<'ISSUE'
          *** REBOOT REQUIRED ***
          The switched generation loads a different kernel than the booted one (asahi
          input bumps: kernel/U-Boot/m1n1 only activate at reboot). Reboot to load it;
          see modules/hosts/ASAHI/RESCUE.md if a rollback is needed first.
          ISSUE
                      touch /run/reboot-required
                    else
                      rm -f /run/reboot-required /etc/issue.d/50-reboot-required.issue
                    fi
        '';
      };
    };
}
