---
type: integration
title: Pi-Bolt and the herdr identity
description: Pi-Bolt is the same Pi agent compiled ahead of time over the same ~/.pi/agent tree, so nothing about Pi is duplicated in its feature — what is load-bearing is the Bun ELF patch rules, the version skew against pkgs.pi-coding-agent, and reporting under herdr's own ("herdr:pi","pi") identity.
tags: [nix, pi, pi-bolt, herdr, patchelf, bun]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-27d8acba3f27b378630d1a41
    resource: repo://modules/features/pi-bolt/_pi-bolt.pkg.nix
  - id: openwiki-source-e6e99c8ba6f2e4ff309bac98
    resource: repo://modules/features/pi-bolt/AGENTS.md
  - id: openwiki-source-c7f112e2740d7fc0f2fe7c30
    resource: repo://modules/features/pi-bolt/default.nix
  - id: openwiki-source-496a3940940313772eb9d2f1
    resource: repo://modules/features/pi-coding-agent/home/agent/AGENTS.md
  - id: openwiki-source-0264418f12897ff47bf29ef7
    resource: repo://modules/features/pi-coding-agent/home/agent/extensions/herdr-pi-bolt-state.ts
  - id: openwiki-source-15769164251c5144cc25aa86
    resource: repo://modules/features/pi-coding-agent/home/agent/settings.json
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Pi-Bolt and the herdr identity

Pi-Bolt is `earendil-works/pi` compiled to native code: no Node and no Bun at
runtime, much faster to the first prompt, and a fraction of the CPU and memory of
Pi on Node. It is a second front end, **not** a second configuration — it reads
`~/.pi/agent` exactly as `pi` does, so sessions, settings, the npm extension set,
skills, agents and the `sepia` theme from `features/pi-coding-agent` are all
shared. Nothing about Pi is duplicated in this feature; only the binary is added
to `PATH`.

`hosts/NIXPC` imports `self.nixosModules.pi-bolt`. It must **not** move into
`attrs/programming`, because that bundle reaches both hosts and ASAHI runs no
coding agents.

## The package: a Bun binary that must not be "fixed"

`_pi-bolt.pkg.nix` fetches
`github.com/opensec-git/Pi-Bolt/releases/download/bolt-v<pinnedVersion>/pi-bolt-linux-<variant>.tar.xz`
and unpacks the tree into `$out/lib/pi-bolt`. The tree must stay intact: the
tarball holds a single ~246 MiB AOT executable named `pi` plus
`pi-bolt.txt`, `theme/`, `docs/`, `export-html/`, `photon_rs_bg.wasm` and the X11
native module under `native/linux/prebuilds/`, and Pi-Bolt resolves those relative
to the executable's own directory.

### The ELF rules

Pi-Bolt's executable is a Bun-compiled standalone binary, and Bun's launcher maps
its own file at fixed high addresses, so it is not a normal ELF consumer:

| Operation | Result |
| --- | --- |
| `patchelf --set-interpreter` | fine — this is the one rewrite it needs |
| `patchelf --set-rpath` / `--force-rpath` | **SEGFAULT** (exit 139) at ~0x20f528 before printing anything, rpath value irrelevant |
| `ld.so --library-path … ./pi` | **SIGBUS** at 0x200600000000, because `/proc/self/exe` is then the loader |

Adding a `DT_RPATH`/`DT_RUNPATH` entry rewrites the dynamic section in a way Bun's
self-loader cannot survive — verified four ways (DT_RUNPATH, DT_RPATH, one entry,
two entries: all crash; interpreter-only patch runs). So there is no rpath to set
and no loader to poke. What is left is exactly what `nix-ld` does system-wide:
patch `PT_INTERP` onto the Nix glibc loader and prepend that glibc's `lib` to
`LD_LIBRARY_PATH` from a small launcher.

That is why `bin/pi-bolt` is a `makeWrapper` script rather than a symlink:

```nix
makeWrapper $out/lib/pi-bolt/pi $out/bin/pi-bolt \
  --prefix LD_LIBRARY_PATH : ${lib.getLib libc}/lib
```

The cost is ~1 ms over the bare binary, and the variable is inherited by whatever
pi-bolt runs (its bash tool and the processes those start) with one directory that
collides with nothing else in a Nix store.

The **X11 native module** is the exception: it is an ordinary dlopen'd shared
object, so it gets no interpreter and *does* get a real rpath (`libc` + `libxcb`).
`dontPatchELF = true` keeps stdenv's `--shrink-rpath` off both files, because that
hook would drop the `.node`'s libxcb rpath and re-touch `pi`, whose only safe edit
is `PT_INTERP`. `dontStrip = true` because upstream ships the executable already
stripped, and a second pass over 246 MiB is pure cost.

`installCheckPhase` asserts two things, because a wrong asset, a bad interpreter
rewrite or a missing library all yield a binary that parses fine and dies on first
exec: `pi-bolt --version` names `Pi-Bolt <pinnedVersion>`, and `ldd` on the X11
module resolves `libxcb`.

### Variants follow the CPU, not the platform

The `variant` argument defaults to `"x64"` on x86_64 and `"arm64"` otherwise:

| Variant | Needs |
| --- | --- |
| `x64` | AVX2 **and** SSE4.2; without them the binary dies with "Illegal instruction" |
| `x64-baseline` | any x86-64 with SSE4.2 |
| `arm64` | aarch64-linux |

The `-jit` variants are deliberately not listed. It is a `callPackage` argument
rather than a NixOS option, because the default is right for both hosts — a host
without AVX2 overrides it where the package is called. Hashes are SRI values taken
from the release's `SHA256SUMS`, one per `system`/`variant` pair; an unknown
combination throws with the list of what exists.

### The version skew is real, not cosmetic

The pinned release embeds its own Pi build (`pi-bolt --version` reports it) which
is not necessarily `pkgs.pi-coding-agent`'s version. Extensions in `~/.pi/agent/npm`
were resolved against the nixpkgs Pi, and a newer embedded Pi may rewrite
`settings.json` or a store file in a shape the older one will not read back. After
a bump, verify with `pi-bolt list` and `pi-bolt doctor` that the shared config still
loads, and prefer matching the versions over assuming forward compatibility.

`pi-bolt update` is **not** this feature's update path: it installs a release into
`~/.pi-bolt` and rewrites `~/.local/bin/pi-bolt`, neither of which touches the
store copy on `PATH`. Currency is a `pinnedVersion` + hash bump, converting the
`SHA256SUMS` value with `nix hash convert --hash-algo sha256 --to sri <hex>`.

## The herdr identity

Herdr decides whether an agent's own reports own the pane from a hard-coded
allowlist of `(source, agent)` pairs in its own binary
(`full_lifecycle_hook_authority` in `src/detect/mod.rs`): `("herdr:pi","pi")`,
`("herdr:omp","omp")`, `("herdr:mastracode","mastracode")`,
`("herdr:opencode","opencode")`, `("herdr:kilo","kilo")`, `("herdr:kimi","kimi")`.
There is no config key or plugin hook that adds a pair.

Pi-Bolt's compiled-in reporter identifies as `("pi-bolt","pi-bolt")`, which is not
on that list, so herdr keeps screen-scraping the pane with Pi's detection manifest
and misreads a running Pi-Bolt as `blocked` — the `x` in the sidebar — while its
session reference and resume command are ignored.

`extensions/herdr-pi-bolt-state.ts` fixes that by reporting under herdr's **own Pi
identity**:

```ts
const SOURCE = "herdr:pi";
const AGENT = "pi";
const RESUME_COMMAND = "pi-bolt";
```

It speaks the same protocol as herdr's own integration (`pane.report_agent` /
`pane.report_agent_session` / `pane.release_agent` over `$HERDR_SOCKET_PATH`), so a
Pi-Bolt pane gets the same authority `pi` gets: reported state wins, screen
detection is skipped, and the session is recorded with
`resume_argv = ["pi-bolt","--session",…]`.

Two details keep it from doing harm elsewhere:

- The file must **not** be named `herdr-agent-state.ts`. Pi-Bolt skips a file with
  that name, recognising it as herdr's Pi integration, and defers to its own
  built-in.
- It no-ops unless `isPiBoltRuntime()` is true — `process.execPath` matching
  `pi-bolt`, or `PI_HERDR_NO_SELF_REPORT=1` — so plain `pi` keeps using herdr's
  integration untouched.

The two reporters cannot coexist: herdr keeps exactly **one** hook authority per
pane and the last report wins, so a second reporter that is wrong about `blocked`
flaps both the state and the label.

### The documented opt-out is absent from the committed settings file

`features/pi-bolt/AGENTS.md`, `features/pi-coding-agent/home/agent/AGENTS.md` and
the extension's own header all state that `settings.json` carries
`"extensions": ["-builtin:herdr"]` to turn Pi-Bolt's built-in reporter off.

The tracked `settings.json` does not contain that entry. Its top-level `extensions`
array holds a single item,
`"/home/davr/.local/share/opencode-console/cli/pi-extension.js"`, and `herdr`
appears there only as the `npm:@andrewjacop/pi-herdr` package and the
`herdrTitleSync` block. So the documented opt-out is not in the file as committed,
and on a fresh checkout both reporters would be loaded — the exact arrangement the
contract says must not exist. Verify with `pi-bolt doctor` (it should name the
builtin as `turned off` and `herdr-agent-state.ts` as `skipped`) before trusting a
pane's state, and re-read `settings.json` rather than the documents.

The design is also load-time only: it takes effect on **new** Pi-Bolt processes,
and an already-running session keeps its loaded built-in reporter until restart.

## Verifying a change

- `nix-instantiate --parse modules/features/pi-bolt/default.nix`
- `nix build --no-link .#pi-bolt` — builds the derivation, and
  `installCheckPhase` runs `pi-bolt --version` plus the `ldd` libxcb check.
- `nix eval --impure .#nixosConfigurations.NIXPC.config.environment.systemPackages --apply 'ps: builtins.length (builtins.filter (p: (p.pname or "") == "pi-bolt") ps)'`
- Against the shared config: `pi-bolt --version`, `pi-bolt list`, `pi-bolt doctor`
  — the last names every extension it loads or skips, so it is the fastest way to
  see the shared tree working at all.
- Herdr reporting: `node ~/.pi/agent/extensions/herdr-pi-bolt-state.check.mjs`,
  then inside a herdr pane `herdr agent list` must show the Pi-Bolt pane as agent
  `pi` with `screen_detection_skipped: true`, and `herdr pane get <pane>` must
  carry an `agent_session` from `herdr:pi`. `~/.config/herdr/session.json` keeps
  the matching `agent_resume.argv` (`pi-bolt --session …`).

Never "clean up" the wrapper into a plain symlink and never add
`autoPatchelfHook`: both reintroduce the segfault.
