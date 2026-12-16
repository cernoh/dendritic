# printing — CUPS printing capability for both hosts

## Purpose

Enables a complete printing stack on NIXPC and ASAHI: socket-activated CUPS
(`/run/cups/cups.sock` + `127.0.0.1:631`) with IPP Everywhere/AirPrint
driverless support, Avahi mDNS discovery, a cross-architecture driver set, and
`system-config-printer`/`cups-pk-helper` admin tools. Both hosts import this
feature directly (`hosts/NIXPC/default.nix`, `hosts/ASAHI/default.nix`); import
IS enabling.

It configures capability, never a printer: no queue, PPD, printer model, or
host is named here. Printing only — `hardware.sane`/scanning stays off.

## Ownership

- `default.nix` — the feature; the only file in this directory.
- `modules/system/portals` — owns the portal stack including the Print backend
  route; this feature does not add portal config.

## Local Contracts

- **Discovery uses `services.avahi.nssmdns4`, not `nssmdns`/`nssmdns6`.** This
  pinned nixpkgs renamed `nssmdns` to `nssmdns4` and also offers `nssmdns6` and
  `nssmdnsFull`. `nssmdns4` enables the minimal mDNS NSS module for `.local`
  hostnames (e.g. `printer.local`); IPv6 mDNS stays off because most responders
  register IPv4 only and IPv6 lookups add long timeouts, and `nssmdnsFull` stays
  off for its 5-second failed-reverse-lookup delay. `services.printing.browsed.enable`
  is set explicitly to `true` (nixpkgs defaults it to `services.avahi.enable`)
  so `cups-browsed` discovers remote LAN IPP/AirPrint queues.
- **Firewall default: local CUPS, open Avahi discovery, no inbound CUPS.** CUPS
  listens on `localhost:631` and `/run/cups/cups.sock` only, so
  `services.printing.openFirewall = false`, `defaultShared = false`, and
  `browsing = false` keep local queues private and expose no CUPS port to the
  LAN. `services.avahi.openFirewall = true` allows UDP 5353 for mDNS discovery
  (nixpkgs default, named explicitly). Outbound CUPS → printer IPP traffic is
  stateful and needs no open inbound port.
- **Driver set is cross-arch and verified on both systems.** `gutenprint`,
  `hplip`, and `splix` (nixpkgs' example driver list) all evaluate on
  `x86_64-linux` and `aarch64-linux`; the printing module unconditionally adds
  `cups`, `cups-filters`, `libcupsfilters`, and `ghostscript`, and CUPS itself
  provides IPP Everywhere/AirPrint driverless printing. If a driver is added,
  verify its derivation on both architectures in the host eval — a package
  missing from either platform breaks that host's evaluation.
- **No extra group membership is required; do not duplicate one.** The nixpkgs
  printing module writes `SystemGroup root wheel lpadmin` to `cups-files.conf`,
  declares `lpadmin`, and adds a polkit rule granting members of `wheel`
  passwordless `cups-pk-helper` admin. The primary user is already in `wheel`
  (`system/core/user.nix`), so local admin (`system-config-printer`,
  `cups-pk-helper`, `@SYSTEM` operations) works without adding `lpadmin`. Job
  submission over the CUPS socket needs no group. `lp` is the device group SANE
  scanners use (`services/hardware/sane.nix` adds it) and is not a printing
  membership requirement; do not add it here.
- **The portal Print route is already present through `system/portals`.** The
  `xdg-desktop-portal-gtk` package installed by `wayland` → `portals` declares
  `org.freedesktop.impl.portal.Print`; the rendered `xdg.portal.config` leaves
  Print unpinned under `common.default = "*"` and `mango.default = "gtk"`, so a
  Mango session routes `org.freedesktop.portal.Print` to the GTK backend. Apps
  such as PhotoCraft therefore have two routes: direct IPP over
  `/run/cups/cups.sock`, or the desktop print portal. This feature configures
  neither app nor portal.
- **Admin tools are installed system-wide.** `system-config-printer` is not
  added by the nixpkgs module; it and `cups-pk-helper` are listed explicitly in
  `environment.systemPackages` so the GUI admin path does not depend on another
  module staying enabled. The printing module also installs `cups-pk-helper`
  when polkit is enabled (both hosts enable polkit through `wayland`), which is
  harmless duplication.

## Work Guidance

- Do not add a printer/queue/model here; printers are user state discovered at
  runtime. For declarative per-printer setup, use `hardware.printers` in a
  host-specific module instead of this shared capability feature.
- `nix fmt` covers this file like any other module.
- A brand-new feature directory is invisible to eval until tracked; use
  `git add -N modules/features/printing` before evaluating.
- Enable no scanner side: keep `hardware.sane` unset and leave `lp` group
  membership to the SANE feature if it is ever enabled.

## Verification

```sh
nix-instantiate --parse modules/features/printing/default.nix
nix eval --impure .#nixosConfigurations.NIXPC.config.services.printing.enable   # true
nix eval --impure .#nixosConfigurations.ASAHI.config.services.printing.enable    # true
nix eval --impure .#nixosConfigurations.NIXPC.config.services.avahi.nssmdns4     # true
nix eval --impure .#nixosConfigurations.ASAHI.config.services.avahi.nssmdns4     # true
nix eval --impure .#nixosConfigurations.NIXPC.config.services.printing.openFirewall   # false
nix eval --impure .#nixosConfigurations.ASAHI.config.services.avahi.openFirewall      # true
nix eval --impure --raw .#nixosConfigurations.ASAHI.config.system.build.toplevel.drvPath
nix run .#verify
```

A green eval proves option wiring and cross-arch derivations resolve; it does
not prove a discovered printer is reachable or that a job prints. On a live
host, check for discovered queues with `lpstat -v` / `lpinfo -v`, and
`systemctl status cups.socket avahi-daemon cups-browsed`.

## Child DOX Index

None.
