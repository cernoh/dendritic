# helium — Helium browser on NIXPC

## Purpose

Installs [imputnet/helium](https://github.com/imputnet/helium) — a
privacy-focused Chromium fork — from upstream's signed Linux binary
tarball, repacked in-tree. Imported by `modules/hosts/NIXPC/default.nix`
only; ASAHI does not import it and keeps Brave. Importing the NixOS module
is the enable switch: it injects the home-manager half
(`homeManagerModules.helium`) through `home-manager.sharedModules`.

## Ownership

- `default.nix` — per-system package exposure, the `programs.helium`
  home-manager module (package + `commandLineArgs`), the NixOS switch
- `_helium.pkg.nix` — pinned tarball derivation: fetch, autoPatchelf,
  the `helium-wrapper` launcher, desktop entry/icon, installCheck

## Local Contracts

- **This is upstream's tarball, repacked — not a community flake and not
  nixpkgs.** Helium is absent from nixpkgs. Upstream's helium-linux README
  lists official formats (Debian repo, Fedora COPR, AppImage, binary
  tarball) and warns that unlisted packaging is not officially maintained;
  building from source means compiling Chromium. So the feature owns the
  derivation (the `hoard` pattern) instead of consuming
  `cjavad/nixpille-helium` or `amaanq/helium-flake`, which repackage the
  same tarball against their own locked nixpkgs: cjavad's current lock
  builds a binary whose loader mixes glibc 2.42 with an alsa-lib needing
  `GLIBC_2.43`, so it exits before `--version`. amaanq's derivation is the
  model for the wrapper shape (wrapGAppsHook3 over makeShellWrapper);
  amaanq's pinned build does run. Our pin tracks this flake's nixpkgs in
  one rev, and `installCheckPhase` (`helium --version` greps the pinned
  version) turns a loader break into a build failure.
- **The tarball, not the AppImage, the .deb, or Flatpak.** The tarball is
  a real ELF tree: autoPatchelf puts it on Nix libraries and Chromium's
  sandbox stays intact. The AppImage is a squashfs behind a stub that
  needs extraction/FUSE handling for no gain. The .deb would add
  dpkg-extraction for the same payload. Flatpak is refused upstream
  outright — it cannot package Chromium without breaking its sandbox —
  so no `flatpakNixpc` entry may ever carry Helium.
- **Wrap upstream's launcher, never the bare ELF.** `$out/bin/helium`
  (makeShellWrapper via gapps) execs `opt/helium/helium-wrapper`, which
  exports `CHROME_VERSION_EXTRA` (the placeholder `"custom"` is replaced
  with `"dendritic"` in `_helium.pkg.nix`, as upstream's comment
  invites), `CHROME_WRAPPER` and its own `LD_LIBRARY_PATH`, then execs
  the sibling `helium` binary. The wrapper's conditional flags
  (`--ozone-platform-hint=auto`, `WaylandWindowDecorations`,
  `--enable-wayland-ime=true`) expand at launch only when both
  `NIXOS_OZONE_WL` (wayland-base sets it on both hosts) and
  `WAYLAND_DISPLAY` are present — do not bake them in at build time.
- **Only the last `--enable-features` reaches Chromium.** The package
  wrapper's conditional `--enable-features=WaylandWindowDecorations`
  comes first; a `--enable-features` added via
  `programs.helium.commandLineArgs` (in this feature or in
  `nixpc-desktop`) silently replaces it. Repeat
  `WaylandWindowDecorations` if you ever add one. `--disable-features`
  has no package default to repeat — unlike Brave, Helium's wrapper adds
  none.
- **Vulkan stays off on NIXPC, for Helium exactly as for Brave.** The
  flags live in `features/nixpc-desktop` (`--disable-features=Vulkan,
  VulkanFromANGLE,DefaultANGLEVulkan` plus GPU rasterization); the
  contract and its A/B evidence are in
  `modules/features/nixpc-desktop/AGENTS.md`. This feature adds no ozone
  flag of its own — the wrapper's hint is the generic half, the
  nixpc-desktop flags are the NVIDIA half.
- **The profile is app-owned.** Helium's user-data dir is
  `~/.config/net.imput.helium`; nothing here manages it (no `home.file`,
  no declared preferences). Helium ships its own uBlock Origin fork, so
  no extensions are declared either. The Linux tarball has no
  self-updater — never run one; a pin bump in `_helium.pkg.nix` is the
  only update path.
- **Hashes are per-architecture and move together.** Release assets are
  `helium-<version>-{x86_64,arm64}_linux.tar.xz`, GPG-signed (key
  `BE67 7C19 89D3 5EAB 2C5F 26C9 3516 01AD 01D6 378E`, upstream README).
  Bump `pinnedVersion` and both SRI hashes in one edit; `nix store
  prefetch-file <url>` re-derives a hash from the asset itself. The
  x86_64 hash at 0.23.1.1 is cross-checked by two independent packagers'
  pins agreeing.

## Work Guidance

- NIXPC only. ASAHI does not import the module; the aarch64 hash is
  carried so enabling it there later is an import, not a repack.
- If Helium lands in nixpkgs, drop `_helium.pkg.nix`, point
  `programs.helium.package`'s default at `pkgs.helium`, and re-check the
  wrapper (nixpkgs' package will have its own ozone handling).
- Smoke-test a flag change without a rebuild the way nixpc-desktop does
  for Brave: `nix run .#helium -- --headless=new --no-sandbox
  --dump-dom about:blank` proves the binary renders; a Wayland-window
  check needs a real launch and a screenshot (`grim`), because the
  Vulkan failure is invisible in headless mode.

## Verification

```sh
nix-instantiate --parse modules/features/helium/default.nix
nix-instantiate --parse modules/features/helium/_helium.pkg.nix
nix build --no-link --print-out-paths '.#packages.x86_64-linux.helium'
nix eval --impure --json .#nixosConfigurations.NIXPC.config.home-manager.users.davr.programs.helium.commandLineArgs
nix eval --impure .#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.packages
nix flake check --impure
```

The build's installCheck proves the ELF rewrite and launcher chain
resolve; the evals prove the merged flags and that the (wrapped) package
landed in davr's profile on NIXPC. Neither proves a Wayland window
paints — that is the nixpc-desktop screenshot check.

## Child DOX Index

None.
