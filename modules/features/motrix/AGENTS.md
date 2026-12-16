# motrix — Motrix GUI with its bundled aria2 engine on NIXPC

## Purpose

Installs [Motrix](https://motrix.app) (`pkgs.motrix`, nixpkgs'
`appimageTools.wrapType2` repack of upstream's 1.8.19 AppImage) and seeds
its two declarative settings — downloads in `/mnt/2tb-storage/downloads`
and the engine RPC secret. Motrix bundles and spawns its own `aria2c`, so
there is no `services.aria2` daemon, no `aria2` system user/group, and no
RPC endpoint to configure in a GUI. Imported by `hosts/NIXPC/default.nix`
only; ASAHI does not import it. Importing the NixOS module is the enable
switch: it injects the home-manager half (GUI package + config seeder)
through `home-manager.sharedModules` (`../AGENTS.md`).

Replaces the former `ariang` feature (AriaNg Native + system daemon) on
2026-12-14: its recurring failures were the GUI-held secret (Electron
LevelDB, no file/env input, `Unauthorized` until pasted) and the stale
login-session `aria2` group. The first switch with motrix stops
`aria2.service` and removes the `aria2` user/group from passwd/group;
`/var/lib/aria2/` and `~/.config/ariang-native/` are orphaned on disk and
harmless. The token file path is deliberately unchanged (see below).

## Ownership

- `default.nix` — `pkgs.motrix` (and `pkgs.aria2` for hand-run one-shots),
  the `system.json` seeder (`home.activation.motrixConfig`), the RPC
  token provisioner and the download-directory provisioner (NixOS
  activation scripts), the NixOS/HM halves. Nothing else: upstream's
  AppImage owns the engine process, its generated conf, and session
  files (`~/.config/Motrix/download.session`, `dht.dat`).

## Local Contracts

- **Motrix manages its own aria2c; there is no daemon to configure.**
  The AppImage ships `resources/engine/aria2c` (1.36.0 at landing) and
  Motrix spawns it as the login user with RPC on 16800, supervises it,
  and passes it `dir`/session/port/secret from its own config. Do not
  reintroduce `services.aria2`, the `aria2` group, or a hand-rolled
  unit: downloads are davr-owned files from a davr-run engine, which is
  what removed the stale-session-group failure. The bundled engine conf
  sets `rpc-listen-all=true`, so while Motrix runs its RPC is reachable
  from the LAN — the seeded `rpc-secret` below is the barrier (the
  host firewall is disabled, so there is no second layer). Do not
  "fix" the exposure by publishing anything; if the engine port ever
  needs to be unreachable off-box, that is a deliberate separate change.
- **x86_64-linux only, NIXPC only, by package platforms and host
  import.** nixpkgs' motrix declares `platforms = [ "x86_64-linux" ]`
  (upstream ships no aarch64 AppImage). ASAHI must not import this
  module; its eval would fail on the package anyway.
- **Downloads stay on the 2 TB disk: `/mnt/2tb-storage/downloads`.**
  Provisioned `davr:users` 0775 by the `motrixDownloadDir` activation
  script, guarded on `/mnt/2tb-storage` being an exact mountpoint
  (`findmnt -no TARGET`) so an absent disk is skipped instead of
  creating the path on the root filesystem. Seeded into Motrix's
  `system.json` as `dir` (below). Deliberately not `~/Downloads`
  (Motrix's own default is the home directory), and never under
  `/var/lib/aria2` (the old daemon's home, on the root NVMe).
- **`system.json` is app-owned JSON that this feature merges, never
  owns.** `~/.config/Motrix/system.json` is electron-store flat JSON
  (kebab-case keys); Motrix rewrites it on preference saves. The
  `motrix-seed-config` seeder (HM activation) merges exactly two keys:
  `dir` — set when absent/empty or still Motrix's default (the home
  directory) — and `rpc-secret` — set when absent/empty and a token
  file exists. A deliberate GUI change to any other value persists
  across switches; changing `dir` back to the home directory gets
  re-seeded on the next switch (accepted: that is the default, not a
  choice worth honouring). If `system.json` is absent the seeder
  creates a minimal `{dir, rpc-secret}` file (0700 dir); Motrix
  materialises its remaining defaults on first launch (verified
  2026-12-14 against 1.8.19). The seeder skips with a warning while
  Motrix is running (`pgrep -x motrix`) and always exits 0 — it must
  never fail a switch. `user.json` (window state, locale, tracker
  source, …) is never touched.
- **The RPC secret lives in a file the seeder copies; no GUI paste.**
  `~/.local/state/aria2/rpc-secret` (mode 0600, generated once by the
  `motrixRpcSecret` activation script, the former ariang feature's
  provisioner and path) is merged into `system.json` as `rpc-secret`
  and the file is chmod 0600 afterwards, because electron-store's
  default mode would leave the token world-readable. Rotation: delete
  the token file **and** clear `rpc-secret` in `system.json` (or set
  both to the same new value), then switch and relaunch Motrix — the
  set-if-empty rule means a seeded secret otherwise wins over a
  regenerated token file. Never put a literal token in this repo.
- **No pin, no overlay, no `self.packages` export** (the `bottles`
  shape): `motrix` and `aria2` are nixpkgs' own attr names. Currency
  is the host's nixpkgs lock bump (motrix 1.8.19 at landing). The
  AppImage's self-update cannot write to the read-only store and must
  never be used to update the app; a fresh 1.8.19 profile was observed
  with `auto-check-update: false` in `user.json`, and `user.json` is
  not seeded here.
- **`pkgs.aria2` is a hand tool, not the engine.** It stays in
  `home.packages` so `aria2c <url>` works in a terminal as a one-shot
  downloader (cwd-relative, as davr, no RPC/session). It is not what
  Motrix runs — the engine is the AppImage's bundled 1.36.0 binary —
  and there is no longer a system daemon for a hand-run `--enable-rpc`
  to collide with (Motrix's engine owns 16800 while the GUI runs;
  anything else wanting that port should use another).

## Work Guidance

- Launch the GUI as `motrix` from the user profile. There is no
  service to start/stop: the engine is a child of the GUI and dies
  with it. `systemctl status aria2` should report the unit gone after
  the first motrix switch.
- First launch needs no setup: `system.json` is pre-seeded with the
  download dir and secret. GUI preference changes stick (see the
  set-if-absent-or-default contract) — to make a GUI change
  declarative instead, edit `downloadDir`/`rpcSecretRelPath` at the
  top of `default.nix` and clear the seeded key in `system.json`.
- Verify the engine without the GUI, while Motrix is running:
  `curl -s http://127.0.0.1:16800/jsonrpc -d '{"jsonrpc":"2.0","id":"1","method":"aria2.getVersion","params":[]}'`
  must answer `Unauthorized`, and the same call with
  `params:["token:<value from rpc-secret>"]` must answer version
  `1.36.0`. Connection refused means Motrix is not running.
- If downloads go to the wrong directory, read `dir` in
  `~/.config/Motrix/system.json` first — that (not any daemon conf) is
  the live setting. If Motrix was running during a switch, the seeder
  skipped with a warning; close it and switch again (or relaunch —
  seeding only happens at activation).

## Verification

```sh
nix-instantiate --parse modules/features/motrix/default.nix
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.packages' \
  --apply 'ps: map (p: p.pname or p.name) ps'          # contains motrix and aria2, not ariang-native
nix eval --impure --json '.#nixosConfigurations.ASAHI.config.home-manager.users.da.home.packages' \
  --apply 'ps: map (p: p.pname or p.name) ps'          # contains neither
nix eval --impure --raw '.#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.activation.motrixConfig.data'
nix flake check --impure
```

The evals prove both packages landed on NIXPC only and the seeder is
wired; parse and flake check prove the module and host still evaluate.
None proves the engine starts against the real mount or that the
seeded `system.json` is accepted — those need the switched NIXPC
session and the `curl` probes above (the seeding mechanism itself was
verified 2026-12-14 against a throwaway HOME: minimal pre-seeded
`system.json` → engine on 16800, `Unauthorized` without the token,
`1.36.0` + seeded `dir` with it).

## Child DOX Index

None.
