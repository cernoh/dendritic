# lane — copy-on-write worktrees

## Purpose

Dendritic integration for [lukeed/lane](https://github.com/lukeed/lane):
copy-on-write Git worktrees under `.lane/trees/<name>/` that reflink-clone
ignored build caches (`target/`, `node_modules/`, `.env`, …) instead of
leaving them behind, plus durable per-anchor notes in `.lane/memory/`.
Ships the pinned prebuilt binary (`packages.lane` / `apps.lane`) and the
home-manager module that puts it on the user profile. Imported by
`features/opencode` (which registers the OpenCode plugin-lane strategy)
and packaged again by `features/fish` for its startup shellenv hook —
importing `homeManagerModules.opencode` is enough to enable both halves.

## Ownership

- `default.nix` — `flake.homeManagerModules.lane`, per-system
  `packages.lane` / `apps.lane`
- `_lane.pkg.nix` — prebuilt release tarball, strictly pinned
  (`fetchurl` + per-system SRI hash), install check asserting the version

## Local Contracts

- **Prebuilt pinned tarball, not a source build, and no patchelf.** The
  Linux assets are musl-static (v0.2.0 x86_64 `ldd` → "statically
  linked"), so there is no NixOS interpreter to rewrite — unlike
  `features/funes`, do not add a patchelf `preFixup`. Upstream ships the
  tarballs as its supported channel; a Cargo source build would need
  Rust 1.85+ and a Cargo.lock FOD to re-derive the same binary. Currency
  is a pin bump (header of `_lane.pkg.nix`), never an activation fetch.
- **The install check is load-bearing.** It asserts
  `lane --version` reports `lane <pinnedVersion>`, catching a wrong or
  truncated asset at build time (skipped only when cross-compiling,
  where `canExecute` is false). Keep `pinnedVersion` and the assertion's
  expectation in agreement — they read the same binding, so a
  half-finished bump fails loudly.
- **Work happens in lanes; trees never enter git.** Lane worktrees live
  under `.lane/trees/` and are excluded two ways lane maintains itself:
  `.lane/trees/` in `.git/info/exclude` (written by the first
  `lane new`) and a local `.lane/trees/.gitignore` (`*`). Never commit a
  tree, never hand-edit `.lane/` or the root AGENTS.md `lane:protocol`
  block — landing (`lane merge`, or `lane push` + `lane prune`) manages
  both. Carry primary-checkout edits with `lane new --dirty`; that is
  how this feature itself was bootstrapped (the carried bundle rode in
  dirty, was committed in the lane, and landed by merge).
- **Reflink is the point, and this repo has it.** The checkout is on
  btrfs (`/home`); the bootstrap lane cloned 170,773 files / 6,262.8 MiB
  as "shared, 0 copied". On a filesystem without reflinks lane still
  works but skips ignored caches — savings disappear, correctness does
  not. Never replace lane with `git worktree add` to "save a step": that
  loses the ignored caches and the identity stamp the OpenCode plugin
  filters on.
- **The tracked skeleton is intentional.** `lane init` created
  `.lane/.gitkeep` and appended the `lane:protocol` block to the root
  `AGENTS.md` (after the Documentation section; DOX index entries go
  above that block). `.lane/memory/` and `.lane/attic/` are created on
  demand by `lane note …` and are committed when notes land. The fuller
  skill the protocol mentions (`.agents/skills/lane/SKILL.md`) is
  optional: `lane install skill` is a user-run step, never activation.
- **Bare `lane` on PATH is the contract with OpenCode and fish.** The
  plugin-lane strategy invokes `lane` by name (it rejects relative
  paths), resolved from the OpenCode server's PATH — which includes the
  HM profile (`~/.nix-profile/bin`, verified in the running service's
  environ) once this feature lands via a switch. Interactive fish puts
  `~/.local/bin` first, so a stray upstream-installer copy at
  `~/.local/bin/lane` would shadow the pinned Nix binary in terminals
  while the server uses the profile. Keep exactly one lane: the Nix
  one. (The session bootstrap copy under `/tmp/opencode/` is on no
  PATH and is not a substitute.)
- **Bump lane and plugin-lane together.** The pin in
  `features/opencode/home/opencode.json` (full git commit of
  anomalyco/opencode-plugin-lane) was tested against lane 0.2.0: the
  plugin's bun suite (13 integration tests, real CLI via `LANE_BIN`)
  passes, and 0.2.0 accepts the plugin's exact arg surface
  (`new --base <ref> [--dirty] -- <name>`, `ls --json` rows with
  `path`/`branch`, `rm [--force] -- <branch>`, refusal text
  ``kept lane <branch>: `` mapped to `forceRequired`). A lane bump that
  changes any of those is a plugin-compatibility change, not a binary
  swap — re-run the suite before committing the pair.

## Work Guidance

- Day to day: `lane new <name> [--dirty]`, work in `.lane/trees/<name>/`,
  `lane check` (note audit), `lane merge` (rebase + land + remove), or
  `lane push` where trunk is protected, then `lane prune` after it
  lands. In fish the shellenv wrapper cds you in on `new`/`enter` and
  back out on `merge`.
- Never run the upstream installer (`curl https://lane.lukeed.com | sh`)
  on this host — it writes the unpinned binary to `~/.local/bin`, where
  it shadows this package (see the bare-`lane` contract above). Bump the
  pin here instead.
- Do not run `lane init` in subdirectories or inside a lane expecting
  per-lane state: it resolves the primary checkout and writes there.

## Verification

```sh
nix-instantiate --parse modules/features/lane/default.nix
nix-instantiate --parse modules/features/lane/_lane.pkg.nix
nix build --no-link --print-out-paths .#packages.x86_64-linux.lane
<out>/bin/lane --version   # lane 0.2.0
nix eval --impure --json .#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.packages \
  --apply 'ps: builtins.filter (p: (p.pname or p.name or "") == "lane") ps'
# same for ASAHI, with users.da — its aarch64 derivation must eval
# (install check is canExecute-gated, so a cross eval is not a cross run)
```

A green build proves the pinned asset for this arch fetches, installs,
and execs; the eval proves the binary is in both hosts' HM closures. It
does not prove the OpenCode strategy fires — that proof (plugin loaded,
worktree created under `.lane/trees/` with shared caches) lives in
`features/opencode/AGENTS.md` Verification. Plugin compatibility proof:

```sh
git clone https://github.com/anomalyco/opencode-plugin-lane /tmp/plugin-lane
cd /tmp/plugin-lane && git checkout <pinned commit from opencode.json>
nix shell nixpkgs#bun --command bash -c 'bun install --frozen-lockfile && LANE_BIN=<built lane> bun test'
# 13 pass, 0 fail at lane 0.2.0 (2026-12-09)
```

## Child DOX Index

None.
