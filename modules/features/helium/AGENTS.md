# helium — Helium browser on both hosts

## Purpose

Installs [imputnet/helium](https://github.com/imputnet/helium) — a
privacy-focused Chromium fork — from upstream's signed Linux binary
tarball, repacked in-tree. Both hosts import it: NIXPC (alongside Brave,
which keeps its NVIDIA flag contract in `nixpc-desktop`) and ASAHI,
where it replaces Brave wholesale. Importing the NixOS module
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
- **The profile is app-owned, bar one file.** Helium's user-data dir is
  `~/.config/net.imput.helium`; nothing here manages it (no declared
  preferences, no extensions — Helium ships its own uBlock Origin fork).
  The one `home.file` is the aarch64 Widevine pointer below. The Linux
  tarball has no self-updater — never run one; a pin bump in
  `_helium.pkg.nix` is the only update path.
- **Widevine on aarch64 is pointed, on x86_64 it is downloaded.** The
  tarball bundles no CDM and Chromium's component updater has no
  ARM64/Linux Widevine payload — the gap `features/brave` pointers
  around for Brave on ASAHI. So the HM half writes
  `.config/net.imput.helium/WidevineCdm/latest-component-updated-widevine-cdm`
  at the packaged `widevine-cdm`'s linux_arm64 CDM, gated on
  `hostPlatform.isAarch64` (x86_64's updater fetches its own, exactly as
  with Brave). `force = true`, same reason as Brave's: Chromium rewrites
  the pointer at runtime, so the live file always diverges from the
  store text. **That file MUST be built from the inner (HM) `pkgs`, not
  the outer perSystem one:** perSystem `pkgs` carries no
  `allowUnfree` and eval dies refusing `widevine-cdm` — found 2026-12-14
  when the pointer first landed on ASAHI. (Firefox's Widevine on ASAHI
  is the separate `widevine` feature and is untouched.)
- **Hashes are per-architecture and move together.** Release assets are
  `helium-<version>-{x86_64,arm64}_linux.tar.xz`, GPG-signed (key
  `BE67 7C19 89D3 5EAB 2C5F 26C9 3516 01AD 01D6 378E`, upstream README).
  Bump `pinnedVersion` and both SRI hashes in one edit; `nix store
  prefetch-file <url>` re-derives a hash from the asset itself. The
  x86_64 hash at 0.23.3.1 is cross-checked by two independent packagers'
  pins agreeing.

## Work Guidance

- Both hosts. ASAHI swapped Brave for Helium on 2026-12-14 (verified:
  `packages.aarch64-linux.helium` builds — installCheck included — and
  ASAHI's toplevel evals with Helium in `da`'s profile, Brave gone, the
  Widevine pointer resolving at the packaged CDM). NIXPC keeps Brave
  beside it; do not "deduplicate" the two hosts' browsers.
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
nix build --no-link --print-out-paths '.#packages.aarch64-linux.helium'
nix eval --impure --json .#nixosConfigurations.NIXPC.config.home-manager.users.davr.programs.helium.commandLineArgs
nix eval --impure .#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.packages
nix eval --impure .#nixosConfigurations.ASAHI.config.home-manager.users.da.home.packages
nix eval --impure --raw .#nixosConfigurations.ASAHI.config.home-manager.users.da.home.file.'".config/net.imput.helium/WidevineCdm/latest-component-updated-widevine-cdm".text'
nix flake check --impure
```

The build's installCheck proves the ELF rewrite and launcher chain
resolve (both arches); the evals prove the merged flags, that the
(wrapped) package landed in davr's profile on NIXPC and `da`'s on ASAHI,
and that ASAHI's Widevine pointer resolves at the packaged CDM (the same
eval must *fail* — attribute missing — on NIXPC's x86_64). Neither
proves a Wayland window paints — that is the nixpc-desktop screenshot
check on NIXPC, and a real launch on ASAHI.

## Child DOX Index

None.
