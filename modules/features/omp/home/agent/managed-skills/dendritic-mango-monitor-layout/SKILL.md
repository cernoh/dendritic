---
name: dendritic-mango-monitor-layout
description: "Edit monitor positioning/layout in NIXPC's mango settings (modules/hosts/NIXPC/_mango-settings.nix, wired through dendritic.mango.monitorRule): verify real connector-brand identity via wlr-randr EDID before trusting config comments, and keep x positions and tagmon bind targets aligned with the desk layout."
---

# Dendritic mango monitor layout

Use when changing monitor arrangement in `modules/hosts/NIXPC/_mango-settings.nix` (NIXPC): flipping monitors left/right, adding/removing outputs, or debugging wrong cursor/window edge behavior between the displays. `modules/features/mango/default.nix` only declares the `dendritic.mango.*` options and renders `monitor_rule`; the host facts live in `_mango-settings.nix`.

## Facts (NIXPC, EDID-verified 2026-12-27)

- AOC 24G2W1G3- (1920x1080, 165 Hz/VRR) is LEFT at `x:0`, `primary:1`.
- HUAWEI AD80HW (1920x1080) is MIDDLE at `x:1920`.
- Emotn projector on `DP-3` (EDID vendor MST, product name Emotn; 1920x1080@60) is RIGHT at `x:3840`. Match it by connector name `^DP-3$`: wlroots can report null make/model when the EDID was unreadable at probe. It must use the fixed EDID mode, never `custom:1` (wlroots generates CVT timing the projector rejects).
- `DP-1`/`DP-2` assignment can swap between sessions; match the AOC and HUAWEI by EDID model (`model:24G2W1G3-`, `model:HUAWEI AD80HW`), not connector name. Config comments have historically mislabeled them (issue #142).
- Desk spec (issue #114): AOC LEFT, HUAWEI to its right; the `tagmon` binds target the same EDID models (H = AOC, L = HUAWEI). With the projector the layout spans 5760x1080.

## Procedure

1. Read `modules/hosts/NIXPC/_mango-settings.nix` (`monitorRule` and `extraBinds`).
2. Get ground truth from the live session:
   `wlr-randr`
   Match connector names to Make/Model and read each `Position:`. `MANGO_INSTANCE_SIGNATURE=/run/user/1000/mango-<pid>.sock mmsg get all-monitors` shows the compositor's active sizes and positions.
3. Edit `monitorRule` in `_mango-settings.nix`: AOC `x:0`, HUAWEI `x:1920`, projector `x:3840` (each 1920 px wide). Keep AOC's width/height/refresh/VRR/primary together; `refresh` is only read with `width` and `height`.
4. When sides are flipped, also swap the `tagmon` model targets (H = left, L = right).
5. Update the comments with the EDID-verified identity and layout.
6. Verify:
   - `nix-instantiate --parse modules/hosts/NIXPC/_mango-settings.nix`
   - `nix build --impure --no-link .#nixosConfigurations.NIXPC.config.programs.mango.package` — renders and validates the config with `mango -c -p`
   - grep the built config inside the wrapper for the `monitor_rule = ...` and `bind = SUPER+ALT,...` lines
   - `nix run nixpkgs#nixfmt -- --check modules/hosts/NIXPC/_mango-settings.nix`

## Pitfalls

- Pure host-eval CI (`Evaluate NIXPC/ASAHI`) is a real gate: reproduce locally with `nix eval --impure --raw '.#nixosConfigurations.NIXPC.config.system.build.toplevel.drvPath'`.
- Do not edit in the main checkout when it has the user's in-flight changes; use a worktree and stage only the relevant files.
- A layout change applies after `nh-switch NIXPC` and a new Mango session. `mmsg dispatch reload_config` reloads the rendered config, but it cannot add modes the compositor never read from EDID.
