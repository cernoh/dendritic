{
  self,
  moduleWithSystem,
  ...
}:
{
  flake.nixosModules.gaming = moduleWithSystem (
    { ... }:
    let
      modules = with self.nixosModules; [
        assella
        # Game save backup: the pinned client and its user daemon. NIXPC-only
        # by virtue of this bundle; see features/hoard.
        hoard
        # The Steam stack: nix-crab owns the Steam package (SLSsteam injection
        # through LD_AUDIT, proton-ge, protontricks, protonup-qt) and is the
        # single owner of programs.steam. It replaced `features/steam`, which
        # was deleted for exactly that reason.
        nix-crab
        # Roblox Player: x86_64-only Flathub app. See features/sober.
        sober
        # Roblox Studio: native Vinegar with the `exec` command its MCP
        # server launcher uses. See features/vinegar.
        vinegar
        # Warframe companion: pinned AppImage plus the host-wide ptrace sysctl
        # its in-game inventory/overlay features need. NIXPC-only by virtue of
        # this bundle; see features/wfhelper.
        wfhelper
      ];
    in
    {
      imports = modules;

      # The gaming tools and Bottles are home-manager-only features
      # (lutris, mangohud, gamescope, wine/winetricks, vulkan diagnostics,
      # nvidia-vaapi-driver; Bottles' nixpkgs FHS wrapper). Inject them
      # from this NIXPC-only bundle rather than the all-host HM set:
      # importing `gaming` is the whole enable switch, and ASAHI never
      # sees the packages. `gaming-tools` used to be exported but imported
      # nowhere, so none of it was actually installed on this host.
      home-manager.sharedModules = [
        self.homeManagerModules.gamingTools
        self.homeManagerModules.bottles
      ];

      # GameMode: lets games request the "performance" governor,
      # renice, and I/O priority while running.
      programs.gamemode.enable = true;
    }
  );
}
