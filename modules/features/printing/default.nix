# printing — CUPS printing capability for both hosts.
#
# Capability, not a printer: no queue, model, or host is configured here.
# Importing this module enables CUPS (socket-activated on /run/cups/cups.sock
# and 127.0.0.1:631) with IPP Everywhere/AirPrint driverless support from
# cups + cups-filters, Avahi mDNS discovery (`nssmdns4` resolves `.local`
# printer names and cups-browsed discovers LAN IPP queues), the cross-arch
# driver set (gutenprint, hplip, splix), and the system-config-printer admin
# UI with cups-pk-helper.
#
# Security/firewall defaults: `services.printing.openFirewall` stays false and
# cupsd listens on localhost + its Unix socket only; local queues are not
# advertised (`defaultShared`/`browsing` stay false). Avahi's UDP 5353 stays
# open for LAN mDNS discovery, and outbound CUPS → printer IPP is stateful.
#
# Admin needs no extra group: the nixpkgs module writes
# `SystemGroup root wheel lpadmin`, the primary user is in `wheel`, and its
# cups-pk-helper polkit rule grants wheel printer admin. `lp` is the device
# group SANE scanners use; a printing-only host does not need it.
#
# xdg-desktop-portal's Print interface is already provided by
# xdg-desktop-portal-gtk from system/portals (routed by the `gtk` defaults);
# apps may print directly over IPP to /run/cups/cups.sock or through
# org.freedesktop.portal.Print.
#
# Imported by both hosts: hosts/NIXPC/default.nix and hosts/ASAHI/default.nix.
# Full rationale and verification live in this directory's AGENTS.md.
{ ... }:
{
  flake.nixosModules.printing =
    { pkgs, ... }:
    {
      services.printing = {
        enable = true;
        # gutenprint/hplip/splix all evaluate on x86_64-linux and aarch64-linux
        # (checked; the nixpkgs option's example list). cups, cups-filters,
        # libcupsfilters and ghostscript are added by the module, and CUPS
        # itself handles IPP Everywhere/AirPrint driverlessly.
        drivers = with pkgs; [
          gutenprint
          hplip
          splix
        ];
        # cupsd listens on localhost:631 and /run/cups/cups.sock only; no LAN
        # inbound exposure. Local queues are neither shared nor advertised.
        openFirewall = false;
        defaultShared = false;
        browsing = false;
        # Explicit: discovery of remote IPP/AirPrint printers through Avahi.
        # (nixpkgs defaults this to services.avahi.enable.)
        browsed.enable = true;
      };

      services.avahi = {
        enable = true;
        # This pinned nixpkgs renamed `nssmdns` to `nssmdns4` (plus
        # `nssmdns6`/`nssmdnsFull`). IPv4-only avoids IPv6 mDNS lookup delays.
        nssmdns4 = true;
        # UDP 5353 for mDNS discovery; nixpkgs default is true, named here so
        # the LAN-side firewall contract is explicit.
        openFirewall = true;
      };

      environment.systemPackages = with pkgs; [
        # Printer admin GUI; it drives CUPS through cups-pk-helper's polkit
        # mechanism (the printing module also installs cups-pk-helper when
        # polkit is enabled).
        system-config-printer
        cups-pk-helper
      ];
    };
}
