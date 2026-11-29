---
type: testing
title: Subsystem probes
description: The checks that catch a component which evaluates cleanly and is still broken at runtime — the CodeGraph SDK smoke, funes' scanner-flag pair through the shim, the headroom interpreter-repair drill, the herdr extension self-checks, the pi shim's --self-check, and the Wayfinder app's own test tasks.
tags: [nix, testing, probes, installCheck, self-check, pi, herdr]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-6fa04b5857d0cc7aa1737d6a
    resource: repo://modules/features/funes/_funes.pkg.nix
  - id: openwiki-source-42b320499e75dd7d9f7c3ec4
    resource: repo://modules/features/funes/default.nix
  - id: openwiki-source-27d8acba3f27b378630d1a41
    resource: repo://modules/features/pi-bolt/_pi-bolt.pkg.nix
  - id: openwiki-source-c47fe92d6736e227d6c64641
    resource: repo://modules/features/pi-coding-agent/_codegraph-bundle.pkg.nix
  - id: openwiki-source-6d9ae4329a0b7b1527348237
    resource: repo://modules/features/pi-coding-agent/_codegraph-smoke.cjs
  - id: openwiki-source-501e0f41abbac5f5dc63f6be
    resource: repo://modules/features/pi-coding-agent/_headroom-proxy.nix
  - id: openwiki-source-a8254c5d1ac13fd125f22cd9
    resource: repo://modules/features/pi-coding-agent/home/agent/bin/pi
  - id: openwiki-source-d50de987ad858ffbe0fe0eac
    resource: repo://modules/features/pi-coding-agent/home/agent/extensions/herdr-pi-bolt-state.check.mjs
  - id: openwiki-source-1298887034ebaa4d77450d67
    resource: repo://modules/features/pi-coding-agent/home/agent/extensions/herdr-title-sync.check.mjs
  - id: openwiki-source-9492376cccf4b6fa52de5f32
    resource: repo://modules/features/pi-coding-agent/home/agent/extensions/html-artifacts-channel.check.mjs
  - id: openwiki-source-aea16db9b873ef3d2aecf132
    resource: repo://modules/features/pi-coding-agent/home/agent/npm/package.json
  - id: openwiki-source-f42031e039ba53f16803090a
    resource: repo://modules/features/wayfinder-dashboard/AGENTS.md
  - id: openwiki-source-4f04762924e085ea72595819
    resource: repo://modules/features/wayfinder-dashboard/app/deno.json
  - id: openwiki-source-2dd0172ce81dd627329cf074
    resource: repo://modules/features/wayfinder-dashboard/app/server.ts
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Subsystem probes

The verification ladder in `/openwiki/testing/verification-ladder.md` proves a
configuration *evaluates*. It cannot prove a prebuilt binary executes, a wrapper
resolves its interpreter, or an extension sends the right bytes. Those need a
probe, and each probe below exists because a real failure shipped past an eval.

Every command here is runnable in this repository.

## Build-time probes: `installCheckPhase`

These run as part of `nix build`, so a wrong artefact fails the build rather than
a session.

### The CodeGraph bundle runs Tersio's own SDK smoke

```sh
nix build --impure --no-link --print-out-paths --expr 'let f =
  builtins.getFlake ("git+file://" + toString ./.); p =
  f.inputs.nixpkgs.legacyPackages.${builtins.currentSystem}; in p.callPackage
  (./. + "/modules/features/pi-coding-agent/_codegraph-bundle.pkg.nix") { }'
```

`installCheckPhase` prints `codegraph bundle node: <version>` and then runs
`$out/node --liftoff-only _codegraph-smoke.cjs $out/lib/dist/index.js <tmpdir>`.
The smoke file is a reproduction of Tersio's own `verifyBundle`
(`extensions/codegraph/install.ts`), deliberately not narrowed: it calls
`indexAll()`, which exercises the native kernel addon
(`lib/kernel/codegraph-kernel.node`) and its SQLite write path — exactly what a
broken `patchelf` rewrite or a moved store path breaks.

A stub-ld interpreter, a garbled rpath and a kernel addon `dlopen` cannot satisfy
all look fine until something is executed. This is the one gate that matters for
that bundle.

The `git+file://` in the expression is not cosmetic: a plain path makes Nix copy
the whole checkout and choke on `pi-sessions/messaging/broker.sock`.

Follow with the link check, which proves the store path landed where Tersio looks:

```sh
nix eval --impure --raw '.#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.file."​.tersio/codegraph/bundles/linux-x64-1.6.5".source'
```

It must be that same bundle store path, and the directory name must be Tersio's
`<target>-<version>` form or the copy is invisible and the download path returns.

### funes and pi-bolt assert their own version

Both derivations set `doInstallCheck = true` and run the binary:

```sh
nix build --no-link --print-out-paths .#packages.x86_64-linux.funes
nix build --no-link .#pi-bolt
```

`funes --version` must print `funes <pinnedVersion>`. `pi-bolt --version` must
name `Pi-Bolt <pinnedVersion>`, and `ldd` on
`lib/pi-bolt/native/linux/prebuilds/<dir>/linux-platform-x11.node` must resolve
`libxcb` — the one ELF that carries an rpath. A wrong asset, a bad interpreter
rewrite, or a missing library all parse fine and die on first exec.

## The funes scanner-flag pair

The failure is a Nix packaging collision, not a secret in the sessions: funes
passes `--no-update` and nixpkgs' `trufflehog` wrapper injects its own, which
kingpin rejects as a repeated flag, so **every** scan-gated operation dies —
`funes index` as much as `funes push`.

The fast regression needs no session data. Through the shim it must exit 0; without
the shim it must exit 1:

```sh
trufflehog filesystem <dir> --json --no-verification --no-update --fail \
  --fail-on-scan-errors --results=verified,unknown,unverified
```

The proof that the shim is actually wired:

```sh
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.environment.variables.FUNES_TRUFFLEHOG
```

must end in `-trufflehog-funes/bin/trufflehog-funes`, not `pkgs.trufflehog`. Then
the whole gate through funes' own argv:

```sh
FUNES_TRUFFLEHOG=$(nix eval --impure --raw \
  .#nixosConfigurations.NIXPC.config.environment.variables.FUNES_TRUFFLEHOG) \
  funes index
```

It must get past `scanning N chunk(s) for secrets` and finish. The failure it
replaces is the pair `trufflehog exited abnormally (Some(1))` plus
`flag 'no-update' cannot be repeated`.

## The headroom interpreter-repair drill

`/readyz` answers only when the proxy is genuinely up:

```sh
curl -fsS http://127.0.0.1:8788/readyz
curl -fsS http://127.0.0.1:8788/stats     # api_requests must be climbing
systemctl --user is-active headroom-proxy
journalctl --user -u headroom-proxy       # read this before touching models.json
```

`/readyz` failing is not a model problem: `models.json` routes `opencode-go` at
8788, so a missing proxy makes every `pi` and `pi-bolt` request fail with
`Connection error.` / "connection refused".

**The GC drill** is what proves the repair, rather than merely observing it.
Repoint the venv interpreter at a nonexistent store path — or roll back to a
generation with a different interpreter — then restart the unit:

```sh
systemctl --user restart headroom-proxy
curl -fsS http://127.0.0.1:8788/readyz
```

`ExecStartPre` must restore `~/.local/share/uv/tools/headroom-ai/bin/python{,3,3.13}`
to the flake's `python313` and rewrite `pyvenv.cfg` / `uv-receipt.toml`. If the
unit flaps instead, read the journal: an `ExecStartPre` exit 127 means `gnugrep` or
`gnused` is missing from the unit's `PATH`, not that the repair logic is wrong.

The build-side check, which proves the unit file and the repair script exist:

```sh
nix build --impure --no-link '.#nixosConfigurations.NIXPC.config.home-manager.users.<user>.home.activationPackage'
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.<user>.systemd.user.services.headroom-proxy'
```

The unit file must name `ExecStartPre=…-headroom-repair-venv`, and the evaluated
service must show `Restart = "always"`, `StartLimitIntervalSec = 0`, and **no**
`HEADROOM_BACKEND`.

## Extension self-checks

Three extensions ship a `.check.mjs` that drives the extension against a stub and
asserts its output, so the check needs no pi session and no live service:

```sh
node ~/.pi/agent/extensions/herdr-pi-bolt-state.check.mjs
node ~/.pi/agent/extensions/herdr-title-sync.check.mjs
node ~/.pi/agent/extensions/html-artifacts-channel.check.mjs
```

Each prints `… : ok` and exits nonzero on the first failed assertion.

- `herdr-pi-bolt-state.check.mjs` stands up a fake herdr API socket and asserts
  the exact bytes the extension would send: `agent` is `pi`, `source` is
  `herdr:pi`, `pane_id` is echoed, `resume_argv` is
  `["pi-bolt","--session",<path>]`, the state machine moves `idle → blocked →
  working → idle` (an open prompt blocks the pane, a new turn clears a stale
  prompt), `seq` increases with every report, and quitting releases the pane.
- `herdr-title-sync.check.mjs` stubs the pi package import and asserts the pure
  title helpers.
- `html-artifacts-channel.check.mjs` stubs the `ExtensionAPI`, fires
  `before_agent_start`, and asserts the injected section lands and is stable
  across runs (no transcript churn).

The live counterpart of the first one, inside a herdr pane:

```sh
herdr agent list        # the Pi-Bolt pane shows agent `pi`, screen detection skipped
herdr pane get <pane>   # carries an agent_session from herdr:pi
```

and `~/.config/herdr/session.json` keeps the matching
`agent_resume.argv` (`pi-bolt --session …`).

## The `pi` shim's own self-check

```sh
~/.pi/agent/bin/pi --self-check
```

It prints the resolved shim, real `pi`, `pi-bolt` and `command -v pi`, then
exercises every branch in a temporary directory and **exits 1** on any of four
conditions: a `PI_HERDR_SESSION` child did not resolve to Pi-Bolt, an opted-in
`PI_HERDR_PI_BOLT=1` pane did not, a `cow-*` worktree under `*/.wt/*` did not, or
`cow-` routing leaked into an ordinary pane. It is the only check that covers the
routing without spawning a real fleet.

The consequence of a missing shim is silent: if `~/.local/bin/pi` disappears,
herdr children revert to plain `pi` and simply lose their compiled-in tooling. This
check is what makes that visible.

## `patch:check` after every install

```sh
cd modules/features/pi-coding-agent/home/agent/npm
npm run patch:check
```

It exits nonzero when any of the four local patches
(`pi-lazy-skill-tool`, `pi-vision-tool`, `pi-auto-router`, `tersio`) is missing.
Run it after **any** `npm install`: a dependency-adding run has been observed to
finish without the root `postinstall`, leaving every patch unapplied — and
`pi-auto-router`'s script skips with a printed reason on the git flavour rather
than failing, so read the output rather than the exit code alone for that one.

The CodeGraph worker entries are part of this check: without the compiled
`worker.js` preference, every CodeGraph call is `CodeGraph worker exited (1)` with
no message, because Tersio forks the worker with stdio `ignore`.

## The Wayfinder app's own test tasks

```sh
cd modules/features/wayfinder-dashboard/app
deno fmt --check && deno task check && deno task test
```

`deno task test` runs `server.ts --self-test`, which feeds in four synthetic issues
(one ready, one claimed, one blocked, one closed) and asserts the frontier
reduction, then checks `slug`, `validRepo` and a `validKey` allow/deny pair. It
prints `wayfinder-dashboard self-test passed` and throws on the first failure.
The rest of that app's verification is browser QA rather than a unit test,
because the failures it catches are layout and routing failures:

- at 390 × 844 assert `document.documentElement.scrollWidth === innerWidth`;
- in the terminal view assert `scrollHeight === innerHeight`, that Send's bottom
  edge is inside the viewport, and that the title is more than a few characters;
- re-run at 412 × 915 (Pixel 9) and 412 × 575 (an open soft keyboard); no
  interactive control may measure under 42 px tall;
- `curl -s localhost:8787/api/pi/commands | jq length` must return about 25, not
  6 — six means the docs parse fell back and `pi` is off the server's `PATH`.

## Reading a failure

A probe failure is a statement about a specific mechanism, so read it as one rather
than retrying:

| Signal | What it means |
| --- | --- |
| `builder failed due to signal 11` at the top of `fixupPhase` | a `preFixup` body calling `runHook preFixup` — stack overflow, not a segfaulting patchelf |
| `installCheckPhase` version mismatch | wrong asset, bad interpreter rewrite, or unresolvable loader |
| `flag 'no-update' cannot be repeated` | the `trufflehog-funes` shim is missing or `$FUNES_TRUFFLEHOG` is unset |
| `ExecStartPre` exit 127 | `gnugrep`/`gnused` missing from the headroom unit's `PATH` |
| `/readyz` refuses | nothing listening on 8788 — `models.json` will report `Connection error.` for every request |
| `file '…broker.sock' has an unsupported type` | a live broker socket in the tree; evaluate with `git+file://` |
