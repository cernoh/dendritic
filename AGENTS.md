# dendritic — DOX rail

dendritic-pattern master flake for `NIXPC` (x86_64-linux, MangoWM) and `ASAHI`
(aarch64-linux, Niri). Every `modules/**/*.nix` is a flake-parts module
auto-registered by `import-tree`; `flake.nix` re-exports `nixosConfigurations`,
`overlays`, `packages`, and `checks`.

Project-wide contracts: dendritic pattern (`modules/` auto-registration, `/_`
exclusion, `flake.nixosModules`/`flake.homeManagerModules` as values),
`--impure` required for deploy (`hardwareFromMachine` reads
`/etc/nixos/hardware-configuration.nix`), dual-homed `nixConfig` caches
(`flake.nix` + `modules/system/core/nix-settings.nix` stay in sync; an input
whose packages upstream publishes to a cache MUST NOT follow `nixpkgs`), one
color source (`self.scheme` from `modules/features/scheme` for everything nix
renders and never a hardcoded hex; GTK, Qt, MangoWM, the terminal and the Pi
TUI are the documented exception and follow the Dux shell's wallpaper-derived
palette at runtime — the Pi TUI through `"theme": "system"`, which reads the
terminal's own colors), `nixfmt` (RFC style) formatting.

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

## User Preferences

- **Browser tool priority (global):** `agent-browser` (and `pi-web-access`
  browser) is the first port of call for any web/browser automation.
  `computer-use` (`@amaster.ai/pi-computer-use` / Cua Driver) is fallback only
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
    - `modules/features/computer-use/` — wlroots capture/injection tools,
      patched `cua-driver`, AT-SPI2 a11y bus →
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
    - `modules/features/hoard/` — pinned rleeon/hoard game-save CLI, GUI AppImage
      (`hoard-desktop`) and its `hoard.service` user daemon, NIXPC only, no
      overlay or upstream self-install/upgrade → `modules/features/hoard/AGENTS.md`
    - `modules/features/noctalia/` — Noctalia shell, the `cernoh/terminal`
      plugin, `ghostty-term` helper → `modules/features/noctalia/AGENTS.md`
    - `modules/features/nix-crab/` — NIXPC-only Steam stack: upstream
      `DarkReaperBoy/steamlauncher`'s one `programs.nix-crab.*` module (SLSsteam
      through `LD_AUDIT`), nix-crab as the sole owner of `programs.steam`, and
      every config-owning option left off (see the `nix-crab` bullet in
      `modules/features/AGENTS.md`)
    - `modules/features/omp/` — Oh My Pi overlay, HM wrapping, managed-skills,
      agent definitions, plugins, `~/.omp` → `modules/features/omp/AGENTS.md`
    - `modules/features/opencode/` — OpenCode config tree, Clef Guard on
      `clef-flash` over all destructive actions → `modules/features/opencode/AGENTS.md`
    - `modules/features/openwiki/` — standalone OpenWiki CLI on PATH from the
      pinned npm tarball (vendored lockfile, dependency FOD); the Pi
      extension stays in `pi-coding-agent` at the same version →
      `modules/features/openwiki/AGENTS.md`
    - `modules/features/pi-coding-agent/` — the `headroom-proxy` user unit on
      loopback 8788 (uv-tool interpreter repair), Pi extension set pins, the
      PATH `pi` shim, the pre-installed CodeGraph runtime Tersio would
      otherwise download, tracked runtime state under `~/.pi/agent`,
      `npm/patches/` re-apply hook →
      `modules/features/pi-coding-agent/AGENTS.md` (config tree:
      `home/agent/AGENTS.md`)
    - `modules/features/pi-bolt/` — Pi-Bolt release pin, the Bun ELF patch rules
      (interpreter yes, rpath never), version skew against
      `pkgs.pi-coding-agent` → `modules/features/pi-bolt/AGENTS.md`
    - `modules/features/wayfinder-dashboard/` — mobile Wayfinder queue, project
      spaces, Herdr/Pi launches, per-ticket terminal →
      `modules/features/wayfinder-dashboard/AGENTS.md`
    - `modules/features/wfhelper/` — pinned Warframe companion AppImage,
      `appimageTools.extract` + `wrapAppImage` packaging, and the host-wide
      ptrace sysctl its in-game features need →
      `modules/features/wfhelper/AGENTS.md`
  - `modules/hosts/` — host presets (`NIXPC` x86_64, `ASAHI` aarch64,
    `hardwareFromMachine` gate) → `modules/hosts/AGENTS.md`
  - `modules/system/` — cross-host system modules (core, home-manager, network,
    audio, drivers, …) → `modules/system/AGENTS.md`
    - `modules/system/hardware-profiles/` — the nixos-hardware registry and its
      per-host coverage matrix (why each upstream profile is applied or
      rejected) → `modules/system/hardware-profiles/AGENTS.md`
- `.github/` — CI, STE prose lint, workflows, templates → `.github/AGENTS.md`

> Nearest AGENTS.md controls local detail; parent docs supply repo-wide rules.
> Walk root → target, reading every AGENTS.md on the path.

<!-- OPENWIKI:START -->

## OpenWiki

This repository has a generated `openwiki/` evidence index. It is optional just-in-time context, not required startup reading.

- Do not enumerate, preload, or search wikis at task start. Use retrieval when the user asks for it, when unfamiliar architecture or dependency behavior materially affects the task, or when source inspection leaves an important uncertainty. Stop once the question is grounded.
- When those conditions apply and OpenWiki retrieval tools are available, use `openwiki_search` for just-in-time context and `openwiki_read` for the relevant complete sections. If search returns `workspace_required`, ask which listed workspace to use and retry with its ID.
- Use `openwiki_list_workspaces` or `openwiki_list_wikis` when workspace membership itself needs to be discovered.
- If the retrieval tools are unavailable, read `openwiki/quickstart.md` and follow its links to the relevant pages.
- Treat source code and tests as authoritative. A brief's unknowns and review items are verification gaps, not automatic requirements.
- Prefer the narrowest quiet validation that proves the changed behavior. Preserve complete failure output.

Use the repository's documented maintenance process to refresh generated pages after source changes. Check its configuration and completed runs before relying on automatic updates. Do not hand-edit generated OpenWiki pages unless explicitly asked; prefer updating source code/docs and letting OpenWiki regenerate.

<!-- OPENWIKI:END -->

The block above is OpenWiki-managed. OpenWiki rewrites only the text inside its
own `OPENWIKI:START` / `OPENWIKI:END` marker comments, so every DOX edit stays
outside that region and the two systems never fight over the same lines.
`openwiki/` is generated output — pages, `.claims/` sidecars, `.run.json`,
`.last-update.json` — and is never hand-edited. `.openwikiignore` at the repo
root is the generation read boundary: this checkout doubles as `~/.pi/agent`, so
it excludes provider credentials, session transcripts, caches and the vendored
`node_modules` tree. Regeneration runs in Pi host mode through the `openwiki`
package's lifecycle tools; retrieval is available in pi or OpenCode sessions
(OpenCode via the MCP server + skill in `features/opencode`, consuming the CLI
by name); the pin, the native-dependency gotcha and the ignore matcher's
anchoring rule are in
`modules/features/pi-coding-agent/home/agent/AGENTS.md`. The GitHub Pages
workflow (`.github/workflows/openwiki-pages.yml`) regenerates the visualizer
from `openwiki/` in CI and publishes it at `/openwiki-visualizer/`, so no
export is committed.
