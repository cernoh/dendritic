# spotifast — Spotifast Flatpak on NIXPC plus its Dux-matugen theme

## Purpose

Installs [Spotifast](https://github.com/crmne/spotifast)
(`rocks.spotifast.Spotifast`, pinned `.flatpak` release bundle because there
is no Flathub listing) on NIXPC and makes its colours follow the Dux shell's
matugen palette in both appearances. `hosts/NIXPC/default.nix` imports
`flake.nixosModules.spotifast`; importing the NixOS module is the whole
enable switch (it imports `flatpakCommon` and injects the home-manager half).

## Ownership

- `default.nix` — NixOS half (`flatpakCommon` import, pinned bundle record,
  `home-manager.sharedModules` injection) and home-manager half (registered
  matugen user templates, activation theme-dir creation and settings seeder).
- `matugen/spotifast-dark.json` — dark Spotifast palette template.
- `matugen/spotifast-light.json` — light Spotifast palette template.

## Local Contracts

- **x86_64-linux only.** The release asset is `x86_64`; both the bundle list
  and the home-manager injection are gated with
  `lib.optionals pkgs.stdenv.hostPlatform.isx86_64`. It has no Flathub
  listing, so the bundle record pins the release URL and the asset's own
  `sha256`; a bundle record replaces its appId string and must never also be
  a bare app id. Bump URL, version and hash together.
- **Spotifast's live config lives in its Flatpak sandbox home:**
  `~/.var/app/rocks.spotifast.Spotifast/config/spotifast/` (`settings.json`
  and `themes/`). On Linux Spotifast watches `themes/` itself and reloads
  changed palettes without a rebuild or `reload-themes`.
- **Two palette files because Spotifast's file format names one `base`.**
  `matugen/spotifast-dark.json` writes `Matugen.json` (base `dark`) and
  `matugen/spotifast-light.json` writes `Matugen Light.json` (base `light`).
  Both are registered in `~/.config/matugen/dms/configs/spotifast.toml` as
  DMS user templates; both run on every DMS matugen pass (wallpaper/theme
  change), with colours from matugen, never `self.scheme`. Do not change a
  template's `base`, filename or output path without updating both files and
  the seeder.
- **Every Spotifast palette colour is mapped, in both files.** Spotifast
  rejects unknown fields or colour names, and omits some built-in defaults, so
  keep all 17 keys (`window`, `panel`, `surface`, `surface_hover`,
  `surface_active`, `outline`, `text`, `secondary`, `dim`, `accent`,
  `accent_hover`, `on_accent`, `danger`, `warning`, `overlay`, `shadow`,
  `tint`) with `#RRGGBB` or `#RRGGBBAA` values. `shadow` and `tint` carry
  alpha (`8c`/`32` and `12`). Change only the mapping table in the matching
  template file, then verify by rendering both templates with `matugen`.
- **Activation creates `themes/` before the first matugen run.** No status
  file or symlink is declared there; matugen is the writer. A missing theme
  file before matugen runs leaves Spotifast on its built-in palette.
- **Settings stay app-owned and are seeded only while Spotifast is closed.**
  `settings.json` is rewritten by Spotifast from memory. The activation
  seeder skips while `pgrep -x spotifast` matches (writing it then would be
  overwritten), and otherwise only:
  - creates a first-run settings file selecting Follow system with
    `Matugen Light.json` / `Matugen.json` in `theme_pair` and no cached
    palette; or
  - adds that `theme_pair` when `theme` is `system` (the default), no
    `custom_theme` is selected, and neither light nor dark pair slot is set.
  It never changes a non-system theme or an existing custom/pair selection.
  Palette caches are filled by Spotifast's next scan. Selection can always be
  changed in **Settings → Appearance → Theme**.

## Work Guidance

- Edit the two `matugen/*.json` files to retune the palette; edit `default.nix`
  only for paths, seeding, or the Flatpak pin. Keep the shared `flatpak`
  feature free of Spotifast, and keep the Spotifast theme feature's
  `xdg.configFile` entries out of `features/dux` (the Dux shell registers its
  own built-in templates; app templates live with the app feature, as for
  `features/t3code`).
- Before editing a release pin, bump `v0.18.0`/sha256 together and check with
  `node scripts/check-github-releases.mjs`; this feature has no flake input.
- Verify a template edit without rebuilding by rendering both templates with
  the live matugen binary and checking the outputs are valid JSON with all 17
  keys and hex values. A dry render must not touch the user's real palette.

## Verification

```sh
nix-instantiate --parse modules/features/spotifast/default.nix
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.services.flatpak.packages'
nix eval --impure --json '.#nixosConfigurations.ASAHI.config.services.flatpak.packages'
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.davr.xdg.configFile."matugen/dms/configs/spotifast.toml".text'
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.activation.spotifastTheme.data'
```

The NIXPC list must contain `rocks.spotifast.Spotifast` exactly once and the
ASAHI list must not contain it; the HM config must name both templates and
outputs under the Flatpak `themes/` directory and the activation must create
that directory and run the seeder. Eval does not prove matugen writes the
files or that Spotifast accepts/uses the theme: render the templates with
`matugen` and inspect the 17-colour result, then (after a switch) check the
app's **Appearance → Theme** picker lists `Matugen` and `Matugen Light`.

## Child DOX Index

None.
