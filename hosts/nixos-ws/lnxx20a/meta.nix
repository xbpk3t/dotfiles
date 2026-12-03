# nixos-ws-lnxx20a: Lenovo 小新 Air 2020（下周到货）。
# 到货后按 hardware.nix 的 TODO 补 facter/磁盘，并确认 GPU 开关；之后再补 deploy 块。
{
  kind = "nixos";
  system = "x86_64-linux";
  # 全新安装，用当前 stable 锚点。
  stateVersion = "26.05";

  tailscale = {
    # 设备 join 后写回 `tailscale ip -4`（ssh alias / deploy 都从它派生）。
    role = "ws";
  };

  ssh = {
    # 未入网前先用 MagicDNS 名占位，满足 fleet 可寻址断言。
    host = "nixos-ws-lnxx20a";
  };
}
