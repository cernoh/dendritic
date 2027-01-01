# dendritic

Dendritic-pattern master flake for my machines, replacing `~/.config/home-manager-v3`.
Every file under `modules/` is a top-level [flake-parts](https://flake.parts) module,
auto-registered by [import-tree](https://github.com/vic/import-tree) — see the
[dendritic pattern](https://github.com/mightyiam/dendritic).

## Hosts

| Host | System | Desktop | Notes |
|---|---|---|---|
| `NIXPC` | x86_64-linux | MangoWM + Dux Shell | NVIDIA GPU, gaming (Steam bundle + tools), MCP containers, Paseo web UI on the tailnet |
| `ASAHI` | aarch64-linux | MangoWM (default) + Niri + Dux Shell | Apple Silicon via [nixos-apple-silicon](https://github.com/nix-community/nixos-apple-silicon), Widevine DRM Firefox |

## Rebuild

```sh
# NIXPC
sudo nixos-rebuild switch --impure --flake ~/.config/dendritic#NIXPC

# ASAHI
sudo nixos-rebuild switch --impure --flake ~/.config/dendritic#ASAHI
```

`--impure` is required: on the target machine the core module consumes
`/etc/nixos/hardware-configuration.nix` (which stays out of this repo by design).
Evaluated anywhere else, hosts fall back to a placeholder root filesystem —
evaluation still succeeds, deploys only happen from the machine itself.

First switch to Determinate Nix on a host still running upstream Nix (once
per host): upstream's install flags add its cache explicitly — the cache is
also persisted in this flake's substituter lists, but a root rebuild may not
accept the flake's `nixConfig`, so pass them anyway. Later switches need no
flags.

```sh
sudo nixos-rebuild switch --impure \
  --option extra-substituters https://install.determinate.systems \
  --option extra-trusted-public-keys cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM= \
  --flake ~/.config/dendritic#<HOST>
```

The `fish` feature adds `nom-switch`, which runs the same command through
[nix-output-monitor](https://github.com/maralorn/nix-output-monitor) so a long
build renders as a tree of derivations:

```fish
nom-switch          # the local host
nom-switch ASAHI    # a named host
```

## Features

One directory per app/concern under `modules/features/`. Import IS enabling:
NixOS-scoped features export `flake.nixosModules.<name>`, home-manager-scoped ones
export `flake.homeManagerModules.<name>`; host presets and the HM glue wire them up.

| Feature | What importing it enables |
|---|---|
| `act` | GitHub Actions local runner via [nektos/act](https://github.com/nektos/act); composes `docker`, ships a default runner image in `~/.actrc`. Enabled by the `desktop` bundle |
| `assella` | **NIXPC only**, through the `gaming` bundle. [niwia/ASSella](https://github.com/niwia/ASSella) (an ACCELA fork) from the [ASSella-nix](https://github.com/UltimatePlayer97/ASSella-nix) flake input, bumped past its v3.1.1 pin to the current niwia tag (v3.3.0beta2) by `features/assella/_assella.overlay.nix`, with `propagatedBuildInputs` extended from the app's own `requirements.in` — upstream's list lags it, and each missing module was a `ModuleNotFoundError` at launch (`rich` on the GUI startup path) |
| `bottles` | **NIXPC only**, through the `gaming` bundle: [Bottles](https://usebottles.com/) Wineprefix manager from nixpkgs (`pkgs.bottles`, a multiArch FHS wrapper) as a home package — the Lutris/Steam-adjacent route for non-Steam Windows games. No pin and no Nix-owned config: prefixes and settings stay app-managed under `~/.local/share/bottles` |
| `btrfs` | Btrfs system support plus a monthly `services.btrfs.autoScrub` timer for every btrfs filesystem declared in `fileSystems` — nixpkgs derives `fileSystems` as one mount point per unique btrfs device, so subvolumes scrub once and each data disk gets its own timer. **NIXPC** imports it |
| `clight` | **ASAHI only.** Ambient-brightness control for the DMS DankClight plugin: NixOS' `services.clight` (user `clight` client + root `clightd` daemon, ALS sensor on the Mac) with both binaries patched in-tree — upstream's wlr-screencopy cleanup dereferences a NULL buffer when the compositor refuses a frame copy, which core-dumped the daemon and failed every switch, and upstream's keyboard module zeroes the keyboard backlight as soon as the screen idle-dims, so the ALS-driven keyboard light now stays on for the kbd timeout after dimming (and relights on undim) instead; capture timeouts are shortened so ALS changes are noticed on battery; see `features/clight/AGENTS.md` |
| `codegraph` | **Both hosts**, via `programming`. Local code knowledge graph CLI and MCP server from [colbymchenry/codegraph](https://github.com/colbymchenry/codegraph): pinned npm platform bundles (1.6.7) with `patchelf`'d Node and native kernel addon, registered as `codegraph serve --mcp` in OpenCode and Pi |
| `computer-use` | Wayland desktop-control toolchain: `grim`, `slurp`, `wtype`, `wlrctl`, `wlr-randr`, `wayland-utils`, plus the pinned Nix-packaged `cua-driver` CLI/MCP server and AT-SPI2 a11y bus. Enabled by the `desktop` bundle |
| `dcalendar` | Dux calendar ([dux-calendar](https://github.com/duxlabs-dev/dux-calendar)) as `programs.dank-calendar` on the home-manager half; upstream also has a NixOS half that defines the same `dcal.service`, so only one may be imported. Lives in `features/dux/` (`calendar.nix`) |
| `determinate` | [Determinate Nix](https://determinate.systems/nix/) as the system Nix implementation on both hosts: upstream's one NixOS module imported whole through `core`, owning `nix.package` and the nix-daemon (`determinate-nixd`), with its install cache persisted in the dual-homed substituter lists. The input must not follow `nixpkgs` (upstream publishes its builds against its own locked nixpkgs-weekly), and the generated `nix.conf` lands at `nix/nix.custom.conf` under the nixd-managed main file |
| `dms` | Dux Modular Shell ([dux-shell](https://github.com/duxlabs-dev/dux-shell)), the maintained DMS fork: bar, panels, launcher, lock screen, dynamic wallpaper theming via matugen, as `programs.dank-material-shell`. NixOS half wires the system services its widgets need (UPower, geoclue2, power-profiles-daemon, polkit); the home-manager half owns `dms.service` and the shell's feature flags. Lives in `features/dux/` (`shell.nix`) |
| `dms-greeter` | greetd login UI matching the Dux shell ([dux-greeter](https://github.com/duxlabs-dev/dux-greeter)) as `programs.dms-greeter`, run on MangoWM; NixOS half only, since a greeter runs before any user session. Lives in `features/dux/` (`greeter.nix`) |
| `dsearch` | Indexed filesystem search daemon behind the shell's search panel ([dux-search](https://github.com/duxlabs-dev/dux-search)) as `programs.dsearch`; home-manager only — upstream publishes no NixOS module. Lives in `features/dux/` (`search.nix`) |
| `dux` | The whole dux suite in one import: shell, greeter, search, calendar — the one directory (`features/dux/`) that holds all four, so the shell's settings are identical on NIXPC and ASAHI. Both hosts import it in place of `noctalia` + `noctaliaGreeter`, and it also contributes the shell's compositor keys through `dendritic.mango.extraBinds` (launcher on `SUPER+D`, screenshots on `SUPER+SHIFT+S` / `CTRL+Print` / `ALT+Print`) |
| `docker` | Docker runtime + compose CLI; sibling module `mcpContainers` provisions the omp MCP stack (scrapling :8000, agentwebsearch-mcp :8902) as systemd-managed oci-containers |
| `easyeffects` | [EasyEffects](https://github.com/wwmm/easyeffects) the way its wiki documents a NixOS install: HM `services.easyeffects.enable` plus NixOS `programs.dconf.enable`, so presets persist through dconf instead of shipping as a bare system package. Imported by the `audio` system module |
| `fish` | fish shell config + companion CLI tools (**packages `direnv` itself** and sources the hook from PATH; `programming` owns `programs.direnv`/`use flake`) |
| `flatpak` | Declarative Flatpak management via [nix-flatpak](https://github.com/gmodena/nix-flatpak): OBS Studio and the pinned [Nuvio](https://github.com/NuvioMedia/NuvioDesktop) release bundle on NIXPC (x86_64-only); Stremio on ASAHI |
| `funes` | [funes](https://github.com/huggingface/funes) agent-memory CLI via overlay (`overlays.funes`, `packages.funes`); pinned upstream release binary. Ships the binary only — `funes add pi` is a one-time interactive step you run yourself, because it edits pi's git-tracked config |
| `gaming-tools` | Lutris, MangoHud, Wine, Vulkan tooling and friends — beyond Steam |
| `ghostty` | Ghostty terminal; the flake settings (Cascadia Code NF with a slashed zero and the cursive italic, padding, opacity) travel in a CLI-flag wrapper over `pkgs.ghostty`, so no user config file exists. Colours are not flake-rendered: the wrapper names the `dankcolors` theme that the Dux shell's matugen integration writes to `~/.config/ghostty/themes/` |
| `helium` | **Both hosts** — the browser on NIXPC and ASAHI. [Helium](https://helium.computer/) browser (imputnet/helium, a Chromium fork) from upstream's signed Linux tarball, repacked in-tree (`features/helium/_helium.pkg.nix`): autoPatchelf onto this flake's nixpkgs, upstream's `helium-wrapper` launcher kept in front of the ELF, conditional Wayland ozone flags from the package wrapper, the aarch64 Widevine pointer on ASAHI, and NVIDIA Vulkan-off tuning from `nixpc-desktop` on NIXPC. Not in nixpkgs; no community flake, and no Flatpak (upstream refuses it — it breaks Chromium's sandbox) |
| `herdr` | **NIXPC only.** The [`herdr`](https://herdr.dev) daemon itself: `herdr server` as a systemd user service, so the multiplexer every other herdr thing attaches to is owned by a unit rather than by whichever client connects first. Its PATH carries `git` (herdr has no in-process git and shells out for every worktree operation), and the start job stays open until the API socket answers, so `herdr-web`, `herdr-web-ui`, and `wayfinder-dashboard` can order `After=herdr.service` and never spawn a detached daemon of their own |
| `herdr-web` | **NIXPC only.** Mobile web UI for `herdr` ([eyalev/herdr-web](https://github.com/eyalev/herdr-web)): the bridge runs as a systemd user service on loopback, with `node-pty` compiled so panes reflow to the phone width. NIXPC publishes it on the tailnet through `tailscale serve` |
| `herdr-web-ui` | **NIXPC only.** The other herdr client ([devswha/herdr-web-ui](https://github.com/devswha/herdr-web-ui)): a Bun server + React client with a chat view for agent panes, a file viewer, remote PCs over SSH, and web push. Built from a pinned release tag; `bun install --frozen-lockfile` runs in a fixed-output derivation, so `bun.lock` (and its xterm IME patch) decides the dependency tree, and its hash is the x86_64 tree. Runs as a systemd user service on loopback, `node` on PATH for the terminal sidecar. NIXPC publishes it on the tailnet through `tailscale serve`, beside `herdr-web` |
| `hoard` | **NIXPC only**, through the `gaming` bundle: [rleeon/hoard](https://github.com/rleeon/hoard)'s `hoard` CLI and `hoardd` from a pinned release tarball, with the daemon as `hoard.service` under systemd --user, plus the same release's desktop AppImage as `hoard-desktop` (via `appimage-run`). No self-host server or admin CLI |
| `lane` | [lane](https://github.com/lukeed/lane) copy-on-write Git worktrees (pinned prebuilt v0.2.0, musl-static) — ignored caches reflink-cloned under `.lane/trees/`, never committed; fish sources its shellenv hook. All worktree work: `lane new [--dirty]` → `lane check` → `lane merge` |
| `lazygit` | lazygit built by this flake, into `environment.systemPackages` |
| `leetcode` | LeetCode runner (kawre/leetcode.nvim) inside nvf: fzf-lua picker + plenary/nui/devicons bundled, `<leader>l*` bindings, login via `:Leet cookie update` |
| `maccel` | **NIXPC only.** [maccel](https://github.com/Gnarus-G/maccel) mouse acceleration driver plus its CLI/TUI (`maccel tui` — sensitivity graph and live parameter editor) through upstream's `nixosModules.default` with an in-tree `_maccel-kernel.pkg.nix` that installs the module through kbuild `modules_install` (`.ko.xz` + `.ko.cer`); `enableCli = true` and `users.groups.maccel.members` let the login user tune parameters without sudo. Live edits are session-only until copied into `hardware.maccel.parameters`. No GUI exists upstream |
| `mango` | MangoWM session on both hosts; the settings both hosts share live in the feature, the machine facts (outputs, GPU env, monitor binds, gaps) in each host's `_mango-settings.nix` |
| `motrix` | **NIXPC only.** [Motrix](https://motrix.app) (`pkgs.motrix`, upstream AppImage repacked by `appimageTools`) — bundles and spawns its own aria2c engine (RPC 16800), so no `services.aria2` daemon: downloads in `/mnt/2tb-storage/downloads` (seeded into `~/.config/Motrix/system.json`), engine RPC secret seeded from the provisioned token file at `~/.local/state/aria2/rpc-secret` |
| `niri` | Niri compositor + session on ASAHI, live-editable `config.kdl` |
| `nautilus` | Nautilus file manager (replaces Thunar) plus gvfs, and the default handler for `inode/directory`. Enabled by the `desktop` bundle |
| `nixpc-desktop` | NIXPC desktop application suite (browsers, media, utilities) |
| `nix-crab` | **NIXPC only.** Declarative Steam via [nix-crab](https://github.com/DarkReaperBoy/steamlauncher) (the maintained continuation of ItszFinn/nix-crab), now one flat `programs.nix-crab.*` block: proton-ge as a compat tool, protontricks, plus `protonup-qt` and `psmisc` (`killall` for headcrab). Headcrab (h3adcr-b) owns SLSsteam (`slssteam.enable = false`), so a switch never overwrites `~/.local/share/SLSsteam/SLSsteam.so` or injects the pinned store build; nix-crab keeps `steam.enable = true` and remains the sole owner of `programs.steam`. No home-manager — user files, where any are enabled, are written by activation snippets. Every option that would let Nix own a tool's config file — `slssteam.manageConfig`, steam-config-nix per-game writes, ACCELA's seeded config — is off |
| `noctalia` | Noctalia desktop shell v5 (bars, panels, launcher, lock screen); settings are per-host. Includes the `cernoh/terminal` panel plugin and its `ghostty-term` helper (libghostty-vt) |
| `noctalia-greeter` | greetd login UI matching Noctalia; each host picks `--session <compositor>` inline |
| `nushell` | Nushell as secondary interactive shell, incl. `nixpc-rebuild` / `asahi-rebuild` helpers; nixpkgs' default build includes the `mcp` feature, and `nu --mcp` is registered in OpenCode, Pi and OMP |
| `nvf` | Neovim via [nvf](https://github.com/notashelf/nvf) (languages, keymaps, [nib](https://github.com/manic-systems/nib) Nix LSP) |
| `omp` | [Oh My Pi](https://github.com/can1357/oh-my-pi) agent CLI via overlay (`overlays.omp`, `packages.omp`); `~/.omp` symlinked out-of-store |
| `opencode` | OpenCode agent CLI config tree, out-of-store, with no plugins or local extensions; Nix-packaged `browse` and `cua-driver` MCP servers plus the vendored `cua-driver` skill pack |
| `paseo` | Paseo daemon and its bundled web UI as a Docker container, generated by [compose2nix](https://github.com/aksiksi/compose2nix) from `compose.yaml`; state lives on the 2TB ext4 disk, a child image adds the agent CLIs, and `tailscale serve` publishes the UI on the tailnet. NIXPC only |
| `performance` | **NIXPC only.** Full-performance profile, counterpart to ASAHI's `system/watt`: force-disables power-profiles-daemon/TLP/auto-cpufreq, pins the governor and AMD EPP/boost at boot, raises the NVIDIA power limit to the card's reported maximum with persistence mode on, and enables irqbalance across all 16 threads. No kernel flags |
| `photocraft` | **NIXPC only.** [PhotoCraft](https://github.com/storytold/photocraft), an open-source Photoshop reimplementation in Rust: the desktop editor (`photocraft`) and its headless CLI/MCP server (`photocraft-cli`) plus the release's desktop entry, icons, AppStream metadata and MIME definitions, from the pinned official Linux x86_64 `v0.24.6` release tarball repacked in-tree (`features/photocraft/_photocraft.pkg.nix`) — no flake input, no overlay, no Nix-owned config; the headless MCP server is registered for OpenCode, Pi and OMP with home read/write roots. `patchelf` + `autoAddDriverRunpath` + `makeWrapper` supply the dlopen'd X11/Wayland/xkbcommon/Vulkan/EGL/dbus/fontconfig libraries and put the host GPU driver (`hardware.graphics.enable`) on the runpath. Upstream has no Wayland drag-and-drop (winit 0.30: use File › Open, Ctrl+V, `WAYLAND_DISPLAY= photocraft`, or Preferences › Performance › Linux display server = X11); printing goes through the host's CUPS socket (`/run/cups/cups.sock`) or the print portal |
| `pi-bolt` | [Pi-Bolt](https://github.com/opensec-git/Pi-Bolt) — the same Pi coding agent compiled ahead of time to one native executable (~10× sooner to first prompt, a fraction of Node's CPU and memory), installed as `pi-bolt` via overlay (`overlays.pi-bolt`, `packages.pi-bolt`). Pinned upstream release binary; it reads the very same `~/.pi/agent` tree as `pi-coding-agent`, so settings, the to-do and subagent plugins, skills and the theme are shared. The pinned release embeds its own Pi build, so its version can differ from `pkgs.pi-coding-agent`. NIXPC only |
| `posy-cursors` | Posy cursor themes |
| `prismlauncher` | [Prism Launcher](https://prismlauncher.org/) Minecraft launcher (HM `programs.prismlauncher`); instances on the 2TB disk. NIXPC only |
| `printing` | **Both hosts.** Printing capability, no printer/queue configured: socket-activated local CUPS (`/run/cups/cups.sock` + `127.0.0.1:631`) with IPP Everywhere/AirPrint driverless support, Avahi mDNS discovery (`services.avahi.nssmdns4`) and `cups-browsed`, cross-arch drivers (`gutenprint`, `hplip`, `splix` — all evaluate on x86_64 and aarch64), and `system-config-printer` + `cups-pk-helper`. CUPS stays localhost-only (`openFirewall = false`, queues not shared or advertised); Avahi opens UDP 5353 for LAN discovery. No SANE scanning. Apps can print directly to `/run/cups/cups.sock` or via `org.freedesktop.portal.Print` from the existing GTK portal backend |
| `programming` | Dev environment: git, direnv, tmux, zellij, gh, editors' companions |
| `retrosmart-cursor` | Retrosmart `mac-ish` cursor theme, recolored with the sepia palette (`outline` = `text`, `fill` = `base`); built from a pinned source tree and set as the pointer cursor on both hosts |
| `rom` | [rom](https://github.com/manic-systems/rom), the output monitor for Nix builds, from the tagged nixpkgs release into `environment.systemPackages`, with upstream's bash, zsh, fish and nushell completion install replicated on top because nixpkgs ships the binary only. Enabled by the `programming` bundle |
| `scheme` | The flake-wide sepia palette: roles, base16, ANSI, the Noctalia palette document, the greeter palette, the omp theme, and the host wallpaper. Every themed feature nix renders itself reads this; GTK, Qt, MangoWM and the terminal are the exception and follow the Dux shell's runtime palette |
| `spotifast` | **NIXPC only.** [Spotifast](https://github.com/crmne/spotifast) (`rocks.spotifast.Spotifast`, pinned `.flatpak` release bundle with no Flathub listing) plus its Dux-matugen theme: two registered user templates write `Matugen.json` (dark) and `Matugen Light.json` (light) into the Flatpak's `themes/` folder on every matugen run, and activation seeds Follow system's pair only while the app is closed and never overrides a chosen theme |
| `stylix` | Loaded but deliberately not colouring GTK or Qt: both targets are off because the Dux shell's dynamic theming owns `~/.config/gtk-{3,4}.0/gtk.css` and the qt6ct colours. What remains is the non-colour scaffolding — HM's `gtk` options (forced-dark `adw-gtk3-dark` theme, GTK4 mirror, stylix fonts), a `qt` module pointed at `qt6ct` with the `qt6ct`/`qt5ct` binaries installed for DMS's `qt.sh`, and both `qt*ct.conf` files pinned to the dark palette at activation. Enabled by the `desktop` bundle |
| `t3code` | T3 Code desktop (`programs.t3code`) with the always-on headless server enabled (`server.enable = true` — the HM `t3code.service` user unit carries the T3 Connect tunnel; the desktop runs under a separate client home, `~/.t3-desktop`, and pairs to the server) and `t3code-desktop` wrapped per-arch with `--ozone-platform=x11` on x86_64 / `--ozone-platform=wayland` + Vulkan-off on aarch64; its theme follows the Dux shell's matugen palette at runtime in both appearances (the same `matugen` theme written by registered user templates into both T3 homes — `programs.t3code.themes` stays unset so activation never clobbers it); the Ascend custom frontend is built in-tree from the pinned T3 Swap overlay as `t3code-ascend-frontend` and activation copies changed builds to `~/.local/share/t3code-custom-frontend` for View → Use Custom Frontend…; home-manager-only, injected by the `programming` bundle through `home-manager.sharedModules` |
| `tuxblox` | **NIXPC only**, through the `gaming` bundle: Roblox Player and Studio via [TuxBlox](https://tuxblox.net/) from the pinned 4.0.16.1 experimental Flatpak bundle (x86_64-only, `flatpakCommon` imported by the module). The module also installs `tuxblox-studio-mcp`, the wrapper that runs TuxBlox's Studio MCP gateway inside the Flatpak sandbox; OpenCode and Pi register it as `roblox-studio`. Roblox downloads itself on first launch; no Nix-owned config |
| `usb-automount` | udev-triggered USB mounting under `/run/media/<user>` with mount/unmount notifications |
| `vesktop` | [Vesktop](https://github.com/Vencord/Vesktop) — Discord client with Vencord built in (HM `programs.vesktop`), on both hosts. Declared settings merge into user-owned files (`mutableSettings`), because Vesktop and Vencord rewrite them at runtime; the sepia Discord theme ships as a theme file rather than QuickCSS, and both the theme and the splash colors read `self.scheme` |
| `wayland-base` | Qt Wayland platforms, Chromium/Electron ozone flags, Firefox Wayland, fuzzel |
| `wfhelper` | **NIXPC only**, through the `gaming` bundle: [WFHelper](https://github.com/WFHelper/WFHelper), a Warframe companion (inventory, relic/riven reward overlays, warframe.market prices, EE.log arbitrations), from a pinned x86_64 AppImage unpacked with `appimageTools.extract` and run through `appimageTools.wrapAppImage`, with its menu entry and icon. Also sets the host-wide `kernel.yama.ptrace_scope = 0` upstream requires for reading the running game's memory |
| `widevine` | Widevine DRM-enabled Firefox (aarch64 — without it Netflix-class playback breaks on Asahi) |
| `wayfinder-dashboard` | Wayfinder Relay: a mobile-first queue of open, unblocked tickets across project spaces, with a live terminal per running ticket and a slash-command bar read from the installed pi. Starting a ticket claims it on GitHub, creates a tab in that project's Herdr workspace, starts Pi, and submits the one-ticket Wayfinder brief; the ticket terminal reads the pane, sends keystrokes back, and offers pi's own `/commands` so answers and commands can be typed from the phone. A Deno systemd user service runs on loopback; NIXPC publishes it with `tailscale serve` |

## Layout

```
modules/
  parts.nix           shared flake-parts plumbing: systems list, output-option declarations
  attrs/              machine-class bundles composing features by name
    desktop/            core + network + audio + usb-automount + home-manager glue
    gaming/             the Steam + TuxBlox + Hoard game-save + WFHelper + Bottles bundle
    programming/        system-side dev tools (HM side comes from the programming feature)
  features/<app>/     opt-in feature modules (the table above)
  features/_template/  copy this directory to start a new feature; `_` keeps it out of the flake
  hosts/<HOST>/       host presets producing nixosConfigurations.<HOST>
  system/             cross-host system concerns: core, network, audio, drivers, home-manager glue
    hardware-profiles/  the nixos-hardware registry + coverage matrix (no NixOS module of its own)
```

Conventions:

- **Auto-registration:** every file under `modules/` is imported as a flake-parts module —
  no manifest. Corollary: a parse error in any file breaks the whole flake;
  check new files with `nix-instantiate --parse <file>`.
- **`_` exclusion:** paths containing `/_` are skipped by import-tree. Data-only siblings
  (`_languages.nix`, host settings files, `_*.pkg.nix` derivations) use it and are
  imported explicitly by their owning module.
- **Lower-level modules are values:** features store NixOS/HM modules under
  `flake.nixosModules.*` / `flake.homeManagerModules.*`; hosts assemble them by name.
- **Out-of-store symlinks:** configs meant to stay live-editable (fish, nvf, niri,
  ghostty, omp, opencode) link back into this checkout instead of living in the store.

## Verification ladder

Cheapest first; stop at the rung that covers your change:

1. Parse: `nix-instantiate --parse <file>`
2. Targeted evals: `nix eval .#nixosConfigurations.<HOST>.config.<option>` (also
   `homeManagerModules` renders, rendered artifacts under
   `nix eval ... config.system.build.toplevel.drvPath`)
3. Rendered-artifact checks: read generated files out of evaluated derivations
4. Whole flake: `nix flake check --impure`

Automated via Nix module `modules/verify.nix` (replaces the former `scripts/verify.sh`):

```sh
nix flake check --impure              # all gates as checks: parse, eval-pure, hardware, fmt, verify
nix run .#verify                      # same gates, run outside sandbox so impure hardware sees real /etc/nixos
nix run .#verify -- --host ASAHI      # only ASAHI (also --hosts, --system, --systems)
nix run .#verify -- --system aarch64-linux  # only aarch64-linux hosts
nix build .#checks.aarch64-linux.verify-parse     # single gate
nix build .#checks.aarch64-linux.verify-hardware  # hardware gate only
```

Gate 3 is the `hardwareFromMachine` gate from `modules/system/core/default.nix`:
on the native machine `--impure` must consume `/etc/nixos/hardware-configuration.nix`
(no placeholder warning, `fileSystems."/"` is `by-uuid` not `by-label`);
cross-machine evals must stay placeholder. The Nix module auto-detects
`currentSystem` and fails with the fix (`sudo rm /etc/nixos` if dangling
symlink, then restore from `/etc/nixos.backup.*` or `nixos-generate-config`)
when the gate is violated. In CI/sandbox (`CI=1` or `NIX_BUILD_TOP`) placeholder
is expected for all hosts.


CI (`.github/workflows/`) runs a changed-file nixfmt check, an eval matrix over both
hosts, and a weekly flake-lock bump.

## Known boundaries

- **hardware-configuration.nix stays out of the repo by design** — root/boot come from the
  machine's `/etc/nixos/hardware-configuration.nix` at deploy time (see Rebuild above).
- **Cross-machine evaluation** shows a `hardwareFromMachine … placeholder root filesystem`
  warning; that is the documented boundary above, not a bug.
- **Asahi inputs must follow nixpkgs** (`inputs.nixpkgs.follows = "nixpkgs"`): apple-silicon
  support modules inject packages into host configs, and without the follow they resolve
  against the input's own eval system and break `ASAHI` evals from other machines (#16).
- **The dux inputs are consumed for their modules, never their packages.** `dms`,
  `dms-greeter`, `dsearch` and `dcalendar` are locked without a `nixpkgs` follow,
  and dux publishes no binary cache. Referencing
  `inputs.dms.packages.<system>.default` would therefore both pull a second
  nixpkgs into the eval and change nothing a cache could substitute; the feature
  modules leave `package` at the upstream default instead, which
  `mkModuleWithDmsPkgs` builds from the *consumer's* pkgs — the same quickshell
  the shell runs against. Names matter too: upstream's options are
  `programs.dank-material-shell`, `programs.dms-greeter`, `programs.dsearch` and
  `programs.dank-calendar`, none of which match this repo's feature names.
- **The `determinate` input must not follow nixpkgs**: upstream builds
  Determinate Nix and `determinate-nixd` against its own locked
  nixpkgs-weekly and publishes them to `install.determinate.systems` (in both
  substituter lists, with the `cache.flakehub.com-3` key); a follow changes
  the store paths and every build becomes a local Nix compile. Only its
  `nixosModules.default` is consumed (by `features/determinate`, imported by
  `core`), and the generated `nix.conf` is retargeted to `nix.custom.conf`
  under the nixd-managed main file — see `modules/features/determinate/AGENTS.md`.
- **Noctalia inputs must not follow nixpkgs** (#179): upstream builds the shell
  and the greeter against its own locked nixpkgs and publishes them to
  `noctalia.cachix.org`. A follow changes every store path, so Nix substitutes
  nothing and compiles both packages locally. The shell tracks the upstream
  `cachix` branch, which always points at the newest cached commit; the greeter
  tracks `main`, so a bump to a commit CI has not built yet costs one local build.
- **`nixos-hardware` follows nixpkgs but has no tags, so the lock is the only
  pin.** Upstream publishes no releases, so `nix flake update` moves the rev and
  can change what an already-applied profile sets. After every bump, re-read the
  upstream `common/` tree and re-check the rejected rows in
  `modules/system/hardware-profiles/AGENTS.md` — a new `common-*` profile can
  invalidate a rejection. The registry (`flake.nixosHardwareProfiles`) is the
  only place a profile becomes applicable, so a bad upstream change reaches a
  host only through a key that host already names.
- **Asahi bootchain builds locally**: nix-community/nixos-apple-silicon publish no
  binary cache for linux-asahi/uboot-asahi/m1n1 (`nixos-apple-silicon.cachix.org`
  covers everything else), so every `asahi` input bump rebuilds the ~4 heavy
  bootchain derivations on the Mac (issue #73). Plan for it: reboot after a
  bump (`/run/reboot-required` banner, issue #72) and follow the rescue
  runbook in `modules/hosts/ASAHI/RESCUE.md` when rolling back.
