# nixpc-desktop — NIXPC-only desktop bundle

## Purpose
The x86_64 (NIXPC) desktop bundle: GPU/Mango tuning env, the per-user desktop programs, and host-specific browser and media flags that have no meaning on ASAHI.

## Ownership
`default.nix` only. Exports `flake.nixosModules.nixpcDesktop` (GPU session env, the mpv video defaults) and `flake.homeManagerModules.nixpcDesktop` (the per-user programs and browser flags); import is enabling. Everything in here is NIXPC-scoped by construction — a value that only makes sense on this host's NVIDIA/wlroots/Mango stack does not belong in a shared `system/` or `features/` module.

## Local Contracts
- **Vulkan MUST stay disabled for Helium on this host.** Helium is Chromium under native Wayland (its package wrapper's `--ozone-platform-hint=auto` selects Wayland in the session): Chromium refuses Vulkan there, the GPU process logs `'--ozone-platform=wayland' is not compatible with Vulkan. Consider switching to '--ozone-platform=x11' or disabling Vulkan` (`ui/ozone/platform/wayland/gpu/wayland_surface_factory.cc`) and the window is mapped but never painted. The failure is silent from the user's side — the browser process, GPU process, and all renderers stay alive, `mango` lists a normal `helium` toplevel, and the zygote errors in the launching terminal are a *different*, benign thing. What you see is a transparent rectangle with the desktop showing through, or uninitialised garbage after any resize that forces a new buffer.
- **The disable is load-bearing, not a counterpart to an enable.** Chromium auto-enables Vulkan when it detects the NVIDIA ICD, so dropping the `--enable-features=Vulkan,…` line is not sufficient on its own; `--disable-features` must name `Vulkan`, `VulkanFromANGLE`, and `DefaultANGLEVulkan`. Verified by A/B: same binary, same fresh profile, same `--ozone-platform=wayland` — GPU-on with Vulkan allowed renders garbage, GPU-on with Vulkan disabled renders correctly.
- **Only the last `--enable-features`/`--disable-features` occurrence reaches Chromium.** Helium's package adds no `--disable-features` default to repeat, but its wrapper adds a conditional `--enable-features=WaylandWindowDecorations` — so the helium block here carries no `--enable-features` line at all (see `features/helium/AGENTS.md`).
- **The generic Chromium ozone flag lives in `features/helium`'s package wrapper** (its conditional `--ozone-platform-hint=auto` — see `features/helium/AGENTS.md`). This module adds only the NIXPC-specific tuning. `commandLineArgs` lists merge across modules, which is how the entry's flags combine; a flag added here must be checked against everything `features/helium` and the package contribute.
- **Do not "fix" a blank Helium window by reaching for `--disable-gpu`.** It masks the real contract by turning off hardware acceleration entirely. The Vulkan disable alone restores correct rendering with the GPU still active.
- **The residual Vulkan error line is expected.** Once Vulkan is disabled the GPU process still logs that same `ERROR` line while probing the driver. It is not a regression signal, and rendering is correct — judge by the window's pixels, not by the absence of that line.
- **mpv is the default video player, pinned on the NixOS half.** `xdg.mime.defaultApplications` maps every `video/*` type (plus the video-container `application/*` types) that mpv's own `mpv.desktop` claims to `mpv.desktop` — 45 types at the time of writing, kept in step with that `MimeType=` list. The NixOS half is the channel on purpose, matching `features/nautilus`: it renders `/etc/xdg/mimeapps.list`, so the hand-set per-user `~/.config/mimeapps.list` (Helium for http/https/text/html, …) keeps winning where it speaks and is not taken over by a Home Manager `xdg.mime` symlink. VLC stays installed in the HM half but is the default for nothing; audio types are deliberately not pinned, so this makes mpv the *video* default only, not the audio one. Before this pin, `xdg-mime query default video/mp4` already resolved to mpv implicitly (first claimant in the data dirs) — the pin makes it declarative instead of order-dependent.

## Work Guidance
- To re-verify a Helium flag change without a rebuild, bypass the generated per-user wrapper, which hardcodes the injected flags: use `nix run .#helium -- <flags> --user-data-dir=/tmp/...` with an explicit `--user-data-dir`. Passing extra flags to `helium` on PATH does **not** override the injected ones — the wrapper appends its own and they win.
- Inspect compositor-side window state with `wlrctl toplevel list` and Mango's `mmsg`. `mmsg` needs `MANGO_INSTANCE_SIGNATURE`, which the compositor sets *after* `exec` and so is absent from `/proc/<pid>/environ`; the value is the socket path, `/run/user/$UID/mango-<pid>.sock`.
- Screenshot to judge rendering: `grim` captures the whole 5760×1080 three-monitor layout, so confirm which output a window landed on before concluding it is blank.

## Verification
- `nix-instantiate --parse modules/features/nixpc-desktop/default.nix`
- `nix eval --impure --json .#nixosConfigurations.NIXPC.config.home-manager.users.davr.programs.helium.commandLineArgs` — Helium's merged list; the Vulkan disable must be present and no `--enable-features` may appear.
- A GPU-path change is only proven by a rendered frame, not by eval or by a clean log. See Work Guidance.

## Child DOX Index
- None — single `default.nix`.
