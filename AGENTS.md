# dendritic — DOX rail

dendritic-pattern master flake for `NIXPC` (x86_64-linux, MangoWM) and `ASAHI`
(aarch64-linux, Niri). Every `modules/**/*.nix` is a flake-parts module
auto-registered by `import-tree`; `flake.nix` re-exports `nixosConfigurations`,
`overlays`, `packages`, and `checks`.

Project-wide contracts: dendritic pattern (`modules/` auto-registration, `/_`
exclusion, `flake.nixosModules`/`flake.homeManagerModules` as values),
`--impure` required for deploy (`hardwareFromMachine` reads
`/etc/nixos/hardware-configuration.nix`), deploy is `nh os switch --impure`
as the normal user — never `sudo nh` — with the per-host flake path and host
name in `modules/hosts/AGENTS.md`, dual-homed `nixConfig` caches
(`flake.nix` + `modules/system/core/nix-settings.nix` stay in sync; an input
whose packages upstream publishes to a cache MUST NOT follow `nixpkgs`), one
color source (`self.scheme` from `modules/features/scheme` for everything nix
renders and never a hardcoded hex; GTK, Qt, MangoWM, the terminal, the Pi
TUI and T3 Code are the documented exception and follow the Dux shell's
wallpaper-derived palette at runtime — the Pi TUI through
`"theme": "system"`, which reads the terminal's own colors, T3 Code through
a matugen template this repo registers), `nixfmt` (RFC style) formatting.

Verification ladder (cheapest first): `nix-instantiate --parse <file>` →
`nix eval .#nixosConfigurations.<HOST>.config.<option> --impure` →
`nix run .#verify` / `nix flake check --impure` (parse, eval-pure, hardware,
fmt, aggregate gates from `modules/verify.nix`).

## DOX framework

- DOX is highly performant AGENTS.md hierarchy installed here
- Agent must follow DOX instructions across any edits

## Core Contract

- AGENTS.md files are binding work contracts for their subtrees
- Work products, source materials, instructions, records, assets, and durable
  docs must stay understandable from the nearest applicable AGENTS.md plus every
  parent AGENTS.md above it

## Read Before Editing

1. Read the root AGENTS.md
2. Identify every file or folder you expect to touch
3. Walk from the repository root to each target path
4. Read every AGENTS.md found along each route
5. If a parent AGENTS.md lists a child AGENTS.md whose scope contains the path,
   read that child and continue from there
6. Use the nearest AGENTS.md as the local contract and parent docs for repo-wide
   rules
7. If docs conflict, the closer doc controls local work details, but no child
   doc may weaken DOX

Do not rely on memory. Re-read the applicable DOX chain in the current session
before editing.

## Update After Editing

Every meaningful change requires a DOX pass before the task is done.

Update the closest owning AGENTS.md when a change affects:

- purpose, scope, ownership, or responsibilities
- durable structure, contracts, workflows, or operating rules
- required inputs, outputs, permissions, constraints, side effects, or artifacts
- user preferences about behavior, communication, process, organization, or
  quality
- AGENTS.md creation, deletion, move, rename, or index contents

Update parent docs when parent-level structure, ownership, workflow, or child
index changes. Update child docs when parent changes alter local rules. Remove
stale or contradictory text immediately. Small edits that do not change behavior
or contracts may leave docs unchanged, but the DOX pass still must happen.

## Hierarchy

- Root AGENTS.md is the DOX rail: project-wide instructions, global preferences,
  durable workflow rules, and the top-level Child DOX Index
- Child AGENTS.md files own domain-specific instructions and their own Child DOX
  Index
- Each parent explains what its direct children cover and what stays owned by
  the parent
- The closer a doc is to the work, the more specific and practical it must be

## Child Doc Shape

- Create a child AGENTS.md when a folder becomes a durable boundary with its own
  purpose, rules, responsibilities, workflow, materials, or quality standards
- Work Guidance must reflect the current standards of the project or user
  instructions; if there are no specific standards or instructions yet, leave it
  empty
- Verification must reflect an existing check; if no verification framework
  exists yet, leave it empty and update it when one exists

Default section order:

- Purpose
- Ownership
- Local Contracts
- Work Guidance
- Verification
- Child DOX Index

## Style

- Keep docs concise, current, and operational
- Document stable contracts, not diary entries
- Put broad rules in parent docs and concrete details in child docs
- Prefer direct bullets with explicit names
- Do not duplicate rules across many files unless each scope needs a local
  version
- Delete stale notes instead of explaining history
- Trim obvious statements, repeated rules, misplaced detail, and warnings for
  risks that no longer exist

## Closeout

1. Re-check changed paths against the DOX chain
2. Update nearest owning docs and any affected parents or children
3. Refresh every affected Child DOX Index
4. Remove stale or contradictory text
5. Run existing verification when relevant
6. Report any docs intentionally left unchanged and why

## Work Guidance

- **Sweeping custom GitHub-release pins:** run
  `node scripts/check-github-releases.mjs`; it scans release URLs and
  `fetchFromGitHub` tags under `modules/` and `flake.nix`, compares them with
  GitHub's latest releases, and prints pinned vs latest with the owning file.
  Bump versions and hashes together, then update `flake.lock` if an input pin
  moved. Details: `scripts/AGENTS.md`.

## User Preferences

- **Browser tool priority (global):** `agent-browser` is the first port of
  call for any web/browser automation.
  `computer-use` (Cua Driver via the `cua-driver` CLI/MCP server) is fallback only
  and must be used sparingly — when `agent-browser` cannot do the job (native
  desktop apps, OS-level interaction, or explicit user request). Prefer
  `agent-browser` for all web tasks.

When the user requests a durable behavior change, record it here or in the
relevant child AGENTS.md

## Feature Addition Contract

- Any new feature MUST be added dendritically: its own folder under
  `modules/features/<name>/`, its own `default.nix` entry point, and a
  link/import from the best-fitting consumer (`modules/attrs/` machine-class
  bundle such as `desktop`/`programming`, or `modules/system/` /
  `modules/hosts/` where appropriate). Never inline a feature into an existing
  module or a host preset.
- The folder MUST contain an `AGENTS.md` when it becomes a durable boundary (own
  purpose, rules, or workflow), following the Child Doc Shape, and the parent
  `modules/features/AGENTS.md` Child DOX Index MUST list it.
- The feature exposes `flake.nixosModules.<name>` /
  `flake.homeManagerModules.<name>` and is enabled by import, per
  `modules/features/AGENTS.md`. Verify with
  `nix-instantiate --parse modules/features/<name>/default.nix` then
  `nix flake check --impure`.
- The feature should be entirely self contained. If it requires a package, it
  should import it itself, and be fully self-sufficient.

## Child DOX Index

- `modules/` — dendritic flake-parts tree (auto-registration, `parts.nix`,
  `verify.nix`, `_` exclusion) → `modules/AGENTS.md`
  - `modules/attrs/` — machine-class bundles (`desktop`, `gaming`,
    `programming`) → `modules/attrs/AGENTS.md`
  - `modules/features/` — opt-in feature modules (import = enable, HM vs NixOS,
    out-of-store symlinks) → `modules/features/AGENTS.md`
    - `modules/features/motrix/` — Motrix AppImage GUI (bundled aria2 engine, no system daemon; downloads in `/mnt/2tb-storage/downloads`, RPC secret seeded into `system.json`), NIXPC only → `modules/features/motrix/AGENTS.md`
    - `modules/features/bottles/` — Bottles Wineprefix manager (nixpkgs multiArch FHS wrapper) through the `gaming` bundle, NIXPC only, no Nix-owned config → `modules/features/bottles/AGENTS.md`
    - `modules/features/btrfs/` — btrfs system support and monthly
      `services.btrfs.autoScrub` across every btrfs filesystem (one mount
      point per unique device from nixpkgs' default `fileSystems` list),
      imported by NIXPC → `modules/features/btrfs/AGENTS.md`
    - `modules/features/clight/` — `services.clight` (user client + root
      `clightd` daemon) for the DMS DankClight plugin, ASAHI only, both
      binaries in-tree-patched (clightd wlr-screencopy cleanup NULL deref;
      clight keyboard backlight kept lit briefly after idle-dim, ALS-driven
      via `KbdBacklight`) →
      `modules/features/clight/AGENTS.md`
    - `modules/features/codegraph/` — local code knowledge graph CLI/MCP
      server from colbymchenry/codegraph, pinned npm platform bundles patched
      for NixOS and registered in OpenCode and Pi →
      `modules/features/codegraph/AGENTS.md`
    - `modules/features/computer-use/` — wlroots capture/injection tools,
      Nix-packaged pinned `cua-driver` CLI/MCP, AT-SPI2 a11y bus →
      `modules/features/computer-use/AGENTS.md`
    - `modules/features/determinate/` — Determinate Nix as the system Nix on
      both hosts (via `core`): `nix.package` owner, no-`nixpkgs`-follow
      input, dual-homed install cache, nixd-managed `nix.conf` →
      `modules/features/determinate/AGENTS.md`
    - `modules/features/fish/` — the interactive shell: plugins, the `mkForce`'d
      out-of-store `config.fish`, and the binaries it runs (its own `direnv`;
      startup hooks resolve by name, never by store path) →
      `modules/features/fish/AGENTS.md`
    - `modules/features/funes/` — pinned prebuilt `funes` binary plus its
      mandatory `hf` and `trufflehog` companions, no auto `funes add` →
      `modules/features/funes/AGENTS.md`
    - `modules/features/helium/` — Helium browser on both hosts:
      upstream's signed Linux tarball repacked in-tree, `helium-wrapper`
      launcher chain, the aarch64 Widevine pointer, no
      nixpkgs/community-flake/Flatpak route →
      `modules/features/helium/AGENTS.md`
    - `modules/features/hoard/` — pinned rleeon/hoard game-save CLI, GUI AppImage
      (`hoard-desktop`) and its `hoard.service` user daemon, NIXPC only, no
      overlay or upstream self-install/upgrade → `modules/features/hoard/AGENTS.md`
    - `modules/features/lane/` — pinned lukeed/lane copy-on-write worktree
      CLI, `.lane/` memory protocol, all worktree work lands via
      `lane merge` → `modules/features/lane/AGENTS.md`
    - `modules/features/maccel/` — NIXPC-only mouse acceleration driver +
      CLI/TUI: upstream module imported whole with in-tree kbuild
      `modules_install` package override, `enableCli` + `maccel` group for
      non-sudo live tuning → `modules/features/maccel/AGENTS.md`
    - `modules/features/noctalia/` — Noctalia shell, the `cernoh/terminal`
      plugin, `ghostty-term` helper → `modules/features/noctalia/AGENTS.md`
    - `modules/features/nushell/` — secondary interactive shell with
      live-editable config and `nu --mcp` registered in OpenCode/Pi/OMP →
      `modules/features/nushell/AGENTS.md`
    - `modules/features/nix-crab/` — NIXPC-only Steam stack: upstream
      `DarkReaperBoy/steamlauncher`'s one `programs.nix-crab.*` module, nix-crab
      as the sole owner of `programs.steam`, headcrab owning SLSsteam (upstream
      `slssteam.enable` off), and every config-owning option left off (see the
      `nix-crab` bullet in `modules/features/AGENTS.md`)
    - `modules/features/omp/` — Oh My Pi overlay, HM wrapping, managed-skills,
      agent definitions, plugins, `~/.omp` → `modules/features/omp/AGENTS.md`
    - `modules/features/opencode/` — OpenCode config tree, no plugins or local
      extensions, Nix-packaged `browse` MCP against the real Helium browser,
      `cua-driver` MCP + vendored skill pack →
      `modules/features/opencode/AGENTS.md`
    - `modules/features/performance/` — NIXPC-only full-performance profile
      (PPD/TLP force-disabled, governor + AMD EPP/boost pinned, NVIDIA power
      limit raised to hardware max), counterpart to `system/watt` →
      `modules/features/performance/AGENTS.md`
    - `modules/features/photocraft/` — NIXPC-only PhotoCraft image editor and
      `photocraft-cli` from upstream's pinned Linux x86_64 release tarball
      (patchelf, `autoAddDriverRunpath`, `makeWrapper`); headless MCP wired
      into OpenCode/Pi/OMP with home read/write roots; Wayland drag-and-drop
      and printing caveats → `modules/features/photocraft/AGENTS.md`
    - `modules/features/pi-coding-agent/` — Pi with only the to-do
      (`@juicesharp/rpiv-todo`) and subagent (`pi-subagents`) plugins, no local
      extensions or package patches, the PATH `pi` shim, tracked runtime state
      under `~/.pi/agent`; the old `headroom-proxy` module is retained
      unimported while Headroom is disabled →
      `modules/features/pi-coding-agent/AGENTS.md` (config tree:
      `home/agent/AGENTS.md`)
    - `modules/features/pi-bolt/` — Pi-Bolt release pin, the Bun ELF patch rules
      (interpreter yes, rpath never), version skew against
      `pkgs.pi-coding-agent` → `modules/features/pi-bolt/AGENTS.md`
    - `modules/features/printing/` — CUPS + Avahi mDNS printing capability on
      both hosts (socket-activated localhost CUPS, IPP Everywhere/AirPrint
      driverless, gutenprint/hplip/splix, `nssmdns4`), no queue or SANE, portal
      Print via `xdg-desktop-portal-gtk` →
      `modules/features/printing/AGENTS.md`
    - `modules/features/tuxblox/` — NIXPC-only Roblox Player and Studio via
      the pinned x86_64 TuxBlox Flatpak bundle, plus the
      `tuxblox-studio-mcp` wrapper for Studio's built-in MCP server →
      `modules/features/tuxblox/AGENTS.md`
    - `modules/features/t3code/` — T3 Code desktop + always-on HM server
      unit (the T3 Connect host; the desktop attaches to it), the
      per-arch ozone wrapper (X11 on x86_64, Wayland on aarch64), its
      matugen template (one theme covering both appearances, written at
      wallpaper-change time, never by HM activation), and the Ascend
      custom frontend built in-tree and copied to
      `~/.local/share/t3code-custom-frontend` → `modules/features/t3code/AGENTS.md`
    - `modules/features/wayfinder-dashboard/` — mobile Wayfinder queue, project
      spaces, Herdr/Pi launches, per-ticket terminal →
      `modules/features/wayfinder-dashboard/AGENTS.md`
    - `modules/features/wfhelper/` — pinned Warframe companion AppImage,
      `appimageTools.extract` + native (no-bwrap) launcher packaging, and the
      host-wide ptrace sysctl its in-game features need →
      `modules/features/wfhelper/AGENTS.md`
  - `modules/hosts/` — host presets (`NIXPC` x86_64, `ASAHI` aarch64,
    `hardwareFromMachine` gate) → `modules/hosts/AGENTS.md`
  - `modules/system/` — cross-host system modules (core, home-manager, network,
    audio, drivers, …) → `modules/system/AGENTS.md`
    - `modules/system/hardware-profiles/` — the nixos-hardware registry and its
      per-host coverage matrix (why each upstream profile is applied or
      rejected) → `modules/system/hardware-profiles/AGENTS.md`
- `.github/` — CI, STE prose lint, workflows, templates → `.github/AGENTS.md`
- `docs/` — Fumadocs documentation site (`docs/content/docs`), Next.js static
  export published to GitHub Pages by `.github/workflows/docs.yml` →
  `docs/AGENTS.md`
- `scripts/` — repo maintenance scripts (GitHub-release pin sweeper) →
  `scripts/AGENTS.md`

> Nearest AGENTS.md controls local detail; parent docs supply repo-wide rules.
> Walk root → target, reading every AGENTS.md on the path.

## Documentation

- The published documentation source of truth is `docs/` — Fumadocs on
  Next.js, static export, deployed to GitHub Pages by
  `.github/workflows/docs.yml` at https://cernoh.github.io/dendritic/

<!-- lane:protocol -->
## Context memory

- Before editing a file, read `.lane/memory/<path>/` if it exists, or run `lane why <path>`.
- Record non-obvious findings with `lane note add <path> -a <anchor> "..."`.
- Do not edit `.lane/` by hand; landing manages it.
- Land with `lane merge`, or `lane push` where trunk is protected, then `lane prune` once it merges.
- Detailed workflow lives in `.agents/skills/lane/SKILL.md`; run `lane install skill` if it is absent.
<!-- /lane:protocol -->
