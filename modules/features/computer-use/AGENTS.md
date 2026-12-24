# computer-use

## Purpose

Everything an agent needs to see and drive the live desktop session:

- wlroots shell tools (`grim`, `slurp`, `wlrctl`, `wtype`, `wayland-utils`,
  `wlr-randr`) for scripted capture and input.
- The pinned `cua-driver` CLI/MCP server (Cua Driver), Nix-packaged from the
  upstream release tarball so its ELF interpreter/rpath live in the store
  closure and `cua-driver` resolves from the system profile.

## Ownership

- `flake.nixosModules.computerUse` — the wlroots tools, the `cua-driver`
  package, and the AT-SPI2 accessibility bus setup. `attrs/desktop` imports it,
  so both hosts get it.
- `_cua-driver.pkg.nix` — pinned upstream release tarball, per-arch SRI hashes,
  and the patchelf rewrite. `perSystem.packages.cua-driver` exposes it.
- The OpenCode MCP entry and skill pack that name it live in
  `modules/features/opencode/` (`home/opencode.json`, `home/skills/cua-driver/`).
  That is the one cross-module coupling here: this module owns the binary and
  the OpenCode feature owns the files that name/teach it. No pi setting names
  the driver today (`pi-computer-use` was removed from pi's config).

## Local Contracts

- **Pinned prebuilt tarball, never the upstream installer or `update --apply`.**
  The release asset (`cua-driver-rs-<version>-linux-<arch>.tar.gz`) carries a
  generic `/lib64/ld-linux-x86-64.so.2` interpreter that NixOS cannot exec, so
  the derivation puts the whole release dir in `$out/libexec/cua-driver`,
  rewrites every ELF's interpreter + rpath onto `stdenv.cc.libc`,
  `gcc.cc.lib`, `libX11`, `libXi`, `libxkbcommon` and the X11 transitive deps,
  and symlinks `$out/bin/cua-driver` to the real ELF. `dontPatchELF = true`
  preserves the full rpath; `dontStrip = true` skips a second strip pass.
  Currency is a pin bump in `_cua-driver.pkg.nix` (version + both hashes together,
  recipe in its header), never `cua-driver update --apply` (the store copy is
  read-only on purpose). Both hosts are covered: x86_64 (NIXPC) and arm64
  (ASAHI).
- **A symlink, never a loader wrapper.** The driver re-executes
  `/proc/self/exe` for `status`/`stop`; `/proc/self/exe` resolves through the
  bin symlink to the real libexec ELF, while a loader wrapper (`steam-run`,
  `ld.so <libpath> <binary>`) puts the loader at `/proc/self/exe` and the child
  dies with `error while loading shared libraries: stop`. Siblings stay in
  libexec because the driver resolves `cua-cursor-theme` and `wayland-helper`
  relative to its own path.
- **No activation copy.** The old `home.activation.cuaDriver` copied the npm
  `@amaster.ai/pi-computer-use` binary into `~/.local/share/cua-driver`; it
  broke when that npm dependency was removed and named a store glibc a rebuild
  could collect. That activation block is gone; a stale
  `~/.local/share/cua-driver` from an older generation is unused and can be
  deleted. `command -v cua-driver` must resolve under `/run/current-system/sw/bin`.
- **The skill pack is pinned to the same version.** `cua-driver-rs-v<version>-skills.tar.gz`
  is vendored into `modules/features/opencode/home/skills/cua-driver/`;
  bump it with the driver version in the same change. Header in
  `_cua-driver.pkg.nix` records the bump recipe.
- The AT-SPI2 accessibility bus is on with this module, always. The driver
  inspects the desktop through `org.a11y.Bus`; with it unowned the driver
  reports `ax_capability` down and every element-tree tool (`get_window_state`,
  element `click`/`type`/`set_value`) fails even on a live session.
  `services.gnome.at-spi2-core.enable = true` starts the bus (dbus + a systemd
  user unit) and — critically — stops that module's default `NO_AT_BRIDGE=1` /
  `GTK_A11Y=none` session overrides, which are what actually silence the GTK
  bridge. `programs.dconf` then flips `org.gnome.desktop.interface
  toolkit-accessibility` (the switch the driver's own probe names) so GTK apps
  publish their tree. Host-agnostic: AT-SPI2 rides the session D-Bus on both
  mango and niri, so there is no per-host option. `programs.dconf.enable` may
  also be set by another feature (e.g. `easyeffects`); the two merge, only the
  `profiles.user` database is owned here.

## Work Guidance

- The daemon/MCP runtime inherits the client's environment. OpenCode's
  background service can be launched without the graphical session variables
  (as the T3/harness-spawned service is), so `features/opencode/home/opencode.json`
  gives the MCP entry `DISPLAY=:0` and `WAYLAND_DISPLAY=wayland-0` explicitly —
  the NIXPC mango values; update that entry if a session's compositor socket
  name differs. On Linux `cua-driver mcp` owns its runtime embedded and shuts
  it down on stdin EOF, so no separate `serve` daemon is needed for MCP; the
  CLI's `call`/`status` expects a `cua-driver serve` daemon.
- `cua-driver doctor` reports the desktop state; run it inside the graphical
  session with `DISPLAY`/`WAYLAND_DISPLAY` set. The default routes through
  XWayland + AT-SPI2; `CUA_DRIVER_RS_ENABLE_WAYLAND=1` opts into the
  experimental native Wayland backend.
- Known runtime limit, not a packaging bug: `get_desktop_state` capture goes
  through X11 `GetImage`, which XWayland refuses. `grim` remains the working
  capture path on both hosts. The a11y bus above is what the element-tree tools
  need; screen capture is the remaining gap.

## Verification

- Package build and binary checks (no activation/switch needed):

  ```bash
  nix build --impure .#packages.x86_64-linux.cua-driver
  ./result/bin/cua-driver --version          # cua-driver 0.85.0
  patchelf --print-interpreter ./result/bin/cua-driver   # nix glibc loader
  DISPLAY=:0 WAYLAND_DISPLAY=wayland-0 ./result/bin/cua-driver doctor
  ```

- After the switch that lands it:

  ```bash
  command -v cua-driver                      # /run/current-system/sw/bin/cua-driver
  DISPLAY=:0 WAYLAND_DISPLAY=wayland-0 cua-driver doctor
  patchelf --print-interpreter "$(command -v cua-driver)"  # nix loader
  ```

- The a11y bus (this module's other half) verifies two ways — the option
  resolves, and the bus actually has an owner in the live session:

  ```bash
  nix eval .#nixosConfigurations.NIXPC.config.services.gnome.at-spi2-core.enable --impure   # true
  busctl --user list | grep a11y            # org.a11y.Bus + a11y registryd units
  gsettings get org.gnome.desktop.interface toolkit-accessibility   # true
  ```

  `busctl` and `gsettings` run inside the graphical session (they need the
  session bus / the dconf DB the module writes).

- Repo ladder: `nix-instantiate --parse modules/features/computer-use/default.nix`
  then `nix run .#verify`.

## Child DOX Index

- None. This module is two files plus this doc.
