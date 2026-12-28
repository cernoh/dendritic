# photocraft — PhotoCraft image editor and CLI on NIXPC

## Purpose

Installs [storytold/photocraft](https://github.com/storytold/photocraft), an
open-source Photoshop reimplementation in Rust, from upstream's pinned official
Linux x86_64 release tarball, repacked in-tree. NIXPC only; `hosts/ASAHI`
never imports it. Importing the NixOS module is the enable switch: both
`photocraft` (desktop editor) and `photocraft-cli` (headless CLI and MCP
server) land in `environment.systemPackages` together with the release's
desktop entry, icons, AppStream metadata, MIME definitions, shell completions,
man pages and docs.

## Ownership

- `default.nix` — per-system package exposure (`packages.photocraft`,
  `apps.photocraft`, `apps.photocraft-cli`) and the NixOS module that adds the
  package to `environment.systemPackages`
- `_photocraft.pkg.nix` — pinned tarball derivation: fetch, extract the
  top-level `photocraft-<ver>-linux-x86_64/` tree, patchelf interpreter/rpath,
  `autoAddDriverRunpath`, makeWrapper over both binaries, installCheck

## Local Contracts

- **The pinned release tarball, not the AppImage, .deb/.rpm, Flatpak, or a
  source build.** Upstream's `#downloads` table lists AppImage, Flatpak,
  .deb/.rpm and the `photocraft-<ver>-linux-x86_64.tar.gz` tarball; its
  `flake.nix` builds `photocraft` + `photocraft-cli` from source against its own
  pinned nixpkgs and a `craft-fonts` source input. The tarball is a real tree
  under one top-level `photocraft-<ver>-linux-x86_64/` directory: `bin/photocraft`,
  `bin/photocraft-cli`, and the complete `share/` payload (`.desktop`, hicolor
  icons, `.metainfo.xml`, MIME XML, fish/zsh/bash completions, man pages,
  `share/doc` with licenses). It therefore installs as-is onto Nix and keeps
  both binaries available without the AppImage's `--cli`/symlink indirection.
  The AppImage also self-registers its icon and menu entry in
  `~/.local/share` on first run (upstream documents
  `PHOTOCRAFT_NO_DESKTOP_INTEGRATION=1` to skip it), which conflicts with Nix
  owning the desktop entry; the .deb/.rpm carry the same payload in another
  archive, and a Flatpak needs the Flathub runtime while this repo packages
  desktop apps natively. A source build would add a second flake input
  (`storytold/photocraft`, with its own `nixpkgs` and `craft-fonts` pins) and a
  full Rust workspace build.
- **The two binaries are plain Rust ELFs with dlopen'd runtime dependencies.**
  `readelf -d` NEEDED is only `libc`, `libm`, `libgcc_s` and the loader; winit
  and wgpu `dlopen` the display, xkbcommon, Vulkan/EGL, dbus and fontconfig
  libraries when the window opens — upstream's own preflight check
  (`apps/photocraft/src/linux_libs.rs`) probes for exactly those. Because they
  are prebuilt, `_photocraft.pkg.nix` must rewrite the interpreter and rpath
  (`patchelf --set-interpreter` + rpath onto this flake's glibc/gcc) like
  `funes`/`hoard`: a bare tarball binary dies on NixOS with a missing
  `/lib64/ld-linux-x86-64.so.2`. The `wrapProgram` wrappers then supply the
  same library and tool lists upstream's `nix/package.nix` wraps its source
  build with:
  - `LD_LIBRARY_PATH`: `wayland`, `libxkbcommon`, `libx11`, `libxcb`,
    `libxcursor`, `libxi`, `libxrandr`, `vulkan-loader`, `libglvnd`, `dbus`,
    `fontconfig`;
  - `PATH`: `fontconfig`, `xdg-utils` (`xdg-open`), `zenity`.
  Re-read upstream's `nix/package.nix` `runtimeLibs`/`runtimeTools` on a bump if
  release notes mention a new runtime dependency.
- **GPU drivers come from the host, never the package.**
  `autoAddDriverRunpath` adds `/run/opengl-driver/lib` to both ELFs' runpath in
  `postFixup`; on NIXPC that path is populated by `hardware.graphics.enable`
  (through `nvidiaDrivers`). Do not bundle a driver or hardcode NVIDIA/Mesa
  paths here. Upstream's WSLg/nixGL notes in `docs/nix.md` are for non-NixOS
  hosts and do not apply to this feature.
- **Wayland drag-and-drop is unsupported by upstream.** winit 0.30 has no
  Wayland drag-and-drop (upstream issue #386). Use File › Open, copy the image
  in the file manager and paste with Ctrl+V, start under XWayland with
  `WAYLAND_DISPLAY= photocraft` (the binary reads the session env), or set
  Preferences › Performance › Linux display server = X11, which uses the
  already-running XWayland as long as `DISPLAY` is set. On fractional display
  scales XWayland draws at lower resolution and the compositor enlarges it (a
  blurred UI); native Wayland stays sharp. On a Wayland session PhotoCraft shows
  a notice with the XWayland command until dismissed.
- **Printing is the host's, not this feature's.** PhotoCraft writes a one-page
  PDF and hands it off in this order: `lp` on PATH + CUPS printer (not installed
  by this feature), CUPS over IPP at `CUPS_SERVER` / `/run/cups/cups.sock` /
  `/var/run/cups/cups.sock` / `localhost:631` (the in-process pure-Rust IPP
  client needs only a reachable server), then the freedesktop
  `org.freedesktop.portal.Print` dialog when no print server/printer answers or
  `PHOTOCRAFT_PRINT_PORTAL=1` is set (`PHOTOCRAFT_PRINT_PORTAL=0` forbids the
  portal so a missing server is an error). File dialogs and portal printing
  need a running session bus, `xdg-desktop-portal` and a portal backend — both
  hosts already get those from `system/wayland` → `system/portals`; direct CUPS
  printing needs the host's CUPS service. The separate printing feature (if
  added on NIXPC/ASAHI) owns CUPS/`lp`; do not duplicate CUPS config here. See
  upstream `docs/printing.md` for paper sizes and the `file.print*` commands.
- **The tarball carries no self-updater, and this feature owns no config.**
  Updates are a pin bump in `_photocraft.pkg.nix`. PhotoCraft's settings live in
  app-owned runtime state (`~/.config/photocraft`, or `PHOTOCRAFT_CONFIG_DIR`;
  crash-recovery autosaves stay under `$XDG_STATE_HOME/photocraft/Recovery`,
  i.e. `~/.local/state/photocraft/Recovery`), nothing here writes or symlinks
  those directories, and no activation step seeds preferences — first-launch
  defaults and deliberate user changes stay in the app's hands. The tarball's
  `share/doc` and licenses are installed intact; the package embeds its fonts,
  icons, dictionaries, translations and ICC profiles at build time upstream.
- **Agents reach the engine through the headless MCP server, not the desktop
  bridge.** OpenCode (`home/opencode.json`), Pi (`home/agent/mcp.json`) and OMP
  (`home.activation.ompMcp`) each register `photocraft-cli mcp --headless
  --automation-read-root <home> --automation-write-root <home>`. `--headless`
  is deliberate: agent harnesses and T3's service run without a guaranteed GUI
  session, and plain `mcp` can try to bridge an open window whose roots differ.
  The shared home read/write root lets agents open, edit and save images in
  place anywhere under the user's home; it is not a security boundary against
  agents that already have shell access. Codex also gets the same entry in its
  own `~/.codex/config.toml`; T3's own MCP server list stays unused for
  PhotoCraft so T3's OpenCode and Pi sessions do not see duplicate tools.
- **The desktop entry needs no rewrite.** Upstream's
  `share/applications/ai.storyteller.photocraft.desktop` already says
  `Exec=photocraft %F` and `TryExec=photocraft` with
  `Icon=ai.storyteller.photocraft`, and the wrapper is installed at
  `$out/bin/photocraft`; the system profile supplies that on PATH and the
  hicolor icons plus metainfo/MIME XML land under `$out/share`, so the menu
  entry, icon and file associations come straight from the tarball.
- **The pin is pure and x86_64-linux only.** `fetchurl` with an SRI hash keeps
  the pure host eval gates intact, and `hashes` only names `x86_64-linux`
  (`meta.platforms` is `[ "x86_64-linux" ]`). This is why the feature is
  NIXPC-only: ASAHI has no x86_64 host platform and must not import this
  module. Bump `pinnedVersion` and `hash` together from the stable release's
  `SHA256SUMS.txt` (or GitHub asset digest), converted with
  `nix hash convert --hash-algo sha256 --to sri <hex>`; upstream also publishes
  `v<ver>-nightly.*` prereleases, which this pin deliberately does not track.
  The installCheck runs both binaries with `--version` (each must report
  `<binary> <pinnedVersion>`) and asserts the desktop entry, metainfo and
  scalable icon exist, so a half-finished bump or changed tarball layout fails
  the build.

## Work Guidance

- Enabled by `hosts/NIXPC/default.nix` only. Do not add it to `attrs/desktop`,
  `attrs/gaming`, `attrs/programming`, or ASAHI: the package is x86_64-linux
  only and PhotoCraft is an NIXPC host extra.
- The package is heavy (~200 MiB compressed; two self-contained Rust binaries
  plus the share tree) and fetched, not built; there is no overlay, no
  `flake.overlays` entry and no `nixosConfigurations` option to add.
- If PhotoCraft lands in nixpkgs, drop `_photocraft.pkg.nix`, point the module
  at `pkgs.photocraft`, and re-check whether nixpkgs' wrapper already supplies
  the dlopen libraries and desktop payload.
- When adding an agent harness, register the same headless MCP command with
  read and write roots at its user's home; do not add a T3 `mcpServers` entry
  for PhotoCraft while the harness configs already carry it (duplicate tools).
- Smoke-test a bump without rebuilding the host:
  `nix build --no-link --print-out-paths .#packages.x86_64-linux.photocraft`,
  then run the result's `bin/photocraft --version` and
  `bin/photocraft-cli --version`; the build's installCheck already proves the
  ELF rewrite, both binaries and the share payload.

## Verification

```sh
nix-instantiate --parse modules/features/photocraft/default.nix
nix-instantiate --parse modules/features/photocraft/_photocraft.pkg.nix
nix-instantiate --parse modules/hosts/NIXPC/default.nix
nix build --no-link --print-out-paths '.#packages.x86_64-linux.photocraft'
nix eval --impure --json .#nixosConfigurations.NIXPC.config.environment.systemPackages --apply 'ps: map (p: p.name or "") (builtins.filter (p: (p.pname or "") == "photocraft") ps)'
nix eval --impure --json .#nixosConfigurations.ASAHI.config.environment.systemPackages --apply 'ps: map (p: p.name or "") (builtins.filter (p: (p.pname or "") == "photocraft") ps)'
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.system.build.toplevel.drvPath
nix eval --impure --raw .#nixosConfigurations.ASAHI.config.system.build.toplevel.drvPath
nix flake check --impure
```

Agent MCP smoke checks: `pi mcp list` must show
`photocraft: connected, 20 tools (codemode, global)`, and `opencode mcp list`
(per project) or the service log must show `photocraft` connected with 20
tools. A direct JSON-RPC `doc_new` → `doc_save` under a temporary path below
`$HOME`, then `doc_open`, proves filesystem roots and export work; delete the
temporary image after.

The build proves the pinned tarball unpacks, both binaries report the pinned
version, the interpreter/rpath rewrite resolves, and the desktop payload is
installed. NIXPC's system-packages eval must print `["photocraft-0.24.6"]`
(whatever the current pin is) and ASAHI's must print `[]` — assert the package
name is absent, not merely that the host imports no module. The evals do not
prove a Wayland window paints or that the portal dialog opens — verify those
with a real launch on NIXPC (upstream's `docs/nix.md` Linux/NixOS validation
checklist: GUI startup, Open/Save dialogs through the portal, clipboard image
transfer, CJK text, HEIC open, `.pcraft` save/reopen, launcher entry/icon/MIME
associations, and printing when CUPS or the print portal is configured).

## Child DOX Index

None.
