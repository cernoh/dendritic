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
  (`postExtract` desktop rewrite), the native (no-bwrap) launcher built with
  `patchelf` + `makeWrapper` + `wrapGAppsHook3`, installed desktop entry/icon,
  build-time checks.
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
- **The app runs natively, NOT inside `wrapAppImage`/`buildFHSEnv` — that is
  load-bearing.** `extract` unpacks the squashfs payload in the build sandbox
  using the ELF section-table offset, so the dynamically-linked runtime stub is
  never executed. Then the AppDir is installed as-is and only the two
  executables (`wfhelper`, `chrome_crashpad_handler`) are `patchelf`'d to Nix's
  loader with rpath `$ORIGIN:<nix libs>`; a `makeWrapper` launcher adds
  `LD_LIBRARY_PATH` (app dir, app dir `usr/lib`, nix libs) and `--no-sandbox`,
  and `wrapGAppsHook3` supplies the GSettings/pixbuf env the AppRun used to set.
  `dontAutoPatchelf` is deliberate: the hook would walk the whole 672 MB tree
  including other-architecture `node_modules` ELFs (koffi, onnxruntime) and the
  legacy GTK2 tray libs in `usr/lib` whose deps nixpkgs does not carry.
- **Why not bubblewrap: the user namespace, not `ptrace_scope`.** `buildFHSEnv`
  runs the app under bubblewrap, which always creates a user namespace
  (`uid_map` `1000 1000 1`). A process in that child user namespace has no
  `CAP_SYS_PTRACE` over host processes, so `/proc/<warframe pid>/mem` and
  `process_vm_readv` fail with `EPERM`. WFHelper reports that as "WAITING FOR
  DATA / Linux blocks WFHelper from reading Warframe's memory
  (kernel.yama.ptrace_scope)" — a misdiagnosis: the sysctl is already 0 on
  NIXPC from this module, and reading it inside bwrap also returns 0. Measured
  on NIXPC: `open("/proc/<pid>/mem")` succeeds from native wfhelper and fails
  from the bwrap build of the same app. Do not answer a memory-read failure by
  touching the sysctl; check that the launcher is the native one.
- **The final check is a runtime property.** Run the built Electron binary as
  Node against another pid:
  `ELECTRON_RUN_AS_NODE=1 <pkg>/lib/wfhelper/wfhelper script.js <pid>` — it must
  print `uid_map` `0 0 4294967295` (initial user namespace) and open
  `/proc/<pid>/mem` successfully, including for a pid inside a bubblewrap user
  namespace (that is what Steam's pressure-vessel gives Warframe on NIXPC). The
  build itself only asserts the desktop rewrite, the icon, and that
  `$out/bin/wfhelper` is not a bwrap launcher.
- **The bundled desktop entry is rewritten in `postExtract`.** Upstream's
  `Exec=AppRun --no-sandbox %U` becomes `Exec=wfhelper --no-sandbox %U` so the
  menu entry uses the Nix wrapper and keeps the Electron sandbox flag upstream
  passes for AppArmor (the store cannot hold a setuid `chrome-sandbox`, and the
  wrapper adds `--no-sandbox` for CLI launches too). `installPhase` copies the
  entry and `usr/share/icons/hicolor` into `$out/share`; the build fails if the
  Exec rewrite stops matching or the icon is missing on a bump.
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

The build proves the pinned asset, the native launcher, the rewritten menu entry
and the bundled icon; the eval proves the sysctl landed on NIXPC. The
`ELECTRON_RUN_AS_NODE` probe above proves the memory-read permission at runtime
without a display. Nothing here proves the GUI starts, the overlays reach the
game, or the market login works — those need a running session on NIXPC.

## Child DOX Index

None.
