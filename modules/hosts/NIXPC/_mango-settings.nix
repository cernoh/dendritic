# The MangoWM facts that belong to this machine (issue #245). The feature
# module (modules/features/mango) holds the settings both hosts share; this
# file feeds the rest through `dendritic.mango` (assigned in
# nixpcConfiguration.nix).
{
  # AOC 24G2W1G3- is left, HUAWEI AD80HW is in the middle, and the Emotn
  # projector on DP-3 is right. Match the monitors by EDID model, not
  # connector name: DP-1/DP-2 assignment follows the physical GPU ports and
  # can swap between sessions (currently DP-1 = Huawei, DP-2 = AOC). Model
  # strings are exact and contain no commas; the Huawei make does. The
  # projector stays on DP-3 and is matched by connector name; wlroots can
  # report null make/model for it when the EDID was unreadable at probe.
  # It must take the fixed 1920x1080@60 mode from its EDID: `custom:1` makes
  # wlroots generate CVT timing the projector rejects. AOC takes its 165 Hz
  # mode, VRR and X11 primary: mango only reads `refresh` when `width` and
  # `height` are set too (apply_rule_to_state in src/manage/monitor.c gates
  # the mode lookup on all three), so all three stay together — `refresh`
  # alone leaves the panel at its 60 Hz preferred mode.
  monitorRule = [
    "model:24G2W1G3-,width:1920,height:1080,refresh:165.003006,vrr:1,x:0,y:0,scale:1,primary:1"
    "model:HUAWEI AD80HW,x:1920,y:0,scale:1"
    "name:^DP-3$,width:1920,height:1080,refresh:60,x:3840,y:0,scale:1"
  ];

  # NVIDIA/Wayland GPU vars. They reach the compositor and its spawn_shell
  # children through mango's own env list, because that session never sources
  # a profile (issue #86); nixpc-desktop repeats them in
  # environment.sessionVariables for login shells and systemd user units
  # (issue #95).
  extraEnv = [
    "GBM_BACKEND,nvidia-drm"
    "__GLX_VENDOR_LIBRARY_NAME,nvidia"
    "LIBVA_DRIVER_NAME,nvidia"
    "WLR_NO_HARDWARE_CURSORS,1"
    "WLR_RENDERER_ALLOW_SOFTWARE,1"
    # Steam and its Electron windows.
    "SDL_VIDEODRIVER,wayland,x11"
    "STEAM_USE_DYNAMIC_VGUI,1"
  ];

  # Move the focused client to the AOC (left) or HUAWEI (right) monitor
  # (issue #114). Match the same EDID models as monitorRule so the pair
  # survives a DP-1/DP-2 swap.
  extraBinds = [
    "SUPER+ALT,H,tagmon,model:24G2W1G3-,1"
    "SUPER+ALT,L,tagmon,model:HUAWEI AD80HW,1"
  ];

  # Tuned on this host: 10 px gaps, 5 px border.
  gaps = 10;
  borderWidth = 5;

  # UK layout: Shift+2 gives quote. Matches services.xserver.xkb.layout = "gb"
  # and console.keyMap = "uk" in modules/system/core/locale.nix.
  xkbRulesLayout = "gb";
}
