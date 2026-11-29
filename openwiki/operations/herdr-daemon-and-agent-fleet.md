---
type: operations
title: The herdr daemon and the agent fleet
description: herdr.service owns the multiplexer daemon with a declared PATH and a readiness gate, the two web bridges and the Wayfinder dashboard order after it and never spawn their own, and the PATH pi shim routes herdr-spawned children to Pi-Bolt because herdr's agent-kind table is compiled in.
tags: [nix, herdr, herdr-web, systemd, agents, pi-bolt]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-a4c5d9c1780ce7842ba79fc6
    resource: repo://modules/features/AGENTS.md
  - id: openwiki-source-85d3cdb9780c9d4d0c7f0dd2
    resource: repo://modules/features/herdr-web-ui/default.nix
  - id: openwiki-source-503dec22be5de40884ddca5f
    resource: repo://modules/features/herdr-web/default.nix
  - id: openwiki-source-0526cf4b4b9a88f494be2156
    resource: repo://modules/features/herdr/default.nix
  - id: openwiki-source-52a11cc189a6e3225571c65b
    resource: repo://modules/features/pi-coding-agent/default.nix
  - id: openwiki-source-496a3940940313772eb9d2f1
    resource: repo://modules/features/pi-coding-agent/home/agent/AGENTS.md
  - id: openwiki-source-a8254c5d1ac13fd125f22cd9
    resource: repo://modules/features/pi-coding-agent/home/agent/bin/pi
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# The herdr daemon and the agent fleet

herdr is a terminal-workspace multiplexer: one long-lived server per user,
exposed on `~/.config/herdr/herdr.sock`. Every client attaches to that one server
— the `herdr` TUI, both web bridges, the Wayfinder dashboard, and the agent panes
pi-cowboy spawns. Somebody has to own it, and "whoever attaches first" is the
wrong answer.

## `herdr.service` is the only thing that starts the daemon

`features/herdr` declares one `systemd.user.service`, `WantedBy =
default.target`, `Type = "simple"`, `ExecStart = ${herdr} server`. Its `PATH` is
declared, not inherited:

```
git  curl  coreutils
```

`git` is load-bearing. herdr's worktree runtime shells out for every worktree
operation and has no in-process git, so a daemon started with a systemd-minimal
`PATH` failed `herdr worktree list`/`open`/`create` with
`No such file or directory (os error 2)` — which meant pi-cowboy, whose agents
are git worktrees, could not spawn a single one. That failure is precisely what
this unit exists to prevent: `herdr-web`'s `ensureServer` is a ping-then-spawn,
and its detached fallback spawn inherited *that* unit's `PATH`.

`default.target` rather than `graphical-session.target`: the user manager already
has the session imported, so panes get a working Wayland and D-Bus environment
without binding the daemon to the desktop session — which keeps it reachable from
an SSH-only session.

### The readiness gate, and why `After=` actually means something

`ExecStartPost` runs a script that polls `herdr agent list` up to 60 times at
0.5 s intervals and exits 1 after 30 s. That choice of probe is deliberate:
`herdr agent list` is the cheapest CLI call that needs the socket and nothing
else, and it exits 1 when no server answers and 0 when one does. `herdr status`
exits 0 either way (it reports the absence), and `herdr worktree list` would drag
git and a git repo into a readiness test.

Without the gate, "started" means only "forked", and a dependent unit ordered
`After=herdr.service` would still find no server and take its own spawn fallback.
With it, the start job is held open until the socket answers, so `After=` is a
real guarantee.

### Lifecycle policy follows three observed behaviours

| Event | Behaviour | Consequence for the unit |
| --- | --- | --- |
| a second `herdr server` starts | exits 1 with "herdr server is already running" | `Restart=on-failure` alone would spin, so `StartLimitIntervalSec = 60` / `StartLimitBurst = 3` cap it at three attempts a minute and the journal says why |
| a deliberate `herdr server stop` | exits 0 | `on-failure` correctly does **not** resurrect a server the user stopped on purpose |
| SIGKILL | leaves the socket file behind | the daemon unlinks and rebinds a stale socket on the next start, so the restart path needs no cleanup step |

**One-time cutover.** A daemon that an older `herdr-web` spawned detached is not
systemd-owned, so `herdr server stop` it once by hand — a competing unit start
otherwise just fails with "herdr server is already running".

## The clients order after it and never spawn their own

Three user services have the same shape: `Wants = [ "herdr.service" ]` and
`After = [ "herdr.service" ]`, an explicit `PATH`, `Restart = on-failure` with
`RestartSec = 5`, and a NixOS half that publishes the loopback port on the
tailnet.

| Service | Loopback | Tailnet | Notes |
| --- | --- | --- | --- |
| `herdr-web` | 7930 | 17930 | Node bridge; **no authentication**, grants terminal control of every pane |
| `herdr-web-ui` | 7317 | 17317 | Bun + React client; authenticates devices, adds chat view, file viewing, push alerts, remote PCs over SSH |
| `wayfinder-dashboard` | 8787 | 18787 | drives herdr directly, so it needs the daemon |

Each service `PATH` lists what its own code shells out to. `herdr-web` needs
`herdr`, `zoxide`, `findutils`, `iproute2`, `coreutils` — the directory picker
uses `zoxide`/`find`, the preview port scan uses `ss`. `herdr-web-ui` needs
`herdr`, `nodejs_22`, `git`, `openssh`, `bash`; without `node` its terminal-attach
sidecar (`node pty-host.mjs`) does not run, the server still starts, and every
pane is read-only under `terminal_attach: false`.

Neither bridge bakes `herdr` into its package wrapper: `herdr update` replaces the
running daemon, and a store copy could then lag the daemon it talks to.

`herdr-web-ui` is **doubly** NIXPC-only. Besides granting pane control to a host
that runs no agents, its `node_modules` is a fixed-output derivation whose
recursive hash describes the tree bun resolves for x86_64 — platform-specific
esbuild/oxide/node-pty packages — so aarch64 failed the build with a hash
mismatch until the import was made host-local.

## The fleet: herdr-spawned children run Pi-Bolt

`herdr_spawn_agent` launches a child with `herdr agent start <name> --kind pi
--pane <id> -- <argv>`, and herdr resolves a kind to **one hard-coded canonical
executable** — the literal word `pi` — which it types into the pane's shell.
`herdr agent start --help` prints "Supported agent kind and canonical executable",
the 0.9.5 config reference has no `[agents.*]` section, and there is no per-kind
command override. So the only interception point is PATH resolution inside that
pane.

`~/.local/bin/pi` is that interception point: `modules/features/pi-coding-agent/home/agent/bin/pi`
is a shim, declared as a store copy in `default.nix`
(`home.file.".local/bin/pi".source = ./home/agent/bin/pi`), because
`~/.local/bin` is the first entry of the session `PATH` herdr panes inherit.
`~/.pi/agent/bin` is only on `PATH` *inside* a pi process, which is too late.

The gate, and why each marker exists:

| Condition | Result |
| --- | --- |
| `PI_HERDR_PLAIN_PI` | real `/run/current-system/sw/bin/pi` |
| `PI_HERDR_SESSION` — stamped into every pi child pane by pi-herdr's `pane split --env`, and set by nothing else | Pi-Bolt |
| `PI_HERDR_PI_BOLT=1` — explicit opt-in for a hand-driven agent pane | Pi-Bolt |
| `HERDR_PANE_ID` set and cwd is a `cow-*` directory under `*/.wt/*` or `*/worktrees/*` | Pi-Bolt (pi-cowboy child) |
| none | real pi, byte for byte |

The cowboy branch exists because pi-cowboy's own `harness_type: "pi-bolt"` preps
the pane with a bash shell function and a `typeset -f` proof, while herdr panes run
`$SHELL` — fish here — which rejects it and the spawn dies with "the pi launcher
never landed".

Every branch uses `exec`, so `process.execPath`, `pi update`, `pi doctor` and
every self-locating code path see the real binary unchanged on the passthrough
path. `~/.pi/agent/bin/pi --self-check` asserts each branch, including that `cow-`
routing does not leak into an ordinary pane.

Children get Pi-Bolt for what its compiled-in build carries: `builtin:codemode`,
`builtin:tool-search`, `builtin:mcp`, `builtin:usage`, `builtin:llama.cpp`. The
herdr state reporting that goes with it is covered in
`/openwiki/integrations/pi-bolt-and-herdr-identity.md`.

## Background agents get their own tab

When the operator asks for background agents inside herdr, each one gets its own
tab in the same workspace rather than a split pane:

```sh
herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --no-focus \
  --env PI_HERDR_PI_BOLT=1
herdr agent start <name> --kind pi --pane <returned-pane-id>
```

The `--env PI_HERDR_PI_BOLT=1` is what makes that pane run Pi-Bolt rather than
plain pi, because herdr's `--kind pi` resolves to the real `pi` and only the shim's
gate redirects it. Agents are named for what they are doing — `research`,
`prototype`, `oracle`, `review` — and the tab is renamed to match.

Background work is only spawned inside herdr; outside it, ordinary tools are used
instead.

## One thing Pi-Bolt cannot join

herdr grants pane lifecycle authority only to a hard-coded `(source, agent)`
allowlist in its own binary: `("herdr:pi","pi")`, `("herdr:omp","omp")`,
`("herdr:mastracode","mastracode")`, `("herdr:opencode","opencode")`,
`("herdr:kilo","kilo")`, `("herdr:kimi","kimi")`. There is no config key or plugin
hook that adds a pair, which is why Pi-Bolt's own reporter — which says
`("pi-bolt","pi-bolt")` — never owns its pane and is replaced by an extension
reporting under herdr's `pi` identity.
