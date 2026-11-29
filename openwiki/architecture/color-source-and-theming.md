---
type: architecture
title: The colour source and theming exceptions
description: How the sepia palette in modules/features/scheme becomes the flake-wide colour source through self.scheme, and how GTK, Qt, MangoWM, the terminal and the Pi TUI hand colour to the Dux shell's wallpaper-derived matugen palette at runtime instead.
tags: [nix, theming, palette, stylix, matugen, nixos]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-c77aba70d5ef4fca560321df
    resource: repo://modules/features/dux/AGENTS.md
  - id: openwiki-source-c0519909c16e137a3b267d1e
    resource: repo://modules/features/dux/shell.nix
  - id: openwiki-source-8b0ee20676ea384faa398107
    resource: repo://modules/features/ghostty/default.nix
  - id: openwiki-source-01560466c7110f4b24314a7c
    resource: repo://modules/features/mango/default.nix
  - id: openwiki-source-1907ec9d68c3f668c4c027bf
    resource: repo://modules/features/niri/default.nix
  - id: openwiki-source-9c4023d8fdd5c1e537668efd
    resource: repo://modules/features/noctalia/plugins/terminal/service.luau
  - id: openwiki-source-52a11cc189a6e3225571c65b
    resource: repo://modules/features/pi-coding-agent/default.nix
  - id: openwiki-source-15769164251c5144cc25aa86
    resource: repo://modules/features/pi-coding-agent/home/agent/settings.json
  - id: openwiki-source-5a80c464db59cd1d5e468ccc
    resource: repo://modules/features/scheme/default.nix
  - id: openwiki-source-dbf47223073821d1a9c53db3
    resource: repo://modules/features/stylix/default.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# The colour source and theming exceptions

`modules/features/scheme` is the single colour source for everything this flake
renders. It publishes `flake.scheme`, and every themed feature reads
`self.scheme` instead of writing a hex of its own. Five surfaces are the
documented exception: they follow the Dux shell's wallpaper-derived palette at
runtime, because they must recolour when the wallpaper changes rather than when
the flake is rebuilt.

## One palette, many documents

`scheme/default.nix` declares `options.flake.scheme` as `lib.types.raw` and
assigns `config.flake.scheme` from a single local `palette` attrset of bare hex
values with no leading `#`. Everything else is a derivation of that attrset, so
repointing the whole desktop means editing `palette` and nothing else.

| Output | Shape |
| --- | --- |
| `name` / `mode` | `"sepia"` / `"dark"` |
| `palette` | bare hex roles (`base`, `surface`, `text`, `primary`, `error`, …) |
| `hex` | `lib.mapAttrs`-prefixed `#rrggbb` of `palette` |
| `rgb` | `"r g b"` decimal, hex-digit arithmetic in the module, for KDL consumers |
| `base16` | the 16 editor slots 00–0F, `#rrggbb`, consumed by `nvf` |
| `ansiNormal` / `ansiBright` | eight terminal colours each in the documented key order |
| `museum` | `brassLt`, `paper3`, `patina` |
| `noctalia` / `notebook` | palette documents for the shell, keyed `dark` |
| `greeter` | the same 16 roles renamed to the greeter's `snake_case` keys; consumed by `features/noctalia-greeter`, which the Dux suite has replaced on both hosts |
| `omp` | omp theme token map |
| `pi` | `{ colors, export }`, the pi TUI token map |
| `html` | `render_html` CSS-role document |
| `wallpaper` | `./wallpapers/monet-water-lilies.jpg` |

Two details in that table are contracts rather than conveniences.

`museum` holds three materials the museum reskin maps onto no M3 role, so they
are values, not mappings. They ride into the rendered noctalia palette as
`dark.museum`, and Noctalia's `readPaletteJson` ignores keys it does not know,
so the museum plugin resolves every token from one file and carries no hex in
Luau.

The noctalia document must contain a `dark` object. The shell parses the file
with its community-palette reader, which rejects a document without one and
falls back to the builtin palette; `light` is deliberately omitted so the shell
reuses dark in both modes. `notebook` is a second complete palette (paper stock
and ink) that can never be an edit to `sepia`, because `theme.custom_palette`
selects one or the other and both documents land in the same directory.

## What nix renders from it

The consumers are ordinary attrset reads, which is why a role change propagates
without touching them:

- `nvf` takes `self.scheme.base16` as `base16-colors`.
- `mango` writes `focus_color`, `border_color`, `urgent_color`, `root_color` and
  `shadows_color` from `self.scheme.palette.*` into its rendered config, and
  passes `self.scheme.palette.*` to swaylock's ring/key/line/inside colours.
- `programming` renders the tmux status line from `self.scheme.hex.*`.
- `vesktop`, `wayfinder-dashboard` (as `M3_*` environment variables) and
  `retrosmart-cursor` each map the palette onto their own variable names.
- `noctalia` renders `customPalettes.sepia = self.scheme.noctalia` into
  `~/.config/noctalia/palettes/sepia.json` and sets
  `settings.wallpaper.default.path` from `self.scheme.wallpaper`.
- `omp` writes `~/.omp/agent/themes/sepia.json` from `self.scheme.omp` and
  `~/.omp/agent/html-theme.json` from `self.scheme.html` in its activation.
- `pi-coding-agent` writes `~/.pi/agent/themes/sepia.json` from
  `self.scheme.pi` in `home.activation.piTheme`.

`scheme.pi` is complete by contract: pi requires all 53 colour tokens plus
`thinkingMax`, `searchMatchBg` and `searchMatchText`, and silently falls back to
its built-in `dark` theme for any missing token. The same rule applies to
`scheme.omp`, where a missing token makes omp fall back to `dark`.

### Consumers that cannot read nix values

A static file cannot evaluate the flake, so two consumers keep a copy and name
the source in a comment:

- `modules/features/niri/config.kdl` — its focus-ring, border and shadow colours
  are a copy of the sepia palette; the two must be kept in sync by hand.
- `modules/features/noctalia/plugins/terminal/service.luau` — the plugin runs in
  a Luau sandbox, so it reads the rendered document back from
  `~/.config/noctalia/palettes/<theme.custom_palette>.json` rather than a nix
  value.

## The runtime exception, and why stylix colours nothing

`features/dux/shell.nix` sets `programs.dank-material-shell.enableDynamicTheming
= true`, which puts `matugen` on PATH. The shell's `matugenTemplate*` settings
then write *include* files from the current wallpaper:
`~/.config/gtk-{3,4}.0/dank-colors.css` (and `gtk.css` itself),
`~/.config/mango/dms/colors.conf`, `~/.config/ghostty/themes/dankcolors`,
`~/.config/qt6ct/colors/matugen.conf` and `~/.config/qtengine/config.json`. A
wallpaper change recolours all of them with no rebuild.

`features/stylix` is loaded but colours nothing, on purpose. Both its halves set
`targets.gtk.enable = false` and `targets.qt.enable = false`:

- a stylix `gtk.css` is a store symlink, and DMS's `gtk.sh` refuses to touch a
  user-managed `gtk.css` symlink, so leaving the target on pins GTK to the
  build-time palette and silently drops every matugen colour. The HM half
  therefore also sets `gtk.gtk4.theme = null`, because HM renders a non-null
  value as exactly that symlink and `gtk.sh` then exits 1 with "Failed to apply
  GTK".
- a stylix Qt target writes a Kvantum theme plus `QT_STYLE_OVERRIDE=kvantum`,
  which beats the `qt6ct` config DMS writes, so two owners would drift.

What stylix still owns is the non-colour scaffolding: `autoEnable = false`,
`homeManagerIntegration.autoImport = false`, `polarity = self.scheme.mode`,
`base16Scheme = self.scheme.base16`, HM's `gtk` options with `adw-gtk3` and the
font taken from `stylix.fonts`, and a `qt` module pointed at `qt6ct` for
`QT_QPA_PLATFORMTHEME`.

### The five surfaces that follow the wallpaper

| Surface | How it gets its colour |
| --- | --- |
| GTK | `dank-colors.css` plus the `gtk.css` DMS creates itself |
| Qt | `~/.config/qt6ct/colors/matugen.conf` + `qt6ct.conf`, platform theme `qt6ct` |
| MangoWM | `source_optional = /home/<user>/.config/mango/dms/colors.conf` |
| the terminal | ghostty's `--theme=dankcolors` |
| the Pi TUI | `"theme": "system"` in `~/.pi/agent/settings.json` |

Two of those are easy to break in a rebuild:

The mango include is *appended* after the settings render rather than written
into the settings attrset. `toMango` sorts attributes, and a `*_color` key that
sorts after `source_optional` (`urgent_color`) would beat the include. It is
`source_optional`, not `source`, because the build-time `mango -c -p` gate runs
in the sandbox where that path cannot exist, and absolute rather than `./`
because a relative path resolves against the store directory. The rendered file
still goes through `mango -c <file> -p` as a build gate.

The ghostty wrapper passes **no** colour key at all — no `--background`,
`--foreground`, `--palette` or `--cursor-*` — because an explicit colour always
beats a `theme` in any order, which would pin the terminal to the build-time
palette and silently ignore every matugen run. A missing theme file is not an
error, so the terminal still starts before matugen has painted.

The Pi TUI is the cheapest of the five: pi's own `system` theme builds its
palette from the terminal's reported colours, and ghostty's colours are the
matugen output, so nothing is rendered or copied per wallpaper. The generated
`~/.pi/agent/themes/sepia.json` stays as an explicit override (`/theme sepia`)
and is not the live default.
