# motrix feature — Motrix desktop download manager on NIXPC.
#
# `pkgs.motrix` is nixpkgs' `appimageTools.wrapType2` repack of upstream's
# Motrix AppImage (1.8.19 at landing, x86_64-linux only): a self-contained
# Electron GUI that bundles and spawns its own aria2c engine
# (`resources/engine/aria2c`, 1.36.0 at landing) as the login user, RPC on
# port 16800. Unlike the previous AriaNg Native setup there is no NixOS
# daemon to configure: Motrix manages its engine itself, downloads land as
# the user who launched it, and there is no GUI-side secret to paste into
# Electron LevelDB — Motrix keeps its settings in a plain JSON file
# (`~/.config/Motrix/system.json`, electron-store) that this feature seeds.
#
# What this feature owns:
#   - the GUI package, plus `pkgs.aria2` for hand-run `aria2c` one-shots
#     (a separate, daemon-less use; the bundled engine binary is buried in
#     the AppImage contents and is not on PATH);
#   - the download directory /mnt/2tb-storage/downloads, provisioned
#     davr-owned at switch time, only when the disk is mounted;
#   - the RPC token file ~/.local/state/aria2/rpc-secret (provisioned once,
#     as under the old ariang feature) and its seeding into Motrix's
#     `system.json` together with `dir`, merged set-if-absent-or-default
#     while Motrix is closed, so first launch and profile resets need no
#     GUI setup and deliberate GUI changes persist;
#   - importing this NixOS module is the enable switch: it injects the
#     home-manager half through `home-manager.sharedModules`, so ASAHI
#     never reaches either package.
{
  self,
  ...
}:
let
  # Downloads live on the 2 TB storage disk (~/2tb-storage/downloads in a
  # shell), not in ~/Downloads on the root NVMe — the same placement the
  # ariang feature used, now owned by the login user because the Motrix
  # engine runs as the login user.
  downloadDir = "/mnt/2tb-storage/downloads";

  # Kept at the ariang feature's path: the token this file holds is still
  # the aria2 RPC secret, now seeded into Motrix's system.json instead of
  # a daemon conf. Generated once, never rotated by a switch.
  rpcSecretRelPath = ".local/state/aria2/rpc-secret";

  downloadMount = "/mnt/2tb-storage";
in
{
  # Home-manager half: the GUI, the hand-run aria2c, and the system.json
  # seeder as an activation step.
  flake.homeManagerModules.motrix =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      homeDir = config.home.homeDirectory;
      systemJson = "${homeDir}/.config/Motrix/system.json";
      rpcSecretFile = "${homeDir}/${rpcSecretRelPath}";

      # Merge `dir` and `rpc-secret` into Motrix's app-owned system.json:
      #   - `dir` is set when absent/empty or still Motrix's own default
      #     (the user's home directory); a deliberate GUI change to any
      #     other path is left alone;
      #   - `rpc-secret` is set when absent/empty and a token file exists;
      #     a deliberate GUI change is likewise left alone.
      # Skips (warns, exits 0) while Motrix is running: electron-store
      # would rewrite the file from its in-memory config afterwards.
      # Idempotent; the result is chmod 0600 because it now holds a token.
      seedConfig = pkgs.writeShellApplication {
        name = "motrix-seed-config";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
          pkgs.procps
        ];
        text = ''
          config_file=${systemJson}
          token_file=${rpcSecretFile}
          if pgrep -u "$(id -un)" -x motrix >/dev/null 2>&1; then
            echo "motrix-seed-config: Motrix is running; skipping seeding until it is closed" >&2
            exit 0
          fi
          token=""
          if [ -f "$token_file" ]; then
            token="$(tr -d '[:space:]' < "$token_file")"
          fi
          if [ ! -f "$config_file" ]; then
            install -d -m 0700 "$(dirname "$config_file")"
            jq -n --arg dir "${downloadDir}" --arg secret "$token" '{dir: $dir, "rpc-secret": $secret}' > "$config_file.tmp"
            chmod 0600 "$config_file.tmp"
            mv "$config_file.tmp" "$config_file"
            exit 0
          fi
          tmp="$(mktemp)"
          jq --arg dir "${downloadDir}" --arg secret "$token" --arg home "$HOME" '(if (.dir // "") == "" or .dir == $home then .dir = $dir else . end) | (if ((."rpc-secret" // "") == "") and $secret != "" then ."rpc-secret" = $secret else . end)' "$config_file" > "$tmp"
          chmod 0600 "$tmp"
          mv "$tmp" "$config_file"
        '';
      };
    in
    {
      home.packages = [
        pkgs.motrix
        pkgs.aria2
      ];

      home.activation.motrixConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        ${seedConfig}/bin/motrix-seed-config
      '';
    };

  # NixOS half: imports the home-manager half, provisions the RPC token
  # file before services start, and owns the download directory. No
  # `services.aria2` daemon: Motrix spawns and supervises its bundled
  # engine itself.
  flake.nixosModules.motrix =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      inherit (config.dendritic) userName;
      user = config.users.users.${userName};

      rpcSecretFile = "${user.home}/${rpcSecretRelPath}";

      # Idempotent provisioner (the old ariang feature's, renamed):
      # generate the token once, never rotate it on a switch.
      rpcSecretProvision = pkgs.writeShellApplication {
        name = "motrix-rpc-secret";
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
          echo "created $secret_file. It seeds Motrix's rpc-secret at activation." >&2
        '';
      };

      # The download directory is davr-owned (the Motrix engine runs as
      # the login user), created/re-owned at switch time. Guarded on the
      # exact mountpoint being mounted: with the disk absent the script
      # skips instead of creating the path on the root filesystem under
      # the mount point.
      downloadDirProvision = pkgs.writeShellApplication {
        name = "motrix-download-dir";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.util-linux
        ];
        text = ''
          if findmnt -no TARGET ${downloadMount} >/dev/null 2>&1; then
            install -d -o ${userName} -g ${user.group} -m 0775 ${downloadDir}
          else
            echo "motrix-download-dir: ${downloadMount} is not mounted; skipping" >&2
          fi
        '';
      };
    in
    {
      config = {
        # Importing this module is the whole enable switch, GUI included.
        home-manager.sharedModules = [ self.homeManagerModules.motrix ];

        # Provision the RPC secret before the home-manager seeder reads
        # it. Runs after `users`/`groups` exist.
        system.activationScripts.motrixRpcSecret = lib.stringAfter [ "users" ] ''
          ${rpcSecretProvision}/bin/motrix-rpc-secret
        '';

        system.activationScripts.motrixDownloadDir = lib.stringAfter [ "users" ] ''
          ${downloadDirProvision}/bin/motrix-download-dir
        '';
      };
    };
}
