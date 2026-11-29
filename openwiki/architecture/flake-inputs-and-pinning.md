---
type: architecture
title: Flake inputs and pinning policy
description: Which flake inputs must follow nixpkgs and which must not, how the dms rev is pinned and what undoes it, the flake-false source-tree inputs, the dual-homed nixConfig cache list, and what the weekly lock-bump PR does not verify.
tags: [nix, flakes, inputs, pinning, binary-cache, ci]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-65aa4446196c54f769b75014
    resource: repo://.github/AGENTS.md
  - id: openwiki-source-9d2896f65899d0d09dd19fca
    resource: repo://.github/workflows/update-flake.yml
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-3eda5d2b85501c78fc0ba02d
    resource: repo://flake.nix
  - id: openwiki-source-c77aba70d5ef4fca560321df
    resource: repo://modules/features/dux/AGENTS.md
  - id: openwiki-source-7b237794c7615f2ef143ab2d
    resource: repo://modules/system/AGENTS.md
  - id: openwiki-source-c278c0f7d45f488c94ac0b26
    resource: repo://modules/system/core/nix-settings.nix
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Flake inputs and pinning policy

`flake.nix` declares twenty-three inputs (`nixpkgs` plus twenty-two), and the
follow-or-not decision on the package-bearing ones is a correctness decision, not
a preference. Getting it wrong is silent: the flake still evaluates, it just
stops substituting or starts evaluating against a second nixpkgs.

## The rule

An input whose packages upstream publishes to a binary cache **must not** follow
`nixpkgs`. A follow changes every store path in those packages, so nothing on the
upstream cache matches and Nix compiles them from source. Everything else
follows, so the whole tree shares one `nixpkgs` evaluation.

| Decision | Inputs |
| --- | --- |
| follows `nixpkgs` | `home-manager`, `nvf`, `asahi`, `mangowm`, `stylix`, `qmd`, `nixos-hardware`, `bootvine`, `nix-crab`, `assella` |
| must **not** follow | `noctalia`, `noctalia-greeter`, `dms`, `dms-greeter`, `dsearch`, `dcalendar`, `nix-flatpak` |
| no flake at all (`flake = false`) | `dojjo`, `retrosmart-cursor` |
| build tooling, no `nixpkgs` input consumed | `flake-parts`, `import-tree`, `wrappers` |

### The follows that are load-bearing

`asahi` follows because the apple-silicon-support modules inject packages
(`alsa-ucm-conf-asahi`, …) into host configs; without the follow they resolve
against that input's own eval system and break `ASAHI` evaluations from any other
machine (the refusal that made cross-machine eval impossible).

`stylix` follows because it themes the GTK and Qt packages of the evaluated
system and refuses to mix package sets. `nixos-hardware` follows because every
profile is a plain NixOS module reading the host's `pkgs`/`lib`, so a
non-followed copy would evaluate against a second nixpkgs and duplicate store
paths.

### The follows that would be fatal

`noctalia` tracks the upstream `cachix` branch precisely so it points at the
newest commit CI has already cached. A follow would change every store path in
the shell build and make `noctalia.cachix.org` useless. `noctalia-greeter` has no
such branch and tracks `main`, so a bump to a commit upstream CI has not built yet
costs exactly one local build.

The four Dux inputs are consumed **only** for their modules. Each feature leaves
`package` at the upstream default, which `mkModuleWithDmsPkgs` builds from the
consumer's own `pkgs` — so none of those locked nixpkgs trees enters the eval.
Referencing `inputs.dms.packages.<system>.default` instead would pull in a second
nixpkgs *and* change nothing a cache could substitute, because dux publishes no
binary cache at all.

## The dms override pin

`dms` is pinned to a specific rev (`35657a5f…`, upstream `e919c08`, 2026-11-09)
rather than tracking the input's default branch. The reason is a Go
`vendorHash`: dux-shell at or after `8f8ccd0` ships a `vendorHash` computed
against its own locked nixpkgs' Go, so `go mod vendor` under this flake's
`go-1.27.3` produces a different tree and `dms-shell`'s go-modules FOD fails with
a hash mismatch. The pinned rev is the one the running system was built from and
it realizes.

A plain `nix flake update dms` silently undoes the override and breaks the build
again. Re-check the hash before bumping, and use
`nix flake lock --override-input dms …` rather than an unrestricted update.

## `flake = false` inputs are source trees

`dojjo` (tag `v0.2.2`) and `retrosmart-cursor` (tag `v2.0.1`) carry no flake. Only
the unpacked source tree crosses the boundary, consumed by
`features/dojjo/_dojjo.pkg.nix` (Dart AOT fallback, binary-release pin) and
`features/retrosmart-cursor/_retrosmart-cursor.pkg.nix` (XPM artwork and build
scripts).

`retrosmart-cursor` has one non-obvious constraint: its URL is a plain
`https://github.com/…/archive/refs/tags/v2.0.1.tar.gz` rather than `git+https`,
because this host's Nix cannot fetch a `git+https` input at all. The URL
previously pointed at a third-party mirror that became NXDOMAIN, which silently
blocked every fresh `nixos-install` from this flake; the upstream tag archive is
byte-identical, so the URL moved back to `github.com` and `flake.lock` needed no
change.

## The cache list is dual-homed

`flake.nix:nixConfig` and `modules/system/core/nix-settings.nix` carry the same
seven substituters and their public keys, and a handoff comment in both files says
to keep them in sync. Nothing enforces it.

- `cache.nixos.org` must stay **first** in the NixOS settings, because assigning
  `substituters` replaces the built-in default and a user shell whose Home
  Manager config overrides `substituters` otherwise loses the official cache
  entirely.
- `nixos-apple-silicon.cachix.org` covers most of ASAHI's packages but **not** the
  bootchain: upstream publishes no cache for `linux-asahi`/`uboot-asahi`/`m1n1`,
  so every `asahi` input bump rebuilds roughly four heavy derivations on the Mac.
  The strategy decision is to keep the cache and accept the local build.

`nixConfig` exists so a caller gets the caches regardless of a broken global
`~/.config/nix/nix.conf`; CI opts into it with `--accept-flake-config`.

## Build parallelism lives in nix-settings, not the flake

`max-jobs = 4` with `cores = 0` and `max-substitution-jobs = 32` are set in
`nix-settings.nix`, not `nixConfig`, because they depend on the machine's core
count. The NixOS default (`max-jobs = auto`, `cores = 0`) oversells `nproc²`
processes; `cores = 0` is deliberate, because it hands a single heavy derivation
the whole box — which is what `linux-asahi` needs. ASAHI overrides both in
`asahiConfiguration.nix`.

## The weekly bump arrives unvalidated

`.github/workflows/update-flake.yml` runs `nix flake update` on a Monday 06:00
cron and opens `automation/update-flake-lock`. Two facts decide how to treat that
PR:

- **GitHub runs no workflows on a PR that `GITHUB_TOKEN` opened**, so the bump
  arrives with no checks at all. Close and re-open it to start `Nix CI` and `Nix
  quality`.
- The job itself needs the repository setting
  `can_approve_pull_request_reviews: true`, or it dies at the last step with
  "GitHub Actions is not permitted to create or approve pull requests". Check it
  with `gh api repos/<owner>/<repo>/actions/permissions/workflow`.

`nixos-hardware` is the input to watch after a bump: it follows `nixpkgs` but
publishes no tags, so the lock is its only pin, and a changed upstream `common/`
profile can invalidate a rejection recorded in
`modules/system/hardware-profiles/AGENTS.md`.
