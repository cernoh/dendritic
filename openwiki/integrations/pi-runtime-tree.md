---
type: integration
title: The Pi runtime tree
description: modules/features/pi-coding-agent/home/agent is symlinked to ~/.pi/agent, so this checkout IS pi's configuration — the installed extension set and its version floor, the npm/patches postinstall re-apply hooks, the pre-patched CodeGraph runtime, the PATH pi shim, and the theme activation that survives as an override.
tags: [nix, pi, pi-coding-agent, tersio, codegraph, extensions]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-c47fe92d6736e227d6c64641
    resource: repo://modules/features/pi-coding-agent/_codegraph-bundle.pkg.nix
  - id: openwiki-source-82d50c260d78322175acaf9a
    resource: repo://modules/features/pi-coding-agent/AGENTS.md
  - id: openwiki-source-52a11cc189a6e3225571c65b
    resource: repo://modules/features/pi-coding-agent/default.nix
  - id: openwiki-source-496a3940940313772eb9d2f1
    resource: repo://modules/features/pi-coding-agent/home/agent/AGENTS.md
  - id: openwiki-source-a8254c5d1ac13fd125f22cd9
    resource: repo://modules/features/pi-coding-agent/home/agent/bin/pi
  - id: openwiki-source-aea16db9b873ef3d2aecf132
    resource: repo://modules/features/pi-coding-agent/home/agent/npm/package.json
  - id: openwiki-source-15769164251c5144cc25aa86
    resource: repo://modules/features/pi-coding-agent/home/agent/settings.json
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# The Pi runtime tree

`features/pi-coding-agent` installs `pkgs.pi-coding-agent` as `pi` and — more
importantly — keeps its whole configuration tree inside this repository. The
symlink is declared in `default.nix`:

```nix
home.file.".pi".source =
  config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/.config/dendritic/modules/features/pi-coding-agent/home";
```

So `~/.pi/agent` is this checkout. Edits are live without a rebuild; the price is
that every runtime file an extension writes lands in a git-owned directory, which
is why the tree carries its own nested `.gitignore` (see
`/openwiki/operations/runtime-state-and-repo-hygiene.md`).

The module is a **NixOS** module. `flake.homeManagerModules.pi-coding-agent` is
exported and imported nowhere; the module reaches this user's Home Manager config
through `home-manager.users.<name>`. A NixOS module's `lib` has no `hm`, so the
activation dag comes from `inputs.home-manager.lib.hm.dag`.

## The extension set and its version floor

`pkgs.pi-coding-agent` is the runtime and its version — not the packages' declared
peer ranges — decides what an extension may use. `pi-bolt` bundles an older pi
over the same tree, so **the older version is the floor** for anything that must
work in both, and `npm/package.json` holds the install set with ranges.

`npm/package.json` is the install manifest (its `postinstall` and `patch:check`
scripts are what re-apply the local patches below). Install or update from this
directory, never with `pi update --extensions`: that calls npm with
`--prefix ~/.pi/agent/npm`, and npm resolves that symlinked path one level deeper
on every run, growing duplicate `../../../.config/dendritic/…` package-lock keys.
What must also never happen is a bare `pi install npm:<pkg>`, which writes an
unversioned entry into `settings.json` and silently un-pins the package.

The set is broad and each entry earns its place, but three patterns matter for
reading it:

- **Replacements carry state with them.** `pi-slate` replaced
  `@bismawy/pi-arnative` along with that extension's `arnative/` state directory;
  `@bismawy/pi-decision-eye` replaced `@bismawy/pi-jev-eye`, which was
  **unpublished from npm**, so nothing can resolve the old range and the command
  is now `/decision` with an inline `/eye` trigger.
- **A bundle may forbid a standalone install.** `cc-my-pi` bundles `pi-tasks` and
  `pi-paster`, so a standalone `npm:@tintinweb/pi-tasks` must never be added. It
  is not in today's install set.
- **A package may need an extension filter.** `@krtclcdy/tersio` ships an
  OpenCode plugin at `extensions/server.ts`, and pi's conventional discovery loads
  every top-level `extensions/*.ts`, so a plain install aborts startup with
  "Extension does not export a valid factory function". `settings.json` therefore
  uses the object form with `extensions: ["!extensions/server.ts"]`.

`settings.json` also carries the model-facing configuration: `"theme": "system"`,
the `packages` list, the `npm` version ledger, and per-extension blocks such as
`herdrTitleSync`.

## npm/patches: four local fixes re-applied on every install

`node_modules` is untracked, so every `npm install` restores pristine packages and
would erase the local edits. `npm/package.json` wires four scripts as
`postinstall` and mirrors them as `patch:check`:

| Script | What it re-applies |
| --- | --- |
| `pi-lazy-skill-tool.mjs` | the pi-1.4 slash-command fixes in `index.ts` and `slash-command.ts` |
| `pi-vision-tool.mjs` | the `x-opencode-session` header and the `off → none` reasoning-effort mapping |
| `pi-auto-router.mjs` | the `exclude-target` policy rule the stock engine cannot express; **skips with a printed reason** when the checkout is the git flavour that has no `src/policy-engine.ts`, so it never breaks an install |
| `tersio.mjs` | the CodeGraph worker choice (compiled `worker.js`, never `worker.ts`) and the package-mode content check |

`npm run patch:check` exits nonzero when a patch is missing. Run it after **any**
`npm install`: a dependency-adding run has been observed to finish without the
root `postinstall`, leaving the patches unapplied. A missing upstream anchor warns
rather than silently half-patching, so read the failure instead of ignoring it.

## CodeGraph: provisioned and patched here, not downloaded

Tersio installs its CodeGraph add-on at runtime into
`~/.tersio/codegraph/bundles/`, and that install **cannot succeed on NixOS**:

- the package ships its own `node`, a plain glibc ELF whose interpreter is
  `/lib64/ld-linux-x86-64.so.2` — `stub-ld` here — and whose `libstdc++.so.6` is
  missing, so nothing execs;
- npm install, smoke check and `fs.rename` happen inside one function call, so
  there is no hook to patch between them.

The symptom is a warning on every session:
`Warning: CodeGraph installation failed: Command failed: …/node --liftoff-only …`.

`_codegraph-bundle.pkg.nix` provisions the same bundle instead: a pinned npm
tarball with `patchelf` applied to two ELFs.

| File | Rewrite |
| --- | --- |
| `node` | interpreter + rpath over glibc, `libstdc++`, `libgcc_s` |
| `lib/kernel/codegraph-kernel.node` | rpath only — a shared object has no interpreter, and `dlopen` resolution does not inherit the program's rpath, so it must supply `libgcc_s` itself |

`installCheckPhase` runs **Tersio's own SDK smoke** (`_codegraph-smoke.cjs`), so a
wrong tarball or a bad rewrite fails the build instead of a session. `default.nix`
then links the store path into the directory Tersio's `newestBundledLibrary` scan
reads:

```nix
home.file.".tersio/codegraph/bundles/${codegraphBundle.passthru.bundleDir}".source =
  codegraphBundle;
```

Three properties are load-bearing:

- It must be a **store path, not an out-of-store link**, because the `patchelf`
  rewrite only holds while the bundle is immutable.
- The directory name must stay `<target>-<version>` in npm's arch spelling
  (`linux-x64-1.6.5`), or the copy is invisible and the download path comes back.
- Tersio's own install path is deliberately left alone: it is unreachable while
  this bundle resolves, and it remains the honest fallback on a host without this
  module.

The worker is a separate fix with the same shape: Tersio forks
`extensions/codegraph/worker.ts`, and in a package install Node refuses to strip
types, so it expects `bun` on `PATH`. With no `bun` installed every CodeGraph call
was `CodeGraph worker exited (1)` with no message, because the fork's stdio is
`ignore`. `tersio.mjs` prefers the compiled `worker.js` the same package ships. Do
not "fix" this by installing bun.

## The `pi` shim: routing herdr panes to Pi-Bolt

herdr launches an agent of kind `pi` by typing the literal word `pi` into a pane's
shell, and the kind→executable table is hard-coded in the herdr binary. The only
interception point is PATH resolution inside that pane, so `home/agent/bin/pi` is a
shim and `default.nix` puts it first:

```nix
home.file.".local/bin/pi".source = ./home/agent/bin/pi;
```

That is a **store copy**, not another out-of-store link, and it is declared rather
than hand-made for two reasons: a dangling `~/.local/bin/pi` would break `pi`
outright, and a flake source copy carries tracked files only — so forgetting to
`git add` the shim fails the build instead of silently reverting children to plain
`pi`. Changing the shim therefore needs a switch.

The shim has one gate and four outcomes:

| Condition | Result |
| --- | --- |
| `PI_HERDR_PLAIN_PI` set | `exec` the real `/run/current-system/sw/bin/pi` |
| `PI_HERDR_SESSION` set (pi-herdr's own spawn) | `exec` `/run/current-system/sw/bin/pi-bolt` |
| `PI_HERDR_PI_BOLT=1` (hand-driven pane opt-in) | `exec` Pi-Bolt |
| `HERDR_PANE_ID` set and cwd is a `cow-*` directory under `*/.wt/*` or `*/worktrees/*` | `exec` Pi-Bolt — a pi-cowboy child |
| none of the above | `exec` the real pi, byte for byte |

Because it uses `exec`, `process.execPath`, `pi update`, `pi doctor` and every
self-locating code path see the real binary unchanged in the passthrough branch.

Children get Pi-Bolt for the reason Pi-Bolt exists: the compiled-in
`builtin:codemode`, `builtin:tool-search`, `builtin:mcp`, `builtin:usage` and
`builtin:llama.cpp`. The cowboy case exists because cowboy's own
`harness_type: "pi-bolt"` prepares the pane with a bash shell function, and herdr
panes run `$SHELL` — fish here — which rejects it, so the spawn dies with "the pi
launcher never landed".

`~/.pi/agent/bin/pi --self-check` prints the resolved paths and asserts each branch,
including that `cow-` routing does **not** leak into an ordinary pane.

## The theme activation, and why it survives

`home.activation.piTheme` writes `~/.pi/agent/themes/sepia.json` from
`self.scheme.pi` with `hmDag.entryAfter [ "writeBoundary" ]`, and chmods it `600`.
The file is regenerated on activation, `agent/themes/` is gitignored, and pi
hot-reloads the active theme on edit.

It is now the **override**, not the live theme: `settings.json` sets
`"theme": "system"`, so the TUI takes its palette from the terminal's own colours
— which are the Dux shell's matugen `dankcolors` output — and follows a wallpaper
change without a rebuild. Keep the activation anyway: `/theme sepia` is the only
way back to the nix palette, and that file is the only copy of it.

## What this feature does not own

The Headroom proxy on loopback 8788 is in `_headroom-proxy.nix` and the model
gateway routing in `models.json`; both are covered in
`/openwiki/operations/local-services-and-tailnet-publishing.md`. The herdr identity
workaround is covered in
`/openwiki/integrations/pi-bolt-and-herdr-identity.md`. This page owns the tree and
what makes it deployable.
