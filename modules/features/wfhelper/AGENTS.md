# wfhelper — pinned Warframe companion AppImage on NIXPC

## Purpose

Installs [WFHelper](https://github.com/WFHelper/WFHelper) from its pinned Linux
release AppImage and sets the ptrace sysctl its in-game features need. Imported
by `attrs/gaming`, which NIXPC imports and ASAHI does not; importing that module
is the only enable switch (`../AGENTS.md`). No flake input, no overlay, no
daemon — it is a GUI app the user launches.

## Ownership

- `default.nix` — the NixOS module, the `self.packages.<system>.wfhelper` export,
  and the ptrace sysctl.
- `_wfhelper.pkg.nix` — pinned release asset, `appimageTools.extract`
  (`postExtract` desktop rewrite), `appimageTools.wrapAppImage` FHS launcher,
  installed desktop entry/icon, build-time checks.
- `README.md` — consumer guide for importing the module or the package into
  another flake, the ptrace caveat, and the bump procedure.

## Local Contracts

- **One x86_64 AppImage, pinned by hash.** Upstream publishes only
  `WFHelper-<version>.AppImage` for Linux (no tarball, no aarch64 build), so
  `meta.platforms` is x86_64-linux only. The fetch is pure and the hash is a
  release pin, not a rolling "latest" check. Bump `pinnedVersion` and `hash`
  together in `_wfhelper.pkg.nix`; never add a flake input or an overlay —
  `pkgs.wfhelper` is not this app and consumers read
  `self.packages.<system>.wfhelper` directly.
- **Packaging follows the Nixpkgs `appimageTools` recipe.** `extract` unpacks the
  squashfs payload in the build sandbox using the ELF section-table offset, so
  the dynamically-linked runtime stub is never executed; `wrapAppImage` runs
  that extracted tree as `AppRun` inside a `buildFHSEnv` sandbox. No FUSE module
  or setuid helper is involved and the AppImage is never patchelf'd. The manual
  requires `wrapAppImage` rather than `wrapType2` because `postExtract` is used;
  `wrapType2` would re-extract the source and ignore those commands. Do not run
  upstream's `.AppImage` directly on NixOS — it fails with the stub-ld message.
- **The bundled desktop entry is rewritten in `postExtract`.** Upstream's
  `Exec=AppRun --no-sandbox %U` becomes `Exec=wfhelper --no-sandbox %U` so the
  menu entry uses the Nix wrapper and keeps the Electron sandbox flag upstream
  passes for AppArmor. `extraInstallCommands` copies the entry and
  `usr/share/icons/hicolor` into `$out/share`; the build fails if the Exec
  rewrite stops matching or the icon is missing on a bump.
- **`kernel.yama.ptrace_scope = 0` is host-wide and deliberate.** It comes from
  this module, so importing `gaming` relaxes ptrace for every process on NIXPC,
  not just WFHelper. Upstream requires it for the "Read from the running game"
  inventory source and EE.log mission tracking; without it those features fail
  while the rest of the app works. Choosing JSON/AlecaFrame import instead does
  not need it — remove the sysctl here only if that is an explicit decision to
  drop in-game memory features, not as a side effect of a package bump.
- **Runtime prerequisites already exist elsewhere.** `system/portals` supplies
  the screencast portal and backends (`xdg-desktop-portal-wlr` is what MangoWM
  needs), and `system/wayland` enables gnome-keyring for warframe.market login.
  Do not duplicate either here. Wayland has no forced-above-another-window, so
  overlays are best-effort; on Steam, `PROTON_LOG=1 %command%` in Warframe's
  launch options is a user action that makes them fire instantly.

## Work Guidance

- Bump only as a unit: new release asset → `nix hash file --sri <AppImage>` →
  update `pinnedVersion` + `hash` → build and read the install check. If the
  desktop entry or icon layout changed upstream, update the `postExtract`
  rewrite and the `extraInstallCommands` paths in the same commit.
- Do not run any upstream self-install/upgrade path; there is no in-app updater
  wiring in this feature. Keep the NIXPC-only scope — ASAHI has no `gaming`
  import, and the asset would not run there anyway.
- Config, tokens and captured logs live in the user's home, outside this
  checkout. Do not add a `home.file` entry for them.

## Verification

```sh
nix-instantiate --parse modules/features/wfhelper/default.nix
nix-instantiate --parse modules/features/wfhelper/_wfhelper.pkg.nix
nix build --no-link --print-out-paths .#packages.x86_64-linux.wfhelper
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.boot.kernel.sysctl."kernel.yama.ptrace_scope"'
nix flake check --impure
```

The build proves the pinned asset, the FHS launcher, the rewritten menu entry
and the bundled icon; the eval proves the sysctl landed on NIXPC. Nothing here
proves the app starts, the overlays reach the game, or the market login works —
those need a running session on NIXPC.

## Child DOX Index

None.
