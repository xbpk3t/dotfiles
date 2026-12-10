# 占位 hardware：真机到货后按实际安装结果重写。
# facter 只负责机器事实；fileSystems 由 disko 拥有（hosts/_base/nixos-desktop/disko.nix）。
{ lib, pkgs, ... }:
{
  # TODO(lnxx20a): 到货后：
  # nixos-facter：到货后再接。report 只能在跑起来的机器上采，所以首次装机必须
  # 不依赖它（先装、确认能开机，再接 facter）：
  #   1. 用当前配置装机，确认能启动
  #   2. sudo nix run nixpkgs#nixos-facter -- -o hosts/nixos-ws/lnxx20a/facter.json
  #   3. 取消下面一行注释，并删掉本文件里的 cpu.updateMicrocode /
  #      enableRedistributableFirmware 手写项（facter 也会 mkDefault 它们，
  #      两处同优先级会 eval 冲突）
  #
  # 用字面路径：report 缺失即 eval 报错。不要用 pathExists → null 的 helper
  # 包一层，那会把「facter 没生效」变回静默状态（2026-04-28 的根因）。
  # hardware.facter.reportPath = ./facter.json;

  # 固件与 CPU 微码：笔记本必需。缺固件会导致 Wi-Fi/蓝牙/显卡异常，
  # 缺微码则拿不到已知 CPU 漏洞的缓解补丁。VPS 层显式 mkForce false，不受影响。
  hardware = {
    enableRedistributableFirmware = lib.mkDefault true;

    # TODO(lnxx20a): 到货确认 CPU 后只保留对应的一份微码，删掉另一份：
    #   Intel → 保留 intel.updateMicrocode；AMD → 保留 amd.updateMicrocode。
    # 两份同时开不会报错，只是多拉一个微码包（closure 很小，但没必要）。
    cpu = {
      intel.updateMicrocode = lib.mkDefault true;
      amd.updateMicrocode = lib.mkDefault true;
    };

    # Intel iGPU 媒体栈：VA-API 硬解，降低 CPU 占用与功耗。
    # TODO(lnxx20a): 到货确认是 AMD 核显则删掉这两行（AMD 走 mesa 自带
    # RADV/radeonsi）；保留 Intel 时这两项才有意义。
    graphics.extraPackages = with pkgs; [
      intel-media-driver # iHD driver，Gen8+ 主力
      vpl-gpu-rt # oneVPL runtime，给新版媒体栈
    ];
  };

  # fileSystems 归 disko 所有（hosts/_base/nixos-desktop/disko.nix）。
  # 这里不能再声明 fileSystems."/" 或 "/boot"：disko 会自己生成，两份定义会在
  # fsType/device 上直接冲突（by-label vs by-partlabel）。
  swapDevices = [ ];

  nixpkgs.hostPlatform = "x86_64-linux";
}
