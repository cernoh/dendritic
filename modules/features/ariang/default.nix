# ariang feature — AriaNg Native desktop frontend plus its aria2 backend,
# on NIXPC.
#
# `pkgs.ariang-native` is nixpkgs' Electron wrapper for AriaNg Native
# (mayswind/AriaNg-Native): it does not depend on, bundle, or spawn aria2.
# AriaNg is only a frontend — it talks JSON-RPC/WebSocket to an aria2 daemon
# (by default http://127.0.0.1:6800/jsonrpc). Installing the GUI alone would
# therefore give it nothing to talk to, so this feature sets up aria2 with
# NixOS' own module, `services.aria2`
# (nixos/modules/services/networking/aria2.nix), beside the GUI:
#
#   - the system `aria2.service` daemon, RPC on the default loopback port
#     6800, authenticated by `services.aria2.rpcSecretFile` (see below);
#   - downloads in /mnt/2tb-storage/downloads — the 2 TB storage disk,
#     reached in a shell as ~/2tb-storage/downloads — never on the root NVMe;
#   - the login user in the `aria2` group, with a group-writable umask, so
#     daemon-owned downloads are manageable from the desktop;
#   - `RequiresMountsFor` on the download directory, so a missing disk stops
#     the daemon instead of letting it write onto the root filesystem under
#     the mount point (the paseo pattern).
#
# `services.aria2` has no default for `rpcSecretFile` and loads it as a
# systemd credential on every start, so the file must exist before the unit
# starts and must not live in the (world-readable) Nix store. The activation
# script below provisions it on first switch: a random token at
# ~/.local/state/aria2/rpc-secret, mode 0600, generated once and kept stable
# across switches (the paseo password-provision pattern). Paste that token
# into AriaNg's RPC settings once; see ./AGENTS.md.
#
# Enabled by the NIXPC host import only (`hosts/NIXPC`): the NixOS module is
# the enable switch and injects the home-manager half (the GUI packages)
# through `home-manager.sharedModules`, so ASAHI never reaches either daemon
# or package. Import IS enabling; there is no `enable` option.
{
  self,
  ...
}:
{
  # Home-manager half: the GUI and the matching CLI, for the user profile.
  # `pkgs.aria2` is also what the system service runs — the same store paths,
  # linked twice, which is cheap and keeps `aria2c` usable by hand.
  flake.homeManagerModules.ariang =
    {
      pkgs,
      ...
    }:
    {
      home.packages = [
        pkgs.ariang-native
        pkgs.aria2
      ];
    };

  # NixOS half: `services.aria2` plus the wiring it needs on this host.
  flake.nixosModules.ariang =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      inherit (config.dendritic) userName;
      user = config.users.users.${userName};

      # Downloads live on the 2 TB storage disk (~/2tb-storage/downloads in
      # a shell), not in ~/Downloads on the ext4 disk: that is the explicit
      # placement for this feature. The directory is created by the
      # module's own tmpfiles rule as aria2:aria2; the user reaches it
      # through the `aria2` group below.
      downloadDir = "/mnt/2tb-storage/downloads";

      # Outside the store, stable across switches, mode 0600 — see the
      # activation script. systemd (root) reads it as a credential before
      # dropping to the aria2 user, so the service never needs filesystem
      # access to the user's home beyond that load.
      rpcSecretFile = "${user.home}/.local/state/aria2/rpc-secret";

      # Idempotent provisioner, run by the activation script: generate the
      # token once, never rotate it on a switch.
      rpcSecretProvision = pkgs.writeShellApplication {
        name = "ariang-rpc-secret";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          secret_file=${rpcSecretFile}
          if [ -f "$secret_file" ]; then
            exit 0
          fi
          install -d -m 0700 -o ${userName} -g ${user.group} "$(dirname "$secret_file")"
          token="$(head -c 24 /dev/urandom | od -An -tx1 | tr -d '[:space:]')"
          (umask 077; printf '%s\n' "$token" > "$secret_file")
          chown ${userName}:${user.group} "$secret_file"
          chmod 0600 "$secret_file"
          echo "created $secret_file. Paste its contents into AriaNg's RPC secret setting." >&2
        '';
      };
    in
    {
      config = {
        # Importing this module is the whole enable switch, GUI included.
        home-manager.sharedModules = [ self.homeManagerModules.ariang ];

        # The module's downloads are aria2:aria2 0770 with files at the
        # service umask; group membership plus the 0002 umask below make
        # them readable and writable from the desktop session.
        users.users.${userName}.extraGroups = [ "aria2" ];

        services.aria2 = {
          enable = true;
          inherit rpcSecretFile;
          # Loopback RPC and the DHT port range stay out of the firewall:
          # nothing on the LAN can reach the RPC port, and the token is
          # defence in depth, not the only barrier. `openPorts = true`
          # would publish the RPC port on every interface.
          openPorts = false;
          serviceUMask = "0002";
          downloadDirPermission = "0770";

          settings = {
            dir = downloadDir;
            # Explicit where the defaults matter: RPC on aria2's/AriaNg's
            # shared default port, loopback only.
            enable-rpc = true;
            rpc-listen-port = 6800;
            rpc-listen-all = false;
            rpc-allow-origin-all = true;
            continue = true;
            # Session persistence in the module's /var/lib/aria2 home,
            # saved periodically as well as on exit.
            input-file = "/var/lib/aria2/aria2.session";
            save-session-interval = 60;
          };
        };

        # The download directory lives on the data disk; without this the
        # daemon would happily write to the root-filesystem directory under
        # the mount point when the disk is absent (paseo's rule).
        systemd.services.aria2.unitConfig.RequiresMountsFor = [ downloadDir ];

        # Provision the RPC secret before services (re)start: systemd loads
        # the credential file when the unit starts, so it cannot be created
        # by the unit's own ExecStartPre. Runs after `users`/`groups` exist.
        system.activationScripts.ariangRpcSecret = lib.stringAfter [ "users" ] ''
          ${rpcSecretProvision}/bin/ariang-rpc-secret
        '';
      };
    };
}
