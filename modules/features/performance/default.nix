# performance — pin NIXPC to its full performance envelope.
#
# NIXPC-only counterpart to `system/watt` (ASAHI-only, battery-life first).
# Import from hosts/NIXPC only: this module force-disables power-profiles-daemon
# and owns the CPU/GPU performance knobs itself, so neither a profile switch
# nor a reboot can leave the machine in a lower-power state.
#
# Everything is a boot-time sysfs write, not a kernel flag: the settings can be
# re-read and re-applied after a driver reload without changing the boot chain.
# The only option that owns a governor is NixOS's own
# `powerManagement.cpuFreqGovernor`; the two units below own the knobs NixOS has
# no option for (AMD EPP/boost and the NVIDIA power limit).
{ ... }:
{
  flake.nixosModules.performance =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cpuTune = pkgs.writeShellScriptBin "performance-cpu-tune" ''
        set -eu
        # amd-pstate-epp: EPP is the knob that decides how hard the CPU boosts;
        # "performance" is the top of its scale. One file per thread.
        for f in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/energy_performance_preference; do
          [ -e "$f" ] || continue
          printf 'performance\n' > "$f" || true
        done
        # boost=1 keeps every core eligible for its maximum frequency.
        if [ -e /sys/devices/system/cpu/cpufreq/boost ]; then
          printf '1\n' > /sys/devices/system/cpu/cpufreq/boost || true
        fi
      '';

      nvidiaSmi = "${config.hardware.nvidia.package.bin}/bin/nvidia-smi";

      gpuTune = pkgs.writeShellScriptBin "performance-nvidia-power" ''
        set -eu
        # Read the ceiling from the card instead of hardcoding 145 W: the
        # driver channel floats (hosts/NIXPC/nixpcConfiguration.nix), and a
        # different GPU must still get its own maximum.
        max=$(${nvidiaSmi} --query-gpu=power.max_limit --format=csv,noheader,nounits | head -n1)
        case "$max" in
          ""|*[!0-9.]*)
            echo "performance: no numeric max power limit ($max); leaving GPU limit unchanged"
            ;;
          *)
            echo "performance: setting NVIDIA power limit to $max W"
            ${nvidiaSmi} -pl "$max"
            ;;
        esac
      '';
    in
    {
      # PPD starts after multi-user.target and would re-apply its own profile
      # over these settings. `system/watt` force-disables it on ASAHI for the
      # same reason. Trade-off: the shell's profile switcher has no daemon to
      # talk to — accepted, because this host always wants maximum performance.
      services.power-profiles-daemon.enable = lib.mkForce false;
      services.tlp.enable = lib.mkForce false;
      services.auto-cpufreq.enable = lib.mkForce false;

      # NixOS-owned governor hook, applied to every CPU. The EPP and boost
      # oneshot below only touches knobs this option does not cover.
      powerManagement.cpuFreqGovernor = lib.mkForce "performance";

      # Spread hardware interrupts over all 16 threads instead of letting the
      # kernel pin them to whichever CPU happened to take them.
      services.irqbalance.enable = true;

      # Keep the NVIDIA driver resident between launches.
      hardware.nvidia.nvidiaPersistenced = true;

      systemd.services.performance-cpu = {
        description = "Pin CPU energy/performance preference and boost";
        wantedBy = [ "multi-user.target" ];
        path = [
          pkgs.bash
          pkgs.coreutils
        ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${cpuTune}/bin/performance-cpu-tune";
        };
      };

      systemd.services.performance-nvidia = {
        description = "Raise NVIDIA GPU power limit to its hardware maximum";
        wantedBy = [ "multi-user.target" ];
        after = [ "nvidia-persistenced.service" ];
        path = [
          pkgs.bash
          pkgs.coreutils
        ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${gpuTune}/bin/performance-nvidia-power";
        };
      };

      # For eyeballing the result: `cpupower frequency-info`, `nvidia-smi -q -d POWER`.
      environment.systemPackages = [ config.boot.kernelPackages.cpupower ];
    };
}
