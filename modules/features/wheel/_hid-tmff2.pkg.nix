# hid-tmff2 built from the patched source tree vendored beside this file.
#
# It overrides only `src`, so the kernel build recipe nixpkgs ships for THIS
# kernel (KERNELDIR, makeFlags, install layout, BTF/pahole wiring) is kept as-is.
# The only thing we mean to change is the C code.
#
# Carried changes against upstream 0.83:
#   * T248 pedals arrive on the generic-desktop usages Rz/Y/Slider, which
#     hid-input maps to ABS_RZ/ABS_Y/ABS_THROTTLE, so software looking for the
#     semantic pedal axes never finds them. `input_mapping` remaps gas to
#     ABS_GAS and brake to ABS_BRAKE; the clutch stays on ABS_THROTTLE because
#     mainline has no ABS_CLUTCH (the enum runs ABS_BRAKE 0x0a straight to
#     ABS_HAT0X 0x10).
#   * Those pedals are inverted on the wire (a released pedal reads 0x3ff), so
#     `raw_event` flips report 7, bytes 3..8, before hid-input parses it.
#   * The T248's force direction is inverted against the Linux FF convention
#     (a positive level turns it left). `ffb_direction_sign = -1` is set on the
#     T248 only; the other wheels on the shared t300rs path keep +1.
#   * ETS2 writes FF_AUTOCENTER=2 on device open and 0 when the driving session
#     starts; both wipe the Oversteer autocenter setting. On the T248 hardware
#     centering is owned by the `autocenter` sysfs attribute (default 100%) and
#     FF_AUTOCENTER events from games are ignored; Oversteer reads and writes
#     the sysfs value, including 0 to disable centering.
#
# `deps/hid-tminit` is a submodule and is deliberately not vendored: Kbuild only
# builds hid-tmff-new, so the tminit drivers nixpkgs' package also installs
# (hid-tminit-new, usb-tminit-new) are absent here. Those are what switch a
# cold-booted wheel out of its minimal 044f:b65d identity. If this host's wheel
# ever enumerates as b65d instead of b696, that is the missing piece -- add
# nixpkgs' tminit package to boot.extraModulePackages beside this one.
{ hid-tmff2 }:
hid-tmff2.overrideAttrs (_old: {
  pname = "hid-tmff2-t248";
  src = ./hid-tmff2;
})
