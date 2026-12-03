# nixos-ws-lnxx20a: Lenovo 小新 Air 2020（下周到货）。
#
# TODO(lnxx20a): 到货后补 hardware 事实，zram/sysctl 会据此调档：
#   hardware = { memGiB = <free -g>; cpuCores = <nproc>; bwMbps = 1000; rttMs = 50; };
# 注意 sysctl.nix 的 assertion：写了 hardware 就必须四项齐全。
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
