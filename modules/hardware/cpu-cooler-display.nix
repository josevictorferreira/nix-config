# Aspect: hardware-cpu-cooler-display
# Blocks the CPU cooler's temperature display from acting as a keyboard.
#
# The display is wired to an internal USB header and enumerates as a generic
# HID keyboard ("SEMICO USB Gaming Keyboard", 1a2c:4984). Its firmware expects a
# Windows companion app; when none talks to it, ~114s after power-on it types
# Win+R, a download URL for that app, and Enter into whatever window is focused.
#
# Deauthorizing the device keeps it enumerated but stops every driver from
# binding to it, so no input device exists and nothing can be typed. The fan is
# unaffected (it runs off the motherboard fan header, not USB).
# NixOS-only (no Darwin equivalent).
_:
let
  mkConfig = _: {
    config.services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="1a2c", ATTR{idProduct}=="4984", ATTR{authorized}="0"
    '';
  };
in
{
  flake.modules.nixos.hardware-cpu-cooler-display = mkConfig;
}
