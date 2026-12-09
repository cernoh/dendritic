{
  inputs,
  ...
}:
let
  # Extra binary caches actually consumed by this flake's inputs and
  # features: the Cachix caches below, plus Determinate's cache, which
  # serves the Determinate Nix / determinate-nixd builds the `determinate`
  # feature installs (features/determinate). Deliberately NOT ported from
  # home-manager-v3: `hyprland` (no hyprland feature exists here) and
  # `nixpkgs-wayland` (no overlay pulls from it; all Wayland components come
  # straight from nixpkgs or their own inputs).
  extraSubstituters = [
    "https://install.determinate.systems"
    "https://nix-community.cachix.org"
    "https://noctalia.cachix.org"
    # ASAHI: nixos-apple-silicon.cachix.org covers most of the flake's
    # packages, but NOT the bootchain — upstream nix-community/nixos-apple-silicon
    # publishes no cache for linux-asahi/uboot-asahi/m1n1 (per their
    # docs/binary-cache.md the runners can't build the kernel; a
    # nixos-hardware Hydra migration is pending). A dry-run of
    # linux-asahi-7.1.8 with this cache listed still reports ~4 derivations
    # to build locally, and no alternative rev is cached, so pinning would
    # not help. Strategy decision (issue #73): keep the cache, accept the
    # local bootchain build after each asahi input bump, and reboot to load
    # it — the pending reboot is surfaced by #72's asahi-reboot-required
    # mechanism and rollback is covered by modules/hosts/ASAHI/RESCUE.md.
    "https://nixos-apple-silicon.cachix.org"
    "https://devenv.cachix.org"
    "https://numtide.cachix.org"
    "https://herdr.cachix.org"
  ];
  extraKeys = [
    # Determinate's cache signing key (upstream's NixOS install guide pairs
    # this key with https://install.determinate.systems).
    "cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM="
    # Keys verified against https://app.cachix.org/api/v1/cache/<name>
    # on 2026-08-23.
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
    "nixos-apple-silicon.cachix.org-1:8psDu5SA5dAD7qA0zMy5UT292TxeEPzIz8VVEr2Js20="
    "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
    "numtide.cachix.org-1:2ps1kLBUWjxIneOy1Ik6cQjb41X0iXVXeHigGmycPPE="
    "herdr.cachix.org-1:3nH7IStRsS0ASfdonA0DCRR2ZrSCeWitZ7Kwew0cR4I="
  ];
in
{
  flake.nixosModules.nixSettings =
    { config, ... }:
    {
      nix = {
        settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          trusted-users = [
            "root"
            config.dendritic.userName
          ];
          # cache.nixos.org stays FIRST — substituters are tried in order,
          # and assigning `substituters` replaces the built-in default, so
          # it must be listed explicitly. Without it, user shells whose HM
          # config overrides substituters silently lose the official cache
          # entirely (see managed skill nix-substitution-silently-broken).
          substituters = [ "https://cache.nixos.org" ] ++ extraSubstituters;
          # Build parallelism (nix.dev "Tuning Cores and Jobs": the process
          # ceiling is max-jobs * NIX_BUILD_CORES, and NIX_BUILD_CORES is
          # `cores`, or every core when `cores` is 0). The NixOS default,
          # max-jobs = auto with cores = 0, is the table's worst row — on a
          # 16-thread box it oversells 256 processes and the box spends its
          # time context-switching. 4 jobs is the manual's balanced shape, and
          # `cores = 0` still hands a single heavy derivation the whole box
          # (load-bearing here: NIXPC is ASAHI's remote builder and the asahi
          # kernel is the one build that must go wide).
          max-jobs = 4;
          cores = 0;
          # Substitution is network-bound, not CPU-bound: more parallel
          # downloads than cores shortens the fetch phase of a rebuild.
          max-substitution-jobs = 32;
          # Same non-default caches, so untrusted users may use them too.
          trusted-substituters = extraSubstituters;
          nix-path = [ "nixpkgs=${inputs.nixpkgs}" ];
          # Hardlink identical store files as they are built/realised
          # (NixOS Wiki: Storage optimization). Only new files are
          # optimised at build time — the weekly `nix.optimise` timer
          # below backfills the rest — and the per-build pass can slow
          # a build, which the release already absorbs (the daemon
          # runs idle-scheduled). Both hosts inherit this via `core`.
          "auto-optimise-store" = true;
          trusted-public-keys = [
            "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          ]
          ++ extraKeys;
        };
        registry.nixpkgs.flake = inputs.nixpkgs;
        # Weekly store optimisation (NixOS Wiki: `nix.optimise`).
        # nixpkgs' default is daily at 03:45; keep that time of day but
        # run weekly on Monday, a few hours after the weekly `nh clean`
        # (Mon 00:00, `programs.nh.clean.dates` below), so the optimiser
        # hardlinks the post-GC store instead of racing the collector.
        # `persistent` (nixpkgs default) catches up a missed Monday run
        # on the next boot, subject to the default 1800s randomised delay.
        optimise = {
          automatic = true;
          dates = [ "Mon *-*-* 03:45" ];
        };
        # GC runs via `nh clean` (programs.nh below): nix.gc.automatic
        # stays off — nixpkgs warns when both collectors are enabled.
      };
      # nh CLI helper (nix-community/nh, from nixpkgs): `nh os switch`
      # replaces the nixos-rebuild invocations in README, and `nh clean`
      # is this host's GC — nix.gc.automatic stays off (nixpkgs warns
      # when both collectors are enabled). flake points at this checkout
      # so bare `nh os switch` picks the local host's nixosConfiguration.
      programs.nh = {
        enable = true;
        clean.enable = true;
        # Weekly `nh clean all` (Monday 00:00). This is nixpkgs' default,
        # named explicitly so an upstream default change cannot silently
        # unschedule this host's only GC (nix.gc.automatic stays off).
        clean.dates = "weekly";
        # Retention, not speed, but it buys speed: a nixpkgs bump that goes
        # bad can only be rolled back to a path still in the store, and
        # anything collected here is recompiled from source on the way back.
        clean.extraArgs = "--keep-since 14d --keep 5";
        flake = "/home/${config.dendritic.userName}/.config/dendritic";
      };

      # Steam, CopilotChat's language server, DaVinci Resolve, ...
      nixpkgs.config.allowUnfree = true;

      # `nix.package` is NOT set here: the `determinate` feature (imported by
      # `core`, features/determinate) owns it — upstream's module assigns
      # Determinate's Nix build. Setting it here too would be a second
      # definition of the same option. (This used to deliberately follow the
      # nixpkgs default instead of home-manager-v3's `nixVersions.latest`
      # pin; Determinate supersedes that decision.)
    };
}
