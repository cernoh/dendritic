# ariang — AriaNg Native frontend + aria2 backend on NIXPC

## Purpose

Installs [AriaNg Native](https://github.com/mayswind/AriaNg-Native)
(`pkgs.ariang-native`, the Electron desktop frontend for aria2) and sets up
its backend with NixOS' own module, `services.aria2`
(`nixos/modules/services/networking/aria2.nix`): the system `aria2.service`
daemon serving RPC on loopback port 6800, with downloads in
`/mnt/2tb-storage/downloads`. Imported by `hosts/NIXPC/default.nix` only;
ASAHI does not import it. Importing the NixOS module is the enable switch:
it injects the home-manager half (the GUI packages) through
`home-manager.sharedModules` (`../AGENTS.md`).

## Ownership

- `default.nix` — `services.aria2` setup (RPC, download dir, secret file,
  group/mount wiring, activation provisioning), the user packages, NixOS/HM
  halves. Nothing else: upstream's module owns the daemon unit, its
  `aria2.conf`, the `aria2` system user, and session handling.

## Local Contracts

- **`ariang-native` does not include aria2, so the feature must.**
  nixpkgs' `ariang-native` package (1.3.15 at landing) wraps Electron around
  AriaNg and declares no aria2 input; AriaNg is a pure frontend that speaks
  RPC to a separately running `aria2c`. Installing only `pkgs.ariang-native`
  leaves the GUI unable to connect to anything. `services.aria2` here is
  what "includes aria2" means in practice — the binary on PATH alone is not
  reachable from the GUI. `pkgs.aria2` is also in `home.packages` so
  `aria2c` is usable by hand; it is the same store package the service runs.
- **The backend is upstream's `services.aria2`, configured not replaced.**
  That module requires `rpcSecretFile` (no default; loaded as a systemd
  credential, appended to the generated conf as `rpc-secret=`), asserts RPC
  is enabled and that no `rpc-secret` sneaks into `settings`, creates the
  system `aria2` user and `/var/lib/aria2`, and writes the download
  directory via tmpfiles as `aria2:aria2`. Keep every knob in
  `services.aria2.*` / `services.aria2.settings.*` — no hand-rolled unit,
  no `--conf-path` of our own. Options upstream removed
  (`downloadDir`, `rpcListenPort`, `extraArguments`, plain `rpcSecret`) are
  hard eval errors now; use `settings.dir`, `settings.rpc-listen-port`,
  `settings.*`, and `rpcSecretFile`.
- **The RPC secret lives outside the store and is provisioned, not written
  by hand.** `rpcSecretFile` is `~/.local/state/aria2/rpc-secret`
  (mode 0600, generated once by the `ariangRpcSecret` activation script,
  `paseo`'s password-provision pattern). It must exist *before* the unit
  starts — systemd loads the credential at start, so the unit's own
  `ExecStartPre` is too late. The token is generated once and never rotated
  by a switch; deleting the file and re-switching mints a new one, and the
  new value must be pasted into AriaNg's RPC secret setting. Never put a
  literal token in this repo: the store is world-readable and the file is
  committed.
- **Downloads are on the 2 TB storage disk: `/mnt/2tb-storage/downloads`.**
  That is `settings.dir`, hence also the module tmpfiles rule's directory —
  created `aria2:aria2` 0770 on the mounted disk. It is deliberately not
  `~/Downloads` (which stays the ext4 landing zone for browser/transmission
  traffic) and never `/var/lib/aria2/Downloads` (the module default, on the
  root NVMe). `systemd.services.aria2.unitConfig.RequiresMountsFor` pins
  the mount: an absent disk stops the daemon instead of silently filling
  the root filesystem under the mount point — the same rule `paseo` applies
  to its data dir. The login user is in the `aria2` group and
  `serviceUMask = "0002"`, so daemon files (0664) are manageable from the
  desktop; without the group the downloads would be root-daemon-owned and
  effectively read-only to the session that asked for them.
- **RPC stays loopback and token-gated.** Port 6800 is aria2's and AriaNg's
  shared default; `rpc-listen-all = false` is set explicitly so it cannot
  drift with a conf change, and `openPorts = false` keeps the firewall
  closed to both the RPC port and the DHT range (6881–6999) — the token is
  defence in depth, not the only barrier. Do not set
  `services.aria2.openPorts = true` or publish the port on the tailnet
  without revisiting exposure: a download RPC is a control surface for
  arbitrary URLs and local paths. Session state is the module's
  `/var/lib/aria2/aria2.session`, loaded via `settings.input-file` and
  saved every 60 s (`settings.save-session-interval`), so downloads survive
  service restarts.
- **No pin, no overlay, no `self.packages` export** (the `bottles` shape):
  both attr names are nixpkgs' own (`ariang-native`, `aria2` — the latter a
  multi-output package whose `aria2c` lives in its `bin` output, which the
  upstream module already resolves). Currency is the host's nixpkgs lock
  bump. AriaNg's own RPC settings (endpoint, secret) live in its Electron
  profile and are app-owned — no `home.file` entry here; the one-time
  setup is the token paste in Work Guidance.
- **NIXPC only, by the host import.** Neither package is host-specific in
  nixpkgs, but the download disk and this machine's download workflow are
  NIXPC facts (`modules/hosts/AGENTS.md`). ASAHI must not import this
  module; adding it to the `desktop` bundle would silently give ASAHI a
  system daemon, a system user, and a group it never asked for.

## Work Guidance

- Manage the daemon as a system service: `systemctl status|restart aria2`
  (not `--user`). The GUI is `ariang-native` from the user profile.
- One-time AriaNg setup after the first switch: read the token with
  `cat ~/.local/state/aria2/rpc-secret`, then in AriaNg open
  Settings → RPC and set the endpoint to `http://127.0.0.1:6800/jsonrpc`
  with that value as the RPC secret. Changes made in the UI apply to the
  running daemon only; durable daemon changes are edits to
  `services.aria2.settings` in `default.nix`.
- Verify the backend without the GUI:
  `curl -s http://127.0.0.1:6800/jsonrpc -d '{"jsonrpc":"2.0","id":"1","method":"aria2.getVersion","params":["token:<value from rpc-secret>"]}'`
  must answer with the aria2 version. "Unauthorized" means the token does
  not match the file; connection refused means the unit is not running
  (check `systemctl status aria2` — a missing 2 TB disk fails it by design).
- If the daemon fails to start on a machine where the secret file was
  deleted outside a switch, recreate it by re-running the switch (the
  activation script re-provisions) — or write a token by hand at the same
  path, mode 0600, and restart the service.

## Verification

```sh
nix-instantiate --parse modules/features/ariang/default.nix
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.packages' \
  --apply 'ps: map (p: p.pname or p.name) ps'          # contains ariang-native and aria2
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.services.aria2.settings.dir'  # "/mnt/2tb-storage/downloads"
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.services.aria2.rpcSecretFile
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.systemd.services.aria2.serviceConfig.ExecStart
nix eval --impure --json '.#nixosConfigurations.ASAHI.config.home-manager.users.da.home.packages' \
  --apply 'ps: map (p: p.pname or p.name) ps'          # contains neither
nix flake check --impure
```

The evals prove both packages, the daemon settings, and the secret path
landed on NIXPC and the packages did not land on ASAHI; the parse and flake
check prove the module and the host still evaluate. None proves the daemon
starts against the real mount and credential, or that the Electron GUI
connects — those need the switched NIXPC session and the `curl` probe
above.

## Child DOX Index

None.
