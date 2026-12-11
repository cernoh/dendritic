# wfhelper

Packages [WFHelper](https://github.com/WFHelper/WFHelper), the Warframe
companion app, from its pinned upstream Linux AppImage. It installs the app and,
optionally, the host-wide `ptrace` setting its in-game features need.

- **Platform:** `x86_64-linux` only. Upstream publishes one Linux AppImage and
  no aarch64 build.
- **NixOS module:** `nixosModules.wfhelper`
- **Package:** `packages.<system>.wfhelper`
- **No overlay:** the package is read as `packages.<system>.wfhelper`, not as
  `pkgs.wfhelper` (that attribute is a different program).

## What you get

The package is built with the Nixpkgs
[`appimageTools`](https://nixos.org/manual/nixpkgs/stable/#sec-pkgs-appimageTools)
recipe:

- `appimageTools.extract` unpacks the AppImage's squashfs payload in the build
  sandbox (it reads the ELF section table, so the runtime stub is never
  executed) and rewrites the bundled `.desktop` entry to launch the wrapper.
- `appimageTools.wrapAppImage` runs the extracted tree inside a `buildFHSEnv`
  sandbox. No FUSE module or setuid helper is needed, and the AppImage is never
  patchelf'd.

The install provides `bin/wfhelper`, a rewritten `share/applications/wfhelper.desktop`,
and the bundled hicolor icon.

## Install the NixOS module

Import the module. There is no `enable` flag — importing **is** enabling.

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    dendritic = {
      url = "github:<owner>/dendritic";
      # Optional but recommended: build against your own nixpkgs.
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, dendritic, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        dendritic.nixosModules.wfhelper
        ./configuration.nix
      ];
    };
  };
}
```

The module adds two things:

```nix
environment.systemPackages = [ <this-flake>.packages.x86_64-linux.wfhelper ];
boot.kernel.sysctl."kernel.yama.ptrace_scope" = 0;
```

### The ptrace setting is host-wide

`kernel.yama.ptrace_scope = 0` relaxes ptrace for **every process on the
machine**, not just WFHelper. Upstream needs it for the "Read from the running
game" inventory source and for EE.log mission tracking; without it the app still
runs but those features fail. If you do not want a host-wide setting, install the
package directly instead of importing the module (below) or remove the sysctl in
your own configuration.

## Install only the package

If you want the app without the ptrace sysctl, skip the module and add the
package yourself:

```nix
{ inputs, pkgs, ... }:
{
  environment.systemPackages = [
    inputs.dendritic.packages.${pkgs.stdenv.hostPlatform.system}.wfhelper
  ];
}
```

Run it without installing it:

```sh
nix run github:<owner>/dendritic#wfhelper
```

## Runtime notes

- **Wayland overlays are best effort.** Wayland has no forced "above another
  window". On Steam, set Warframe's launch options to `PROTON_LOG=1 %command%`
  if you want overlays to appear immediately.
- **Portals and keyring are not part of this feature.** The feature assumes the
  host already provides a screencast portal (for example
  `xdg-desktop-portal-wlr` on a wlroots compositor) and a secret service such as
  GNOME Keyring for the warframe.market login.
- **No in-app updater wiring.** Do not run any upstream self-install or upgrade
  path; bump the pinned release instead (below).
- Config, tokens, and captured logs live in `$HOME`, outside the Nix store.

## Bumping the pinned release

`_wfhelper.pkg.nix` pins one release asset by SRI hash. To bump:

```sh
# 1. Download the new release asset.
curl -L -o WFHelper-<version>.AppImage \
  https://github.com/WFHelper/WFHelper/releases/download/v<version>/WFHelper-<version>.AppImage

# 2. Compute its hash.
nix hash file --sri WFHelper-<version>.AppImage

# 3. Update pinnedVersion and hash together in _wfhelper.pkg.nix.

# 4. Build and read the build-time checks.
nix build --no-link --print-out-paths .#packages.x86_64-linux.wfhelper
```

The build fails if the desktop `Exec` rewrite no longer matches or the icon is
missing, which catches a changed upstream layout. If the entry or icon layout
changed, update the `postExtract` rewrite and the `extraInstallCommands` paths
in the same change.

## Verification

From this repository:

```sh
nix-instantiate --parse modules/features/wfhelper/default.nix
nix-instantiate --parse modules/features/wfhelper/_wfhelper.pkg.nix
nix build --no-link --print-out-paths .#packages.x86_64-linux.wfhelper
nix flake check --impure
```

The build proves the pinned asset, the FHS wrapper, the rewritten menu entry, and
the bundled icon. It does not prove that the GUI starts, that overlays reach the
game, or that market login works — those need a running graphical session.
