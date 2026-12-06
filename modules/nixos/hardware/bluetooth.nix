# 蓝牙（BlueZ）—— 物理机专属的硬件能力，与用哪个桌面环境无关。
#
# ── 为什么不放在 desktop/gnome.nix ──────────────────────────────────────────
# 蓝牙需要两个前提：「机器上有蓝牙芯片」+「人摸得到这台机器」。这跟 GNOME 无关：
#   - 无头物理机（NAS / 软路由）也可能有蓝牙芯片，但它不需要配对 UI；
#   - GNOME 也可以跑在没有蓝牙的机器上（本仓的 hosts/nixos-ws/vps 验证体就是）。
# 所以它是 hardware 能力，不是 desktop 能力。
#
# ── 为什么默认 false ────────────────────────────────────────────────────────
# 打开会启动 bluetoothd、拉进 bluez；没有蓝牙硬件的 VPS / 容器 / 无头机开了只是白跑。
# 由「能摸到的物理机」在 host 层显式打开（见 hosts/_base/nixos-desktop/default.nix）。
#
# ── 配对 UI 不在这里 ────────────────────────────────────────────────────────
# `services.blueman.enable` 是桌面托盘 applet，只在有图形会话时有意义，
# 仍留在 desktop/gnome.nix。桌面类型层两个开关一起开。
#
# ── 与 initrd 的关系 ────────────────────────────────────────────────────────
# 若将来给某台机器加 LUKS，需要「root 解锁前用蓝牙键盘输密码」，那是另一个模块
# （bluetooth-initrd），不在本文件范围。见 hosts/_base/nixos-desktop/default.nix 的注释。
{
  lib,
  config,
  ...
}:
with lib;
let
  cfg = config.modules.hardware.bluetooth;
in
{
  options.modules.hardware.bluetooth.enable = mkEnableOption "Bluetooth (BlueZ) hardware support";

  config = mkIf cfg.enable {
    # Experimental：显示已连接设备的电量；FastConnectable：重连更快，代价是略增待机功耗。
    # 不写 Policy.AutoEnable：NixOS 的 bluetooth 模块已把它默认成 cfg.powerOnBoot（默认 true）。
    # 想关自动启用就设 hardware.bluetooth.powerOnBoot = false，不要直接覆盖 INI。
    hardware.bluetooth = {
      enable = true;
      settings.General = {
        Experimental = true;
        FastConnectable = true;
      };
    };
  };
}
