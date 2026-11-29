---
type: "Reference"
title: "Local services and tailnet publishing"
openwiki_generated: true
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-85d3cdb9780c9d4d0c7f0dd2
    resource: repo://modules/features/herdr-web-ui/default.nix
  - id: openwiki-source-503dec22be5de40884ddca5f
    resource: repo://modules/features/herdr-web/default.nix
  - id: openwiki-source-501e0f41abbac5f5dc63f6be
    resource: repo://modules/features/pi-coding-agent/_headroom-proxy.nix
  - id: openwiki-source-496a3940940313772eb9d2f1
    resource: repo://modules/features/pi-coding-agent/home/agent/AGENTS.md
  - id: openwiki-source-c4e603c2e5a0802bbbc15cf8
    resource: repo://modules/features/pi-coding-agent/home/agent/extensions/headroom-proxy-port.ts
  - id: openwiki-source-423df343c0bc37dac7b21082
    resource: repo://modules/features/pi-coding-agent/home/agent/models.json
  - id: openwiki-source-ab6b59199098193f2998bbd6
    resource: repo://modules/features/wayfinder-dashboard/default.nix
  - id: openwiki-source-9fcbc1da4f41a669594ee39f
    resource: repo://modules/system/tailscale/default.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---


# Local services and tailnet publishing

Everything below is a `systemd.user.services.<name>` on NIXPC, `WantedBy =
default.target`. They share two structural contracts, and the port map is what
keeps them from colliding.

| Unit | Loopback | Tailnet HTTPS | Purpose |
| --- | --- | --- | --- |
| `headroom-proxy` | 8788 | — | the model gateway every pi request is routed through |
| `pi-titler` | 8080 | — | the local llama.cpp router for session titles |
| `herdr` | socket (`~/.config/herdr/herdr.sock`) | — | the multiplexer daemon |
| `herdr-web` | 7930 | 17930 | mobile web bridge for herdr |
| `herdr-web-ui` | 7317 | 17317 | richer herdr client (chat view, files, push) |
| `wayfinder-dashboard` | 8787 | 18787 | the mobile Wayfinder queue |

`herdr` and its two bridges are covered in
`/openwiki/operations/herdr-daemon-and-agent-fleet.md`; `pi-titler` in
`/openwiki/integrations/pi-titler.md`; the dashboard in
`/openwiki/integrations/wayfinder-dashboard.md`. This page owns the shape and the
gateway.

## Contract one: the service declares its own `PATH`

`systemd.user.services.*` starts with systemd's compiled-in search path, which
contains none of the binaries these services run. Every unit therefore lists what
its own code shells out to through `lib.makeBinPath`.

The failure mode is not subtle once you know it: `headroom-proxy`'s
`ExecStartPre` repair script greps and seds `pyvenv.cfg` and `uv-receipt.toml`,
and `grep`/`sed` are separate nixpkgs from coreutils, so a `PATH` without
`gnugrep`/`gnused` makes `ExecStartPre` exit 127, the unit flaps under
`Restart=always`, and the port falls to Tersio's on-demand proxy — which exports
`HEADROOM_BACKEND=openai` and produces a bogus `Incorrect API key`. That unit's
`PATH` therefore names `bash`, `coreutils`, `curl`, `gnugrep`, `gnused` and
`python313`, plus the tool's own `bin` and `~/.local/bin`.

`herdr-web` needs `herdr`, `zoxide`, `findutils`, `iproute2`, `coreutils`.
`herdr-web-ui` needs `herdr`, `nodejs_22`, `git`, `openssh`, `bash`.
`wayfinder-dashboard` needs `gh`, `herdr`, `pi-coding-agent`, `git`, `openssh`,
`coreutils`.

## Contract two: `tailscaleServe` reads the port back from the listener

Each published service declares `services.<name>.tailscaleServe` on its **NixOS**
module, with `enable` and an `httpsPort`, and reads `bind` and `port` back from the
Home Manager service instead of restating them:

```nix
ExecStart = "… tailscale serve --bg --yes --https=${httpsPort} http://${relay.bind}:${relay.port}";
ExecStop  = "… tailscale serve --https=${httpsPort} off";
```

So the proxy target cannot drift from the port the server listens on. The unit is
a oneshot with `RemainAfterExit`, `TimeoutStartSec = 45s`, `Restart =
"on-failure"` and `RestartSec = 60`.

`tailscale serve` terminates TLS on the tailnet, which is what gives a phone an
HTTPS origin — required for PWA install and web push — while the server keeps its
loopback bind. The tailnet owner enables Serve **once**, in a browser; until then
the client blocks and prints an enable URL, and the oneshot gives up after 45
seconds and retries a minute later, so it turns active on its own after that step.

Each published service also asserts `services.tailscale.enable` when publishing is
on, gated with `lib.optionals cfg.tailscaleServe.enable [ … ]` so importing the
module alone does not demand Tailscale. Tailscale itself is
`services.tailscale.enable = lib.mkDefault true` and needs one interactive
`sudo tailscale up` per machine.

## headroom-proxy: Nix owns only what broke

`models.json` routes the `opencode-go` provider at
`http://127.0.0.1:8788/v1`. The proxy is an **uv tool**
(`~/.local/share/uv/tools/headroom-ai`), not a Nix package, so Nix cannot own the
install — only the two things that actually break.

**The interpreter symlink.** The venv's `bin/python{,3,3.13}` point into
`/nix/store/…-python3-3.13.x/bin/python3.13`. A garbage collection removes it,
`headroom` then dies with `bad interpreter`, and every agent request reads
"connection refused". The `repair` script relinks all three names to the flake's
`pkgs.python313`, refreshes `home` and `version_info` in `pyvenv.cfg` and the
`python` line in `uv-receipt.toml`, and restores `~/.local/bin/headroom` if a uv
reinstall left it missing. It runs on **every** activation
(`home.activation.headroomProxy`) *and* as `ExecStartPre`, so a GC or a uv
reinstall repairs itself without replaying `uv tool install`. Site-packages are
ABI-compatible across 3.13 patch bumps; a move to 3.14 means editing
`_headroom-proxy.nix` and reinstalling the tool.

**The process.** The unit owns the port from `default.target` with `Restart =
"always"` and `StartLimitIntervalSec = 0`, so it survives Tersio's own stop path,
which does not recognise a unit-started proxy. Tersio's `ensureHeadroomRuntime`
now finds the live port and reuses it; its on-demand start is only the fallback.

Three details are load-bearing:

- **Never set `HEADROOM_BACKEND`.** `openai` selects Headroom's LiteLLM path,
  which leaves for `api.openai.com` and reports a misleading `Incorrect API key`;
  without it the manifest's `--openai-api-url` forwards to
  `https://opencode.ai/inference/go/openai/v1`.
- **The manifest stays the source of truth for flags.**
  `~/.headroom/deploy/pi-8788/manifest.json` supplies `proxy_args`; the wrapper
  strips `--host`/`--port` so the unit's single pair wins, appends
  `--openai-api-url` from `base_env.OPENAI_TARGET_API_URL` when the manifest has
  none, and falls back to `--disable-kompress --openai-api-url <gateway>` when the
  manifest is absent or partial.
- **A proxy already on the port is not fought.** If a session's on-demand start
  beat the unit, the runner polls `/readyz` every 5 s and takes the bind when it
  goes.

`ConditionPathExists` names the tool's real `bin/headroom`, not the
`~/.local/bin` link, so a missing launcher is repaired rather than gating the
service off. A host without the uv install simply never starts the unit.

`extensions/headroom-proxy-port.ts` sets `TERSIO_HEADROOM_PROXY_URL` and
`HEADROOM_PORT` inside Pi, so Pi subagents and herdr children inherit the routing.
It is an extension rather than a fish config on purpose: a shell-level variable
would also route omp, which is deliberately left on Tersio's default.

### A dead proxy looks like a dead agent

Because `models.json` still points at 8788, a missing proxy makes every `pi` and
`pi-bolt` request fail with `Connection error.` / "connection refused" — not with
a Headroom error. Diagnose in this order:

```sh
curl -fsS http://127.0.0.1:8788/readyz
systemctl --user status headroom-proxy
journalctl --user -u headroom-proxy
```

Only then touch the provider config. `/stats` must show `api_requests` climbing,
and a fresh `pi-bolt -p …` transcript must contain `HEADROOM MODE ACTIVE` and no
`does not route through it` warning. A `400 MissingSessionID` is the *client*
dropping `x-opencode-session`, not the proxy.

### The GC drill

Repoint `~/.local/share/uv/tools/headroom-ai/bin/python` at a nonexistent store
path (or roll back to a generation with a different interpreter), run
`systemctl --user restart headroom-proxy`, and confirm `/readyz` answers again —
`ExecStartPre` must have restored the link. The activation entry and the unit both
reference the interpreter, so every live generation roots its own `python313` and
a GC cannot collect the path that generation repairs to.

## Starting a gateway by hand

Only where the unit is absent:

```sh
env HEADROOM_PORT=8788 headroom proxy --disable-kompress \
  --openai-api-url https://opencode.ai/inference/go/openai/v1
```

with no `HEADROOM_BACKEND` in the environment. Port 8788 is deliberate: Tersio's
default Headroom port is 8787, which is Wayfinder Relay's, and Tersio's helper
would otherwise point at the dashboard instead of a proxy.
