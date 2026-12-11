# hoard — game save backup and sync on NIXPC

## Purpose

Installs [rleeon/hoard](https://github.com/rleeon/hoard)'s `hoard` CLI,
`hoardd` daemon, and `hoard-desktop` GUI from a pinned release, and runs the
daemon as a Home Manager user service so saves sync without an open app.
Imported by `attrs/gaming`, which NIXPC imports and ASAHI does not; importing
a module is the only enable switch (`../AGENTS.md`). No server or admin CLI is
included.

## Ownership

- `default.nix` — package wiring, user package, `hoard.service`, NixOS/HM halves
- `_hoard.pkg.nix` — pinned tarball + AppImage derivation, ELF rewrite, GUI
  launcher, install check

## Local Contracts

- **This is not nixpkgs' `hoard`.** `pkgs.hoard` in this flake's nixpkgs is
  Hyde46's command organiser (1.4.2), an unrelated MIT tool. The feature never
  publishes an overlay under that name: it reads `self.packages.<system>.hoard`
  directly, so a host cannot silently get the wrong program.
- **Clients only, by choice.** Upstream publishes `hoard-server` and
  `hoard-admin` in the same release; neither is installed. The ~106 MB desktop
  AppImage IS installed as `hoard-desktop` so the GUI is available with the CLI.
  `hoard login` and any self-host server setup remain user actions, outside
  the Nix store.
- **`hoard.service` is not `hoard-sync.service`.** Upstream's `hoard sync
  start|stop|autostart` writes `~/.config/systemd/user/hoard-sync.service`
  with a store path baked into `ExecStart`; that path stops existing after the
  next GC. The flake's unit is named `hoard.service` and is managed with
  `systemctl --user status|stop|restart hoard`. Do not run those upstream
  commands, `hoard install`, or `hoard upgrade` — all three would put
  Hoard-owned files or binaries beside the Nix-managed ones. A release bump
  in `_hoard.pkg.nix` is the only update path.
- **The AppImage self-installs on its first GUI launch.** With no `hoard*`
  binaries in `~/.local/bin`, `hoard-desktop` copies the release's generic ELF
  `hoard`/`hoardd` and the AppImage there and writes an upstream
  `hoard-sync.service`. `~/.local/bin` is the first PATH entry, so those copies
  shadow the Nix profile and fail with the NixOS stub-ld message; the upstream
  unit crash-loops on the same binary. Keep three symlinks in `~/.local/bin`
  named `hoard`, `hoardd`, `hoard-desktop`, each pointing at
  `/etc/profiles/per-user/davr/bin/<name>` (the stable HM profile link, not a
  `/nix/store` path). A GUI launch with those symlinks present leaves them
  alone and attaches to the Nix `hoard.service` daemon.
- **The release binaries need a real ELF rewrite.** They are generic Rust
  ELFs with `libdbus-1.so.3` in NEEDED and a non-Nix PT_INTERP. `_hoard.pkg.nix`
  sets the Nix loader and an explicit rpath (glibc, gcc, dbus) in `preFixup`,
  then runs `hoard --version` and `hoardd --version` in `installCheckPhase`.
  Keep the check: a wrong asset or a missed rewrite links fine and dies on
  first exec.
- **The GUI is an AppImage, not a patched ELF.** It is a separate release asset
  with its own hash, installed unchanged and launched by `hoard-desktop` through
  `pkgs.appimage-run`. That extracts it under `$XDG_CACHE_HOME/appimage-run`
  and runs `AppRun` in an FHS sandbox, so no FUSE module or setuid helper is
  needed. Do not patchelf the AppImage: its ELF header is only the runtime
  stub around an embedded squashfs. The build also extracts the bundled
  `Hoard.desktop` and hicolor icons into `$out/share` — the entry already says
  `Exec=hoard-desktop` and `Icon=hoard-desktop`, so it works as-is.
- **The GUI rewrites the `hoard://` handler with a raw store path.** Every
  launch replaces `~/.local/share/applications/hoard-desktop-handler.desktop`
  with `Exec=<store>/…AppImage %u`, but the derivation installs that AppImage
  mode 0444, so the handler dies with permission denied. Repoint it to
  `Exec=hoard-desktop %u` after a GUI launch when `hoard://` links matter.
  With `autostart` true in `~/.local/share/hoard/prefs.json`, the app also
  writes `~/.config/autostart/Hoard.desktop` with the same unusable raw path;
  keep `autostart` false — `hoard.service` already provides login-time sync.
- **Hashes are per-architecture and pure.** The x86_64 and aarch64 release
  tarballs AND AppImages each have different SRI hashes from upstream's
  `.sha256` sidecars; bump `pinnedVersion` and all four hashes together, and
  verify the version assertion matches. Fetching at activation time would
  break the pure eval gates.

## Work Guidance

- If Hoard later lands in nixpkgs under this same project name, drop
  `_hoard.pkg.nix` and prefer the nixpkgs package — but check its `meta.homepage`
  first, because the current attribute is a different application.
- Keep the NIXPC-only scope. ASAHI has no `attrs/gaming` import; adding it to a
  shared bundle would ship a second daemon to a machine that did not ask for it.
- The user's login/session and tracked save folders live in their home, outside
  this checkout. Do not add a `home.file` entry for them.
- Recovery from the stub-ld failure: stop and disable `hoard-sync.service`,
  move any regular `hoard*` files out of `~/.local/bin`, put the three profile
  symlinks in their place, repoint the handler, then start `hoard.service`.
  A stopped GUI-spawned `hoardd` may still own `/run/user/1000/hoard/hoardd.sock`;
  terminate it before starting the managed unit.

## Verification

```sh
nix-instantiate --parse modules/features/hoard/default.nix
nix-instantiate --parse modules/features/hoard/_hoard.pkg.nix
nix build --no-link --print-out-paths .#packages.x86_64-linux.hoard
nix eval --impure --raw .#apps.x86_64-linux.hoard-desktop.program
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.home-manager.users.davr.systemd.user.services.hoard.Service.ExecStart
nix flake check --impure
```

Runtime checks on NIXPC (the failure mode above is invisible to eval):

```sh
patchelf --print-interpreter "$(command -v hoard)"  # a /nix/store/.../ld-linux...
hoard --version                                     # hoard 1.3.0
systemctl --user show hoard.service -p ActiveState -p MainPID -p NRestarts
systemctl --user list-unit-files | rg -i hoard       # hoard-sync.service disabled
ls -l ~/.local/bin | rg hoard                        # three symlinks to the HM profile
```

The build proves the interpreter/rpath rewrite, both version checks, and that
the AppImage, launcher, desktop entry, and icons were installed; the evals
prove the user service, CLI, and GUI landed on NIXPC. None proves that
`hoard login` succeeds or that
the daemon reaches a server — those are user actions with credentials this
flake never holds.

## Child DOX Index

None.
