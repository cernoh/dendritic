# MangoWM feature: the compositor session of both hosts (issue #245), ported
# from ~/.config/home-manager-v3/config/mango.nix, which NIXPC ran alone.
#
# Every fact about a machine lives in that machine's
# modules/hosts/<HOST>/_mango-settings.nix and arrives through the
# `dendritic.mango` options below:
#   monitorRule — the host's outputs (NIXPC's monitors and DP-3 projector, ASAHI's panel)
#   extraEnv    — the NVIDIA/Wayland GPU vars (NIXPC)
#   extraBinds  — the two-monitor tagmon binds (NIXPC)
#   gaps, borderWidth — the tuned layout values, which differ per host
#   xkbRulesLayout — the keymap the session loads (NIXPC gb, ASAHI us)
# The values left in `settings` are the ones the hosts share. Where the hosts
# differ, the default mirrors the niri session ASAHI ran before.
#
# `app_id`/`is_floating` inside window_rule were renamed from `appid`/`isfloating`
# at the same rev; `allow_csd` and `title` are unchanged. The window-rule key
# list is the `strcmp(key, "...")` chain in `src/config/option_defs.c` around
# line 1380; monitor_rule and tag_rule options came through the bump intact.
#
# The input's modules default `package` to their own build
# (packages.<system>.mango), so no overlay wiring is needed — unlike hm-v3,
# whose overlay only served unrelated pkgs.mangowm references.
#
# Homeless config (issue #97, policy #93): the whole settings render moved
# system-side. The config is evaluated into the store (validated at build
# time with `mango -c -p`), and the session root is packaged as a wrapper
# that launches mango with `-c <store config>` — no ~/.config/mango owned by
# a home-manager profile, no HM activation clock to reconcile.
#
# What stays out: the shell (a separate feature) and the terminal. Helper
# binaries the bindings/autostart invoke are system packages now. Shell-owned
# binds are NOT written here either — a feature that pipes into its own IPC
# API (the shell, a bar, a notification daemon) contributes them through
# `dendritic.mango.extraBinds`, so this file never names an application. The
# binds that used to call `noctalia msg …` moved to `features/dux` that way.
#
# NOTE on the settings lists below: the renderer emits every list element
# as a config line, so keep comments as Nix comments between elements and
# never inside the string values themselves.
#
# CONFIG KEYWORDS ARE mango's, NOT ours. Upstream renamed most of them to
# snake_case, and the `mango -c <file> -p` gate below rejects the whole build
# on a single unknown keyword, so a mangowm bump that renames anything fails
# the rebuild rather than degrading. What changed at rev 0fbfef4b:
#   monitorrule  -> monitor_rule      windowrule      -> window_rule
#   tagrule      -> tag_rule          exec-once       -> exec_once
#   numlockon    -> numlock_on        sloppyfocus     -> sloppy_focus
#   warpcursor   -> warp_cursor       borderpx        -> border_px
#   gappih       -> gap_inner_horizontal   gappiv     -> gap_inner_vertical
#   gappoh       -> gap_outer_horizontal   gappov     -> gap_outer_vertical
#   focuscolor   -> focus_color       bordercolor     -> border_color
#   urgentcolor  -> urgent_color      rootcolor       -> root_color
#   shadowscolor -> shadows_color
# `bind`, `bindl`, `bindml`, `mousebind`, `gesturebind`, `axisbind`, `env`,
# `xkb_rules_layout` and the trackpad/tap keys are prefix- or exact-matched
# upstream and came through the bump unaffected. The authoritative list is the
# `strcmp(key, "...")` chain in `src/config/option_defs.c`; after any bump,
# `grep -oP '(?<=strcmp\(key, ")[a-z0-9_-]+'` over it lists every accepted name.
{
  self,
  inputs,
  ...
}:
{
  flake.nixosModules.mango =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # This machine's facts, from its hosts/<HOST>/_mango-settings.nix
      # through the options declared at the end of this module.
      host = config.dendritic.mango;

      realMango = inputs.mangowm.packages.${pkgs.stdenv.hostPlatform.system}.mango;

      # Same renderer the mangowm HM module used, so the config text is
      # byte-identical for the settings (verified: diff rendered config
      # before/after, issue #97).
      toMango = (import "${inputs.mangowm}/nix/lib.nix" lib).toMango { };

      # Session-root autostart: replicating what the HM module's
      # autostart_sh wrapper did — import the session env into the systemd/
      # dbus user environment, start the session target, then the helpers.
      autostartSh = pkgs.writeShellScript "mango-autostart.sh" ''
        ${pkgs.dbus}/bin/dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE NIXOS_OZONE_WL XCURSOR_THEME XCURSOR_SIZE
        systemctl --user reset-failed
        systemctl --user start mango-session.target
        udiskie &
      '';

      # Mango caps a config value at 255 bytes and rejects the whole build past
      # it, and the full swaylock invocation with the sepia palette is 305.
      # Same shape as `autostartSh`: render the long command into the store
      # so the bind stays short. `swaylock-effects` (not plain swaylock — it
      # ignores the --effect-* flags) stays a system package, because the
      # script runs it by name through PATH.
      swaylockSh = pkgs.writeShellScript "mango-swaylock" ''
        exec swaylock-effects \
            --screenshots --clock --indicator \
            --indicator-radius 100 --indicator-thickness 7 \
            --effect-blur 7x5 --effect-vignette 0.5:0.5 \
            --ring-color ${self.scheme.palette.primary} \
            --key-hl-color ${self.scheme.palette.secondary} \
            --line-color ${self.scheme.palette.border} \
            --inside-color ${self.scheme.palette.shadow}e6 \
            --separator-color ${self.scheme.palette.outline} \
            --grace 2 --fade-in 0.2
      '';

      settings = {
        # Mango setenv()s these entries in-process; children of spawn_shell
        # inherit them, and that is the only channel that reaches a
        # greeter-spawned compositor — neither the session root nor spawn_shell
        # sources a profile (issue #86). The same vars also reach login shells
        # through environment.sessionVariables (issue #95). The host appends
        # its own entries (NIXPC: the NVIDIA/Wayland GPU vars) through
        # dendritic.mango.extraEnv.
        env = [
          # Name and size come from the retrosmart cursor feature, so the
          # compositor channel on both hosts names the same theme.
          "XCURSOR_SIZE,${toString self.retrosmartCursor.size}"
          "XCURSOR_THEME,${self.retrosmartCursor.name}"
          # $TERMINAL is expanded by the SUPER+T binding below.
          "TERMINAL,ghostty"
        ]
        ++ host.extraEnv;

        # Outputs belong to the machine: see dendritic.mango.monitorRule.
        monitor_rule = host.monitorRule;

        repeat_rate = 35;
        repeat_delay = 200;
        numlock_on = 1;
        # The keymap mango itself loads. This is the layout that actually types,
        # and it wins over services.xserver.xkb (wlroots seeds its keymap from
        # the xkb rules itself), so it is a per-machine fact and not a shared
        # default: NIXPC is gb, ASAHI is us. See dendritic.mango.xkbRulesLayout.
        xkb_rules_layout = host.xkbRulesLayout;

        trackpad_accel_profile = 1;
        trackpad_accel_speed = 0.2;
        tap_to_click = 0;
        tap_and_drag = 1;
        trackpad_click_method = 2;
        trackpad_natural_scrolling = 1;
        trackpad_disable_while_typing = 1;

        mouse_natural_scrolling = 0;

        sloppy_focus = 1;
        warp_cursor = 1;
        focus_cross_monitor = 1;
        exchange_cross_monitor = 1;

        # Idle policy, video half: DMS owns the idle *times* (ext-idle-notify
        # tiers in ~/.config/dms/settings.json, see system/watt), and typing,
        # clicking and scrolling already reset its monitors here because every
        # input handler calls wlr_idle_notifier_v1_notify_activity. What the
        # protocol misses is apps that never create a zwp_idle_inhibit (or
        # create one only if focused when playback starts — Chromium's
        # caveat). A focused fullscreen window therefore counts as activity:
        # mango fakes it every second, so fullscreen video/games never lock
        # or suspend under the user. Nothing fullscreen -> DMS tiers apply
        # unchanged, including true-idle suspend on battery.
        idle_inhibit_when_fullscreen = 1;

        # Layout values are per host (dendritic.mango.gaps / borderWidth).
        gap_inner_horizontal = host.gaps;
        gap_inner_vertical = host.gaps;
        gap_outer_horizontal = host.gaps;
        gap_outer_vertical = host.gaps;
        border_px = host.borderWidth;
        # Colours: the static values below are the fallback. The DMS
        # dynamic-theme include is appended AFTER the whole render (see
        # `configText`), because the renderer sorts keys and a `*_color` line
        # sorting after the include would beat it. mango takes 0xRRGGBBAA.
        focus_color = "0x${self.scheme.palette.primary}ff";
        border_color = "0x${self.scheme.palette.outline}ff";
        urgent_color = "0x${self.scheme.palette.error}ff";
        root_color = "0x${self.scheme.palette.base}ff";

        border_radius = 16;
        shadows = 0;
        shadows_size = 5;
        shadows_blur = 30;
        shadows_position_x = 0;
        shadows_position_y = 5;
        shadows_color = "0x${self.scheme.palette.shadow}70";

        animations = 1;
        layer_animations = 1;
        animation_type_open = "zoom";
        animation_type_close = "fade";
        animation_fade_in = 1;
        animation_fade_out = 1;

        scroller_default_proportion = 0.5;
        scroller_proportion_preset = "0.33,0.5,0.67";
        scroller_focus_center = 0;
        scroller_prefer_center = 0;
        circle_layout = "scroller,tile,monocle,grid";

        tag_rule = [
          "id:1,layout_name:scroller,no_hide:1"
          "id:2,layout_name:scroller,no_hide:1"
          "id:3,layout_name:scroller,no_hide:1"
          "id:4,layout_name:scroller,no_hide:1"
          "id:5,layout_name:scroller"
          "id:6,layout_name:scroller"
          "id:7,layout_name:scroller"
          "id:8,layout_name:scroller"
          "id:9,layout_name:scroller"
        ];

        window_rule = [
          "is_floating:1,app_id:firefox,title:^Picture-in-Picture$"
          # Keep the cursor inside Warframe's window (it runs under Proton and
          # does not drive the Wayland pointer-constraint protocol itself), so
          # the mouse cannot escape to the other monitor mid-game.
          # is_tag_silent:1 stops Wine's exclusive-fullscreen activation
          # request (sent when the hidden game loses focus on a tag switch)
          # from pulling the view straight back to Warframe's tag; keep
          # focus_on_activate global so other apps still activate normally.
          "confine_pointer:1,is_tag_silent:1,title:.*[Ww]arframe.*"
          "confine_pointer:1,is_tag_silent:1,app_id:steam_app_230410"
          "confine_pointer:1,is_tag_silent:1,app_id:.*[Ww]arframe.*"
          # Stremio (Flatpak Electron, ASAHI) asks for idle inhibition over
          # D-Bus (org.freedesktop.ScreenSaver), which DMS never sees: DMS
          # provides only org.gnome.ScreenSaver, clight owns the freedesktop
          # name on ASAHI, and org.gnome.SessionManager has no owner at all.
          # While Stremio is focused, fake activity instead (same mechanism
          # as idle_inhibit_when_fullscreen above); lid close still suspends
          # via logind, and unfocused Stremio idles on DMS's tiers as usual.
          "idle_inhibit_when_focus:1,app_id:.*[Ss]tremio.*"
          "allow_csd:0,app_id:.*"
        ];

        mousebind = [
          "SUPER,btn_left,moveresize,curmove"
        ];

        gesturebind = [
          "none,up,4,toggleoverview"
          "none,down,4,toggleoverview"
          "none,left,3,focusdir,left"
          "none,right,3,focusdir,right"

        ];

        axisbind = [
          "SUPER,UP,viewtoleft_have_client"
          "SUPER,DOWN,viewtoright_have_client"
        ];

        # The two-monitor binds tagmon to the AOC and HUAWEI models and belong
        # to NIXPC (issue #114); they arrive through dendritic.mango.extraBinds.
        bind = [
          "SUPER,T,spawn_shell,$TERMINAL"
          "SUPER+ALT+SHIFT,L,spawn_shell,${swaylockSh}/bin/mango-swaylock"
          "SUPER,Q,killclient"
          "SUPER,F,togglemaximizescreen"
          "SUPER+SHIFT,F,togglefullscreen"
          "SUPER,V,togglefloating"
          "SUPER,O,toggleoverview"
          "SUPER,W,setlayout,monocle"
          "SUPER,C,centerwin"
          "SUPER,Left,focusdir,left"
          "SUPER,Down,focusdir,down"
          "SUPER,Up,focusdir,up"
          "SUPER,Right,focusdir,right"
          "SUPER,H,focusdir,left"
          "SUPER,J,focusdir,down"
          "SUPER,K,focusdir,up"
          "SUPER,L,focusdir,right"
          # Directional window moves go to the neighbouring monitor instead of
          # exchanging: exchange_client swapped two windows (crossing monitors
          # through exchange_cross_monitor), while tagmon just moves the focused
          # window to the monitor in that direction and follows it. The two
          # commands are inverted between SUPER+CTRL and SUPER+SHIFT+CTRL.
          "SUPER+CTRL,Left,tagmon,left,1"
          "SUPER+CTRL,Down,tagmon,down,1"
          "SUPER+CTRL,Up,tagmon,up,1"
          "SUPER+CTRL,Right,tagmon,right,1"
          "SUPER+CTRL,H,tagmon,left,1"
          "SUPER+CTRL,J,tagmon,down,1"
          "SUPER+CTRL,K,tagmon,up,1"
          "SUPER+CTRL,L,tagmon,right,1"
          "SUPER+SHIFT,M,tagmon,right,1"
          "SUPER+SHIFT,Left,focusmon,left"
          "SUPER+SHIFT,Down,focusmon,down"
          "SUPER+SHIFT,Up,focusmon,up"
          "SUPER+SHIFT,Right,focusmon,right"
          "SUPER+SHIFT,H,focusmon,left"
          "SUPER+SHIFT,J,focusmon,down"
          "SUPER+SHIFT,K,focusmon,up"
          "SUPER+SHIFT,L,focusmon,right"
          "SUPER+SHIFT+CTRL,Left,exchange_client,left"
          "SUPER+SHIFT+CTRL,Down,exchange_client,down"
          "SUPER+SHIFT+CTRL,Up,exchange_client,up"
          "SUPER+SHIFT+CTRL,Right,exchange_client,right"
          "SUPER+SHIFT+CTRL,H,exchange_client,left"
          "SUPER+SHIFT+CTRL,J,exchange_client,down"
          "SUPER+SHIFT+CTRL,K,exchange_client,up"
          "SUPER+SHIFT+CTRL,L,exchange_client,right"
          "SUPER,Page_Down,viewtoright_have_client"
          "SUPER,Page_Up,viewtoleft_have_client"
          "SUPER,U,viewtoright_have_client"
          "SUPER,I,viewtoleft_have_client"
          "SUPER+CTRL,Page_Down,tagtoright"
          "SUPER+CTRL,Page_Up,tagtoleft"
          "SUPER+CTRL,U,tagtoright"
          "SUPER+CTRL,I,tagtoleft"
          "SUPER,1,view,1"
          "SUPER,2,view,2"
          "SUPER,3,view,3"
          "SUPER,4,view,4"
          "SUPER,5,view,5"
          "SUPER,6,view,6"
          "SUPER,7,view,7"
          "SUPER,8,view,8"
          "SUPER,9,view,9"
          "SUPER+CTRL,1,tag,1"
          "SUPER+CTRL,2,tag,2"
          "SUPER+CTRL,3,tag,3"
          "SUPER+CTRL,4,tag,4"
          "SUPER+CTRL,5,tag,5"
          "SUPER+CTRL,6,tag,6"
          "SUPER+CTRL,7,tag,7"
          "SUPER+CTRL,8,tag,8"
          "SUPER+CTRL,9,tag,9"
          # No SUPER,bracketleft / bracketright here. The new mango resolves a digit
          # to the keysym it produces on the configured layout, so `SUPER,8`
          # collides with `SUPER,bracketleft` and `SUPER,9` with
          # `SUPER,bracketright` — and since 0fbfef4b a conflict fails
          # `mango -p`, which fails the build. Nothing is lost: SUPER,comma
          # and SUPER,period below are the same scroller_stack pair.
          "SUPER,comma,scroller_stack,left"
          "SUPER,period,scroller_stack,right"
          "SUPER,R,switch_proportion_preset"
          "SUPER,minus,resizewin,-50,0"
          "SUPER,equal,resizewin,50,0"
          "SUPER+SHIFT,minus,resizewin,0,-50"
          "SUPER+SHIFT,equal,resizewin,0,50"
          "SUPER,N,switch_layout"
          "SUPER,Escape,setoption,allow_shortcuts_inhibit,0"
          "SUPER+SHIFT,E,quit"
          "CTRL+ALT,Delete,quit"
          "SUPER+SHIFT,P,spawn_shell,wlr-dpms off"
          "SUPER,Home,focusstack,prev"
          "SUPER,End,focusstack,next"
        ]
        ++ host.extraBinds;

        bindl = [
          "NONE,XF86AudioRaiseVolume,spawn_shell,wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"
          "NONE,XF86AudioLowerVolume,spawn_shell,wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%-"
          "NONE,XF86AudioMute,spawn_shell,wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"
          "NONE,XF86AudioMicMute,spawn_shell,wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"
          "NONE,XF86MonBrightnessUp,spawn_shell,brightnessctl -e4 -n2 set 1%+"
          "NONE,XF86MonBrightnessDown,spawn_shell,brightnessctl -e4 -n2 set 1%-"
          "NONE,XF86AudioPlay,spawn_shell,playerctl play-pause"
          "NONE,XF86AudioStop,spawn_shell,playerctl stop"
          "NONE,XF86AudioPrev,spawn_shell,playerctl previous"
          "NONE,XF86AudioNext,spawn_shell,playerctl next"
          "SUPER+ALT,S,spawn_shell,pkill orca || exec orca"
        ];
      };

      # The settings render, then the DMS dynamic-theme include, then
      # exec_once for the session-root autostart (identical structure to the HM
      # module's finalConfigText: toMango + "\nexec_once=...\n").
      #
      # Dynamic theming, from features/dux: matugen writes
      # ~/.config/mango/dms/colors.conf (border, focus and urgent colour) and
      # reloads the compositor through `mmsg dispatch reload_config`. Three
      # rules shape the line:
      # - it is appended after the render, not written into `settings`, because
      #   `toMango` sorts attributes and a `*_color` key sorting after
      #   `source_optional` (mj. `urgent_color`) would beat the include.
      # - `source_optional`, not `source`: the build-time `mango -c -p` gate runs
      #   in the sandbox, where that path cannot exist, and the required form
      #   fails the whole rebuild on a missing file.
      # - absolute, not `./`: a `./` path resolves against *this* file's
      #   directory, which is the store.
      colorsInclude = "source_optional = /home/${config.dendritic.userName}/.config/mango/dms/colors.conf";
      configText = (toMango settings) + "\n${colorsInclude}\nexec_once=${autostartSh}\n";

      # Build-time validation, exactly like the HM module's validatedConfig:
      # mango -c <file> -p checks the config before it ever ships.
      configFile = pkgs.runCommand "mango-config.conf" { } ''
        cp ${pkgs.writeText "mango-config.conf" configText} "$out"
        ${realMango}/bin/mango -c "$out" -p || exit 1
      '';

      # Session entry stays intact (programs.mango.package feeds
      # systemPackages + displayManager.sessionPackages); only bin/mango is
      # replaced with the -c wrapper. The desktop file's Exec=mango resolves
      # via PATH, so both the greeter session and manual `mango` invocations
      # always use the flake-owned config.
      mangoWrapped = pkgs.symlinkJoin {
        name = "mango-wrapped";
        paths = [ realMango ];
        # displayManager.sessionPackages requires `providedSessions` on the
        # package (it builds the session directory from it) — carry the real
        # package's passthru over the join.
        passthru = realMango.passthru;
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          rm -f "$out/bin/mango"
          makeWrapper ${realMango}/bin/mango "$out/bin/mango" --add-flags "-c ${configFile}"
        '';
      };
    in
    {
      # Machine facts, set by each host from its own _mango-settings.nix. The
      # defaults describe a generic single-output desktop — niri's gaps and
      # ring width, no GPU env — not any particular machine.
      options.dendritic.mango = {
        monitorRule = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            `monitorrule` lines for this host. Empty leaves every output to
            mango's own layout and mode selection.
          '';
        };

        extraEnv = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            Entries appended to the compositor's `env` list, in mango's
            `NAME,value` form. Use it for variables the whole session needs
            (the GPU backend, for example), not for per-application settings.
          '';
        };

        extraBinds = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            Bindings appended to the shared `bind` list, in mango's
            `MODIFIERS,key,action,argument` form. Two kinds of fact arrive
            here, and neither is a compositor fact, which is why neither is
            written above: the host's monitors (NIXPC's two-monitor `tagmon`
            pair, matched by EDID model), and the binds a shell feature owns —
            a shell pipes into its own IPC API, so it advertises those keys
            itself instead of being named in a compositor file. `features/dux`
            is the second case. Keys are exclusive: a duplicate fails
            `mango -c -p` and therefore the build.
          '';
        };

        gaps = lib.mkOption {
          type = lib.types.int;
          default = 16;
          description = ''
            Window gaps in logical pixels; sets gap_inner_horizontal, gap_inner_vertical,
            gap_outer_horizontal, and gap_outer_vertical together.
          '';
        };

        borderWidth = lib.mkOption {
          type = lib.types.int;
          default = 4;
          description = "Window border width in logical pixels (mango's `borderpx`).";
        };

        xkbRulesLayout = lib.mkOption {
          type = lib.types.str;
          default = "gb";
          description = ''
            XKB layout name this machine's compositor session loads
            (`xkb_rules_layout`). Set it to the same value the host uses in
            `services.xserver.xkb.layout`, because mango's own keymap is what
            types. NIXPC = `gb`, ASAHI = `us`.
          '';
        };
      };

      imports = [ inputs.mangowm.nixosModules.mango ];

      # The option block above forces the rest into an explicit `config`
      # attribute: a module that declares `options` cannot also carry
      # configuration attributes at the top level. `imports` stays a module
      # key, so it sits outside.
      config = {
        programs.mango = {
          enable = true;
          package = mangoWrapped;
        };

        # Same session target the mangowm HM module declared (systemd.enable),
        # so user services bound to mango-session.target keep working. (NixOS
        # option shape: lowercase flat attrs, unlike HM's systemd module.)
        systemd.user.targets.mango-session = {
          description = "mango compositor session";
          documentation = [ "man:systemd.special(7)" ];
          bindsTo = [ "graphical-session.target" ];
          wants = [ "graphical-session-pre.target" ];
          after = [ "graphical-session-pre.target" ];
        };

        # Helper binaries referenced by bindings/autostart. No shell and no
        # terminal: they are separate features, and this module stays
        # shell-agnostic — see the header.
        # (Formerly home.packages in the HM module; moved system-side with the
        # homelessness change, issue #97.)
        environment.systemPackages = with pkgs; [
          udiskie
          brightnessctl
          grim
          slurp
          wl-clipboard-rs
          # SUPER+ALT+L passes --effect-* flags; plain swaylock ignores them.
          swaylock-effects
        ];
      };
    };
}
