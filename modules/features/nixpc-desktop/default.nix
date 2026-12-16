# NIXPC desktop application suite, ported from
# ~/.config/home-manager-v3/config/nixpc-config.nix (issue #25).
#
# Opt in from a host's `home-manager.users.<name>.imports`:
#   imports = [ self.homeManagerModules.nixpcDesktop ];
# and from a host (NIXPC does):
#   imports = [ self.nixosModules.nixpcDesktop ];
#
# Deliberately NOT here (covered elsewhere or consciously dropped):
#   - udiskie/wl-clipboard-rs/brightnessctl/swaylock -> mango;
#     grim/slurp -> mango (screenshot bindings) + computer-use;
#     notifications -> noctalia daemon (dunst dropped, issue #112)
#   - playerctl/pavucontrol -> audio;  libnotify -> core
#   - eza/bat/zoxide/fzf/fastfetch/lazygit -> fish;  direnv/git -> programming
#   - ghostty, nvim, brave, helium -> their own features
#   - ddcutil -> noctalia (the shell owns monitor brightness, issue #168)
#   - swaybg + waybar configs -> dropped outright (#28)
#   - gaming tools (lutris/mangohud/gamescope/protonup-qt/wine/winetricks/
#     vulkan tools/nvidia-vaapi-driver) -> gaming-tools feature (#26)
#
# Session variables are NVIDIA/Wayland host-scoped and only make sense on
# this machine — that is why they live here rather than waylandBase.
# Delivery is split (homeless-dotfiles policy #93, issue #95):
#   - NixOS side: `environment.sessionVariables` reaches login shells,
#     systemd user units and the session-root compositor.
#   - Compositor spawns: the greeter-spawned mango never sources profiles
#     (issue #86 pattern), so the same vars are ALSO registered in the
#     mango feature's `settings.env` — the only channel spawn_shell children
#     inherit.
{ ... }: {
  # NixOS side: NVIDIA/Wayland GPU env for this host.
  flake.nixosModules.nixpcDesktop =
    { lib, ... }:
    {
      environment.sessionVariables = {
        GBM_BACKEND = "nvidia-drm";
        __GLX_VENDOR_LIBRARY_NAME = "nvidia";
        LIBVA_DRIVER_NAME = "nvidia";
        WLR_NO_HARDWARE_CURSORS = "1";
        WLR_RENDERER_ALLOW_SOFTWARE = "1";
        SDL_VIDEODRIVER = "wayland,x11";
        STEAM_USE_DYNAMIC_VGUI = "1";
      };

      # mpv is this host's default video player. The HM half below installs
      # mpv (and VLC, which stays installed but is default for nothing).
      # This is the NixOS half on purpose, matching `nautilus`: it renders
      # /etc/xdg/mimeapps.list, so the per-user ~/.config/mimeapps.list
      # keeps winning where it speaks and is not taken over by HM.
      # Only the video MIME types mpv's own mpv.desktop claims are pinned;
      # audio types are deliberately left alone. Keep this list in step
      # with `MimeType=` in mpv.desktop when mpv's set changes.
      xdg.mime.defaultApplications = lib.genAttrs [
        "application/mxf"
        "application/vnd.ms-asf"
        "application/x-extension-mp4"
        "application/x-matroska"
        "application/x-ogm"
        "application/x-ogm-video"
        "video/3gp"
        "video/3gpp"
        "video/3gpp2"
        "video/avi"
        "video/divx"
        "video/dv"
        "video/fli"
        "video/flv"
        "video/mkv"
        "video/mp2t"
        "video/mp4"
        "video/mp4v-es"
        "video/mpeg"
        "video/msvideo"
        "video/ogg"
        "video/quicktime"
        "video/vnd.avi"
        "video/vnd.divx"
        "video/vnd.mpegurl"
        "video/vnd.rn-realvideo"
        "video/webm"
        "video/x-avi"
        "video/x-flc"
        "video/x-flic"
        "video/x-flv"
        "video/x-m4v"
        "video/x-matroska"
        "video/x-mpeg2"
        "video/x-mpeg3"
        "video/x-ms-afs"
        "video/x-ms-asf"
        "video/x-msvideo"
        "video/x-ms-wmv"
        "video/x-ms-wmx"
        "video/x-ms-wvxvideo"
        "video/x-ogm"
        "video/x-ogm+ogg"
        "video/x-theora"
        "video/x-theora+ogg"
      ] (_: [ "mpv.desktop" ]);
    };

  # Home-manager feature module. Import IS enabling.
  flake.homeManagerModules.nixpcDesktop =
    {
      pkgs,
      ...
    }:
    {
      # NVIDIA/Wayland GPU tuning for Brave on this host; `enable` and the
      # generic --ozone-platform=wayland flag live in the brave feature.
      # commandLineArgs lists merge across modules, so the two combine.
      #
      # Vulkan MUST stay off on this host. Chromium rejects it outright
      # under native Wayland — its GPU process logs
      #   '--ozone-platform=wayland' is not compatible with Vulkan
      # and the window is mapped but never painted: a transparent box
      # showing the desktop through it, or uninitialised garbage after
      # a resize. This is not cosmetic; it is the whole window surface.
      # It also auto-enables Vulkan when it sees the NVIDIA ICD, so the
      # disable below is load-bearing, not a counterpart to an enable.
      # Only the last --disable-features occurrence reaches Chromium,
      # so this one must repeat the package defaults it wants to keep
      # (OutdatedBuildDetector, UseChromeOSDirectVideoDecoder).
      programs.brave.commandLineArgs = [
        "--enable-features=UseOzonePlatform"
        "--disable-features=OutdatedBuildDetector,UseChromeOSDirectVideoDecoder,Vulkan,VulkanFromANGLE,DefaultANGLEVulkan"
        "--enable-gpu-rasterization"
        "--ignore-gpu-blocklist"
      ];

      # Same NVIDIA/Wayland contract for Helium (also Chromium): the
      # package wrapper enables native Wayland via
      # --ozone-platform-hint=auto when NIXOS_OZONE_WL + WAYLAND_DISPLAY
      # are set, so Vulkan must stay off here too or the window maps but
      # never paints. No --enable-features line: only the last one reaches
      # Chromium, and it would clobber the wrapper's conditional
      # WaylandWindowDecorations. Unlike Brave, the helium package adds
      # no --disable-features default to repeat — this is the only one.
      # See features/helium/AGENTS.md and this feature's AGENTS.md.
      programs.helium.commandLineArgs = [
        "--disable-features=Vulkan,VulkanFromANGLE,DefaultANGLEVulkan"
        "--enable-gpu-rasterization"
        "--ignore-gpu-blocklist"
      ];

      home.packages = with pkgs; [
        firefox
        mpv
        vlc
        spotify
        ncpamixer
        pamixer
        mission-center
        lm_sensors
        btop
        gnome-disk-utility
        wob
        syshud
        nwg-look
        nerd-fonts.droid-sans-mono
        nerd-fonts.monofur
        stremio-linux-shell
      ];
    };
}
