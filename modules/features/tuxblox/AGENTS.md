# tuxblox - Roblox Player and Studio on NIXPC

## Purpose
Install [TuxBlox](https://tuxblox.net/) from its pinned Flatpak bundle for Roblox Player and Roblox Studio. The `gaming` bundle imports `flake.nixosModules.tuxblox`, so importing that bundle is the enable switch on NIXPC. The feature also installs `tuxblox-studio-mcp`, the gateway that gives MCP clients Roblox Studio's built-in MCP server.

## Ownership
- `default.nix` - the NixOS module (pinned Flatpak bundle record, `flatpakCommon` import, MCP wrapper package).
- `tuxblox-studio-mcp` - built by the feature and installed in `environment.systemPackages`; it runs the gateway inside the Flatpak sandbox.
- MCP client entries live in `modules/features/opencode/home/opencode.json` and `modules/features/pi-coding-agent/home/agent/mcp.json`. Those features own the client config files; this feature owns the command they call.

## Local Contracts
- **x86_64-linux only.** Upstream's Flatpak carries 32-bit i386 runtime extensions and runs only on x86_64. The `lib.optionals pkgs.stdenv.hostPlatform.isx86_64` gates keep the bundle and wrapper off ASAHI even if the module is ever imported there. Never move it out of `gaming` or add it to a shared host list.
- **The Flatpak is a pinned release bundle, not the upstream remote.** `net.tuxblox.TuxBlox` has no Flathub listing, and upstream's own `tuxblox` remote defaults to stable. Stable 3.12.15.4 runs Studio only. Release 4.0.16.1 is the current experimental bundle with Roblox Player support. Bump `version`, `bundleUrl` and `bundleSha256` together from the GitHub release asset; keep the branch in `channel` aligned with the bundle's branch (`flatpak info net.tuxblox.TuxBlox` shows it). The pinned bundle record replaces its appId string, so `net.tuxblox.TuxBlox` must never also be in a bare-id list.
- **`flatpakCommon` is imported here.** Importing `tuxblox` alone enables the Flatpak service, weekly updates and the portal stack. The pinned bundle installs through `nix-flatpak`; the Flatpak-managed weekly updater does not upgrade a pinned bundle, so updates arrive by bumping the pin.
- **The i386 runtime extension is declared beside the bundle.** TuxBlox's Flatpak manifest declares `org.freedesktop.Platform.Compat.i386` version `26.08` for its 32-bit compatibility layer and Roblox's `StudioMCP.exe`, but the app bundle does not carry it and Flatpak does not auto-install an extension from Flathub for a bundle installed from a separate origin. `services.flatpak.packages` therefore names `org.freedesktop.Platform.Compat.i386/x86_64/26.08` explicitly. `nix-flatpak` can install and update runtime refs, but removing the ref from the feature leaves the runtime installed (nix-flatpak issue #194); check `flatpak list --runtime` after removing TuxBlox. The upstream `GL32` extension point is left at its `no-autodownload: true` setting; Studio and Player render through the 64-bit runtime and only the 32-bit helper/MCP path depends on this extension.
- **Roblox runs inside the Flatpak sandbox and keeps all state there.** TuxBlox and Roblox write `~/.var/app/net.tuxblox.TuxBlox/data/tuxblox` (runtime, logs, settings) and install Roblox on the first launch from the launcher's Home tab. Do not create or rewrite those files in Nix. Do not run upstream's `curl ... | bash` installer or its AppImage; the pinned Flatpak is the only channel.
- **The MCP path goes through `tuxblox-studio-mcp`, never the binary upstream exports.** Upstream's `~/.var/app/net.tuxblox.TuxBlox/data/tuxblox/studio-mcp` copy cannot execute on NixOS outside the sandbox: it carries the generic PT_INTERP (NixOS stub-ld) and its `compat` target is `/app/tuxblox/compat`, which exists only inside the Flatpak mount namespace. `tuxblox-studio-mcp` runs `/app/tuxblox/studio-mcp` with `TUXBLOX_ROOT="$HOME/.var/app/net.tuxblox.TuxBlox/data/tuxblox"` inside `flatpak run`. The 4.0.16.1 bundle's branch is `experimental`; pass `//<channel>` explicitly so another installed branch cannot shadow it. Keep `exec` before `flatpak run`: without it the shell can hold the stdio pipe open and MCP clients hang on startup. Changing the command means updating both MCP config files and their `AGENTS.md` contracts together.
- **Studio MCP still needs Roblox's own server.** Follow Roblox's Studio MCP setup in Studio under TuxBlox (create.roblox.com/docs/studio/mcp), keep Studio open with a place loaded, and enable Studio as an MCP server. TuxBlox's gateway only bridges the client to Roblox's `StudioMCP.exe`; it does not install that server.

## Work Guidance
- To bump: read the new GitHub release's Flatpak asset digest, convert the hex digest to SRI with `nix hash convert --hash-algo sha256 --to sri <hex>`, and update `version`, `bundleUrl`, `bundleSha256` and the release branch in `channel` together. Check the release is not missing Player support before moving off `experimental`.
- Test the wrapper against an installed Flatpak with `tuxblox-studio-mcp --version`; it must print the release line with the `studio-mcp` component version. A full MCP handshake needs Roblox Studio running under TuxBlox on NIXPC with its MCP server enabled.
- The Flatpak bundle's runtime is `org.gnome.Platform/x86_64/51` from Flathub; the app also declares 32-bit compatibility extensions. Do not add extra library packages to the host to work around Flatpak runtime errors; fix the bundle/runtime selection instead.
- Never run the Flatpak launcher as root. TuxBlox refuses root by design and keeps its files under the user's home.

## Verification
```sh
nix-instantiate --parse modules/features/tuxblox/default.nix
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.services.flatpak.packages'
nix eval --impure --json '.#nixosConfigurations.ASAHI.config.services.flatpak.packages'
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.environment.systemPackages' --apply 'ps: map (p: p.name or "") ps'
nix flake check --impure
```
The NIXPC Flatpak list must contain `net.tuxblox.TuxBlox` exactly once and `org.freedesktop.Platform.Compat.i386/x86_64/26.08`, while the ASAHI list must contain neither. The NIXPC package list must contain `tuxblox-studio-mcp`. Eval proves the bundle record and wrapper are wired, not that the host can launch Roblox: after a switch run `flatpak info net.tuxblox.TuxBlox` and `flatpak run net.tuxblox.TuxBlox//experimental --version`, then launch TuxBlox from the menu and install Roblox Studio/Player there.

## Child DOX Index
None.
