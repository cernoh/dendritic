# determinate — Determinate Nix as the system Nix

## Purpose

Replaces upstream Nixpkgs Nix with Determinate Nix on both hosts: Determinate's own Nix build as `nix.package`, `determinate-nixd` as the nix-daemon, and the FlakeHub/install cache behind them. Imported by `modules/system/core` (reached on both hosts through `attrs/desktop`); import IS enabling, and there is no home-manager half. The feature is `inputs.determinate.nixosModules.default` imported whole, plus `determinate.enable = true` named explicitly — the `nix-crab` pattern.

## Ownership

- `default.nix` — the feature; nothing else lives here.
- The `determinate` input pin is in `flake.nix` (FlakeHub `/*`, resolved to a pinned tarball in `flake.lock`); the binary cache and its key are dual-homed in `flake.nix:nixConfig` and `modules/system/core/nix-settings.nix`.

## Local Contracts

- **`nix.package` has one owner: upstream's module.** It assigns Determinate's Nix build (`inputs.nix.packages.<system>.default` of determinate's own `nix-src` input). `nix-settings.nix` must not set `nix.package` — a second definition is a priority fight, and the pre-Determinate "follow the nixpkgs default" comment there is retired for exactly this reason.
- **The input must NOT follow `nixpkgs`.** Upstream builds Determinate Nix and `determinate-nixd` against its own locked nixpkgs-weekly and publishes them to `https://install.determinate.systems`; its README warns a `nixpkgs` follow causes cache misses. This is the `modules/AGENTS.md` rule ("an input whose packages upstream publishes to a binary cache MUST NOT follow `nixpkgs`") applied to the Nix implementation itself.
- **The cache is persisted, not a one-shot flag.** `https://install.determinate.systems` plus `cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM=` sit in both substituter lists (`flake.nix:nixConfig`, `nix-settings.nix` `extraSubstituters`/`extraKeys`, hence also its `trusted-substituters`). That is what lets the plain rebuild helpers substitute Determinate's Nix on the first switch instead of compiling Nix from source — on ASAHI (8 vCPU / 7.3 GiB) that build is the thing to avoid. After the first switch, `determinate-nixd` manages its own cache entries in the main `nix.conf`; the persisted lines then merely duplicate them in `nix.custom.conf`, which is harmless.
- **First switch still takes upstream's flags.** A host running upstream Nix has no Determinate cache in its live daemon config yet, and a root `nixos-rebuild` may not accept the flake's `nixConfig` substituters. The first switch on each host is therefore run with `--option extra-substituters https://install.determinate.systems --option extra-trusted-public-keys cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM=` (upstream's install guide). From Determinate Nix ≥ 3.6.0 — this pin is 3.24.x — later switches need no flags.
- **`/etc/nix/nix.conf` is no longer generated directly.** Upstream retargets the generated file to `nix/nix.custom.conf` and `determinate-nixd` writes the main file, including the custom one. `nix.settings` in `nix-settings.nix` still renders exactly as before (into the custom file); never edit the live main file by hand — it is rewritten by the daemon.
- **Our `nixpkgs` registry pin survives.** Upstream sets `nix.registry.nixpkgs.to` (FlakeHub's nixpkgs-weekly tarball) only when `nix.registry.nixpkgs.flake` is unset; `nix-settings.nix` pins `flake = inputs.nixpkgs`, so the registry keeps resolving to this flake's nixpkgs, not FlakeHub's weekly.
- **Bumping is a lock move plus a module re-read.** `DeterminateSystems/determinate` tags each release (3.24.5 at the time of writing) and FlakeHub `/*` resolves to the newest; `nix flake update determinate` (or the weekly lock bump) moves it. After a bump, re-read its `modules/nixos.nix`: the settings it owns (`nix.package`, daemon `ExecStart`, `nix.conf` target, registry) are the contract, and a rename there breaks eval on both hosts at once.

## Work Guidance

- Parse and eval before any switch (see Verification); a new, still-untracked feature directory is invisible to eval until `git add -N modules/features/determinate`.
- Do not run the Determinate Nix installer or `determinate-nixd`'s own install/update paths on a NixOS host — the flake input is the only channel, exactly as the pinned releases are for the other features.
- Removing the feature means removing it from `core`'s module list; the persisted cache lines in the dual-homed lists are then dead weight to clean up in the same change.

## Verification

```sh
nix-instantiate --parse modules/features/determinate/default.nix
nix eval --impure .#nixosConfigurations.NIXPC.config.determinate.enable   # true (and ASAHI)
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.nix.package.version
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.systemd.services.nix-daemon.serviceConfig.ExecStart
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.environment.etc."nix/nix.conf".target   # nix/nix.custom.conf
nix eval --impure .#nixosConfigurations.NIXPC.config.nix.settings.substituters
nix flake check --impure
```

A green eval proves the option wiring on that host; it does not prove substitution or that the daemon starts. Prove substitution with a dry-run build of `config.nix.package` (it must not be listed as a derivation to build), and prove the daemon only on the live host after a switch (`systemctl status nix-daemon`, `nix --version`).

## Child DOX Index

None.
