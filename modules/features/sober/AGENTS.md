# sober - Roblox Player on NIXPC

## Purpose
Install [Sober](https://sober.vinegarhq.org/) (`org.vinegarhq.Sober`), the Roblox Player client built on Roblox's Android runtime, as a declarative Flatpak. The `gaming` bundle imports `flake.nixosModules.sober`, so importing that bundle is the enable switch on NIXPC. Sober plays experiences only; Roblox Studio belongs to `features/vinegar`.

## Ownership
- `default.nix` - the NixOS module only.

## Local Contracts
- **x86_64-linux only.** Flathub publishes `org.vinegarhq.Sober` for `x86_64` on the stable and beta channels. Upstream has no ARM64 build (`vinegarhq/sober#1221`, and the FAQ states there is no ARM support). The `lib.optionals pkgs.stdenv.hostPlatform.isx86_64` guard keeps the app id out of any other host's list. Never add Sober to a shared list or to `flatpakAsahi`.
- **`flatpakCommon` is imported here.** This feature imports `self.nixosModules.flatpakCommon` itself, so importing `sober` alone enables the Flatpak service, weekly updates and the portal stack. The app list merges with `flatpakNixpc`'s list through the `listOf str` option; `flatpak` no longer owns the Sober id.
- **No Nix-owned config or package pin.** Sober downloads its Roblox APK on first launch and keeps its data under `~/.var/app/org.vinegarhq.Sober`. Do not declare files there, vendor an AppImage or add a flake input. Updates arrive through `services.flatpak`'s weekly updater; bump nothing here.
- **Sober is not Roblox Studio.** The FAQ points Studio users at Vinegar. Keep Studio support in `features/vinegar` instead of adding a Studio mode here.

## Work Guidance
- Edit only the app id when moving channels or packages. A Flatpak the remote does not carry for the host arch makes `flatpak-managed-install.service` exit 1 and aborts `switch-to-configuration` with status 4.
- The first launch is interactive: Sober prompts to install Roblox. `nix eval` only proves the app id is in the NixOS configuration.

## Verification
```sh
nix-instantiate --parse modules/features/sober/default.nix
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.services.flatpak.packages'
nix eval --impure --json '.#nixosConfigurations.ASAHI.config.services.flatpak.packages'
nix flake check --impure
```
The NIXPC list must contain `org.vinegarhq.Sober` exactly once. The ASAHI list must not contain it.

## Child DOX Index
None.
