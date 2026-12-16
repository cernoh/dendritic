# photocraft feature — PhotoCraft image editor and its headless CLI on NIXPC.
#
# [PhotoCraft](https://github.com/storytold/photocraft) is an open-source
# Photoshop reimplementation in Rust: a desktop image editor (`photocraft`)
# with a headless CLI and MCP server (`photocraft-cli`) driving the same
# engine. The package is the pinned official Linux x86_64 release tarball,
# repacked in-tree in `_photocraft.pkg.nix` (the hoard/helium pattern) — see
# that file's header for the pin, why the tarball beats the AppImage, .deb,
# .rpm, Flatpak and a source build, and the bump recipe.
#
# Scope and shape, both deliberate:
#   - NIXPC only, imported by `hosts/NIXPC/default.nix`; ASAHI stays untouched.
#     The pinned asset is x86_64-linux only.
#   - One package installs both binaries and the release's share payload
#     (desktop entry, icons, AppStream metadata, MIME definitions, shell
#     completions, man pages and docs). The NixOS module adds it to
#     `environment.systemPackages`, so `photocraft`, `photocraft-cli` and the
#     menu entry all arrive from this import — import IS enabling.
#   - No Nix-owned config: PhotoCraft keeps its settings in app-owned runtime
#     state (`~/.config/photocraft`, overridable with `PHOTOCRAFT_CONFIG_DIR`;
#     crash-recovery autosaves under `~/.local/state/photocraft/Recovery`).
#     Nothing here writes it. There is no self-updater in the tarball; updates
#     are a pin bump.
#   - Host responsibilities this feature does NOT duplicate: graphics drivers
#     (`hardware.graphics.enable` via NIXPC's `nvidiaDrivers`), the portal
#     stack and session bus (`system/wayland` / `system/portals`), and CUPS.
#     Printing routes go through the host's CUPS socket (`/run/cups/cups.sock`)
#     or the freedesktop print portal when no print server answers; see
#     `AGENTS.md` for the caveats.
#
# Wayland drag-and-drop is unsupported by upstream (winit 0.30 has no Wayland
# drag-and-drop): use File › Open, Ctrl+V after copying the image in the file
# manager, `WAYLAND_DISPLAY= photocraft` (XWayland), or Preferences ›
# Performance › Linux display server = X11. On a fractional display scale the
# XWayland window is drawn at lower resolution and blurred; native Wayland is
# sharp. Full caveats: `./AGENTS.md`.
{ self, moduleWithSystem, ... }:
let
  name = "photocraft";
in
{
  flake.nixosModules.${name} = moduleWithSystem (
    { self', ... }:
    {
      # The whole enable switch: both binaries, the desktop entry and its
      # icons/metainfo/MIME definitions land in the system profile.
      environment.systemPackages = [ self'.packages.${name} ];
    }
  );

  perSystem =
    { pkgs, ... }:
    let
      photocraft = pkgs.callPackage ./_photocraft.pkg.nix { };
    in
    {
      packages.${name} = photocraft;

      apps.${name} = {
        type = "app";
        program = "${photocraft}/bin/photocraft";
        meta.description = "Launch PhotoCraft";
      };

      # The headless CLI/MCP server from the same tarball, exposed separately
      # so `nix run .#photocraft-cli -- --version` does not need the GUI entry.
      apps.photocraft-cli = {
        type = "app";
        program = "${photocraft}/bin/photocraft-cli";
        meta.description = "Run the PhotoCraft CLI";
      };
    };
}
