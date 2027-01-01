# Programming bundle, mirroring attrs/gaming: composes existing features by
# name instead of copying them.
#   - System side: lazygit ships via environment.systemPackages.
#   - Home-manager side (editor + dev env): import self.homeManagerModules.programming;
#     system/home-manager already enables it for the primary user alongside nvf/omp.
#   - Home-manager side (t3code): injected via home-manager.sharedModules below.
{
  self,
  moduleWithSystem,
  ...
}:
{
  flake.nixosModules.programming = moduleWithSystem (
    { ... }:
    let
      modules = with self.nixosModules; [
        lazygit
        dojjo
        agent-browser
        pi-coding-agent
        # codegraph provides the local code knowledge graph CLI/MCP server
        # registered in OpenCode and Pi; both hosts import this bundle.
        codegraph
        # funes indexes past agent sessions into one memory the agents on
        # this host share. Ships the binary only — `funes add pi` is a
        # one-time interactive step, see features/funes/AGENTS.md.
        funes
        # rom is the output monitor for Nix builds, from the tagged
        # nixpkgs release plus upstream's shell-completion install.
        rom
      ];
    in
    {
      # Editor env for login shells, systemd user units and any process not
      # started from an interactive shell's own config (GH_EDITOR fallback,
      # git, systemd services...). Fish/nushell additionally pin nvim
      # per-shell; this is the system-wide baseline (issue #95).
      environment.sessionVariables = {
        EDITOR = "nvim";
        VISUAL = "nvim";
      };

      imports = modules;

      # t3code is a home-manager-only feature (`programs.t3code`, server
      # disabled so the desktop spawns its own backend). Inject it from
      # this bundle rather than the all-host HM set in
      # system/home-manager: importing `programming`
      # is the whole enable switch (the gaming bundle does the same for
      # gaming-tools). See features/t3code/default.nix.
      home-manager.sharedModules = [ self.homeManagerModules.t3code ];
    }
  );
}
