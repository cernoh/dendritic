{
  self,
  inputs,
  ...
}:
let
  # nixos-hardware machine-quirk profiles for this host: none. nixos-hardware
  # has no Apple Silicon profile, so the list is empty — see
  # _hardware-profiles-settings.nix. Spliced statically, not driven by an
  # option: a module cannot import conditionally on its own `config`.
  hardwareProfiles = import ./_hardware-profiles-settings.nix { inherit self; };
in
{
  flake.nixosConfigurations.ASAHI = inputs.nixpkgs.lib.nixosSystem {
    system = "aarch64-linux";
    modules =
      with self.nixosModules;
      [
        # Consumes /etc/nixos/hardware-configuration.nix only when evaluated
        # on this machine; placeholder root fs elsewhere. Without this gate,
        # evaluating ASAHI from NIXPC injected x86_64-linux as
        # nixpkgs.hostPlatform and refused aarch64-only packages (#16).
        (self.lib.hardwareFromMachine "aarch64-linux")

        desktop
        asahiConfiguration
        bootvine
        asahiPlatform
        widevine
        niri
        # MangoWM runs beside niri (issue #245): the greeter below starts mango
        # by default, niri stays installed as the second session. The feature
        # reads this host's facts from hosts/ASAHI/_mango-settings.nix.
        mango
        # Wayland + XWayland toolkit and the polkit/keyring pair. It owns the
        # portal stack for both hosts, so no direct `portals` import here (the
        # flatpak feature also imports `portals`; the import is idempotent).
        wayland
        dux
        # CUPS + Avahi mDNS printing capability (same feature as NIXPC;
        # capability only — no queue or printer model is configured). See
        # features/printing/AGENTS.md.
        printing
        ghostty
        programming
        watt
        timeSync
        tailscale
        # NO `distributedBuilds` here, deliberately. It used to hand this Mac's
        # aarch64 work to NIXPC over the tailnet (issue #209). This host now
        # builds every derivation it installs locally; asahiConfiguration.nix
        # forces `nix.buildMachines = []` so the link cannot come back through
        # any other route. See modules/system/AGENTS.md and ASAHI/RESCUE.md.
        flatpakAsahi
        obs
        # Helium browser in place of Brave (upstream tarball repacked in
        # `features/helium`); the NixOS module injects the home-manager
        # half. The aarch64 Widevine pointer lives in the feature.
        helium

        # Keyboard layout: `gb` variant `mac` — "English (UK, Macintosh)" in
        # xkeyboard-config. The keymap follows macOS UK, not the US ANSI keycaps
        # soldered to this keyboard: Shift+3 is £, and € / # sit on the third
        # level of 2 / 3 (ISO_Level3_Shift). Every other habit stays US: Shift+2
        # is @ and ` / ~ stay on the key next to left Shift, both because the
        # `mac` variant defines them so. Locales stay en_GB — only the keymap
        # changes. Must match dendritic.mango.xkbRulesLayout = "gb(mac)" in
        # _mango-settings.nix, which is the layer that actually types.
        ({
          services.xserver.xkb = {
            layout = "gb";
            variant = "mac";
          };
          console.keyMap = "gb";
        })
        # Clight ambient-light daemon (clight + clightd) — needed by the DMS
        # DankClight plugin. Enabled only on asahi (laptop with ambient sensor).
        # The feature also patches clightd: unpatched, its wlr-screencopy
        # cleanup segfaults whenever Mango refuses a frame copy from the
        # root-owned daemon, which failed every switch (status 4). See
        # features/clight/AGENTS.md.
        clight
      ]
      ++ hardwareProfiles;
  };
}
