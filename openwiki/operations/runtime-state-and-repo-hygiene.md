---
type: operations
title: Runtime state and repository hygiene
description: Because ~/.pi and ~/.pi/agent are out-of-store symlinks into this checkout, agent runtime state writes into a git-owned tree — the nested .gitignore rules that keep it out of commits, why a live broker.sock breaks every nix eval, how to resolve conflicts on generated caches, and which files are credentials that are never read.
tags: [git, gitignore, nix, runtime-state, credentials, pi]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-ea70eb6c045047448e446296
    resource: repo://.gitignore
  - id: openwiki-source-e119253b3c3737247dc63f2a
    resource: repo://.openwikiignore
  - id: openwiki-source-66fddfc67d5023d3126ccea7
    resource: repo://modules/features/fish/default.nix
  - id: openwiki-source-e9b3a22721155a8c51dc9b9e
    resource: repo://modules/features/omp/default.nix
  - id: openwiki-source-52a11cc189a6e3225571c65b
    resource: repo://modules/features/pi-coding-agent/default.nix
  - id: openwiki-source-b7565230ee09d4b3bac1d5c7
    resource: repo://modules/features/pi-coding-agent/home/agent/.gitignore
  - id: openwiki-source-496a3940940313772eb9d2f1
    resource: repo://modules/features/pi-coding-agent/home/agent/AGENTS.md
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Runtime state and repository hygiene

Several config trees in this flake are **out-of-store symlinks** back into the
checkout, so an edit is live without a rebuild. The cost is that the programs
reading them write their runtime state into a git-owned directory.

| Symlink | Target in the checkout |
| --- | --- |
| `~/.pi` | `modules/features/pi-coding-agent/home` |
| `~/.pi/agent` | `modules/features/pi-coding-agent/home/agent` |
| `~/.config/fish` (parts) | `modules/features/fish/home/.config/fish` |
| `~/.config/niri/config.kdl` | `modules/features/niri/` |
| agent trees | `modules/features/omp/home` |

Everything below follows from that one fact.

## The `.gitignore` files are the single list of runtime paths

There is no other register of what is runtime state. Three files do the work:

- `.gitignore` at the repo root — `__pycache__/`, `.planning/`, `/.worktrees/`,
  `*.core`, `node_modules/`, and an unanchored `.pi/` so that a feature's own
  `.pi/` (background-task logs, captured output) is covered at every level. It
  also names the pi-specific generated state explicitly: the
  `pi-sessions/index.sqlite` index and its `.lock.sqlite`, `cache/`, and
  `toolcall-audit.jsonl`. The SQLite index is called out because committing a
  25 MB binary once put a binary diff into unrelated commits.
- `modules/features/pi-coding-agent/home/agent/.gitignore` — the `~/.pi/agent`
  tree's own list.
- `modules/features/pi-coding-agent/home/.gitignore` — `tasks/`, the
  background-task job json and its captured output.

Two entries in the agent tree's list are easy to delete by accident:

**`extensions/auto-router.routes.json` is configuration** and must stay tracked.
The router's `decisions`, `events`, `stats`, `latency` and `ratings` files are
runtime state and are ignored **individually** rather than with a wildcard —
never replace them with a pattern that swallows the routes file.

**`themes/` is generated, not authored.** `home.activation.piTheme` writes
`themes/sepia.json` on every switch from `self.scheme.pi`, and pi-slate keeps its
own fallback copies beside it.

Two patterns encode a past mistake each:

- `*.log*`, not `*.log` — a rotated log is `…​.log.1`, which `*.log` never
  matched, so a 67k-line log was tracked. `*.pid` covers `broker.pid`.
- `*.bak`, because backup copies of the relay state file carry the same live
  tokens; one such `.bak` was nearly committed through a squash-merge.

## Why a live `broker.sock` breaks the flake

`pi-sessions/messaging/` is ephemeral IPC — `broker.sock`, `broker.pid`,
`broker.log`, all recreated by the running session. It is ignored for a Nix
reason, not a secrecy reason: **a flake source copy is a git tree copy, and that
copy cannot hash a unix socket.** While the messaging broker is running, every
`nix eval .#…`, `nix flake check` and `nixos-rebuild` on this checkout fails with

```
error: file '…/pi-sessions/messaging/broker.sock' has an unsupported type
```

Two practical consequences:

- `builtins.getFlake "<repo>"` on the working directory fails for the same
  reason. Use `git+file:///home/davr/.config/dendritic`, which copies tracked
  files only, for any check that needs to evaluate the flake from outside a
  normal `nix` invocation.
- A live socket is not a correctness problem for the running system — only for an
  evaluation of the checkout. Stop the broker (or evaluate with the
  `git+file://` form) rather than deleting the socket under a live session.

## A flake source copy carries tracked files only

The same mechanism has a second face: a brand-new file that has not been
`git add`ed does not exist as far as the flake is concerned. The symptoms are
already documented per feature — `attribute '<name>' missing` for a new module,
`undefined variable` for an untracked package file, and a failed build for a
missing `_codegraph-smoke.cjs` or a missing `bin/pi` shim. `git add -N` is enough
to make the file visible.

One shim is a **store copy** rather than an out-of-store link precisely because a
forgotten `git add` should fail the build instead of dangling: `~/.local/bin/pi`
(`home.file.".local/bin/pi".source = ./home/agent/bin/pi`). A dangling `pi` would
break the prompt itself.

## Resolving merges in this runtime state

Pi rewrites several of these files on nearly every session, so a pull conflicts on
them constantly. **Resolve by content, never by "ours" or "theirs" as a side.**

| File | Rule |
| --- | --- |
| `agent/commandcode-models.json`, `agent/pi-freeflow-opencode-version.json`, `agent/pi-freeflow-update.json`, `home/cc-my-pi-update-check.json` | generated caches — a `checkedAt` stamp plus a provider catalog. The newer `checkedAt` wins (read the stamp, not the branch label), and a catalog is **never hand-merged**: a union resurrects models the provider has dropped, which fails at call time rather than eval time. Re-check the resolved file is valid JSON; a broken cache hides models silently. |
| `home/settings.json` | cc-my-pi's preferences. Its first load on a config directory without one copies back exactly `{"ccMyPiSetupDone": true}` — a strict subset of a real file, so keep the superset or the live TUI silently loses every rendering setting. |
| `home/tasks/**` | background-task scratch, ignored by `home/.gitignore`. A task pair in a merge diff is upstream noise and never gets committed back. |

## Credentials: ignored, never read, never described

Two files under `~/.pi/agent` are credentials and must stay in `.gitignore`:

- `auth.json` — pi provider credentials.
- `pi-freeflow-relay-state.json` — `relays[].auth` is a 256-bit token the
  `pi-freeflow` provider presents to its deployed Cloudflare worker. It is
  written the moment a relay is added and rotates only when the relay is
  re-added, so a commit leaks a working credential for the relay's whole life.
  `*.bak` is ignored for the same reason.

`mcp-auth.json`, `.env`/`.env.*` and `pi-decision-eye/auth.json` (plus the retired
`pi-jev-eye/` directory, kept only as the pre-migration copy of that credential)
are in the same class.

None of these is ever read into a prompt, a commit, or an artifact.

**A credential written here is not evidence it was ever exposed.** Before
rotating, prove reachability:

```sh
git log --all -S<token> --oneline
git grep <token>
```

An untracked file that was never staged needs a `.gitignore` rule, not a
rotation. That is exactly what happened to
`pi-freeflow-relay-state.json`: found untracked and unignored on 2026-10-08, and
the token had never been committed.

## The generation read boundary

`.openwikiignore` at the repo root is a separate boundary for wiki generation, not
a substitute for `.gitignore`. It excludes the credential files, the vendored
`node_modules` tree, session transcripts and caches, and build outputs
(`/result`, `result-*`, `*.core`), so a generated page cannot cite them.

Its matcher is gitignore-*like* rather than gitignore: a pattern containing a
slash is anchored to the repository root, so a nested tree must be written
`**/home/agent/sessions/`, not `home/agent/sessions/`. A slash-free pattern
(`*.core`, `result-*`) matches at any depth, and matching is case-insensitive on
purpose.

## What a build output looks like here

`result` and `result-*` at the repo root are Nix build symlinks — ignored, never
committed. `*.core` covers the crash dumps a Nix evaluation can leave behind
(a large `qemu_nixd-attrset-eval` core file has appeared at the root). Both are
also in `.openwikiignore`, so neither can be cited by a generated page.
