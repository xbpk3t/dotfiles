# 占位 hardware：真机到货后按实际安装结果重写。
# facter 只负责机器事实；fileSystems 由 disko 拥有（hosts/_base/nixos-desktop/disko.nix）。
{ lib, pkgs, ... }:
{
  # TODO(lnxx20a): 到货后：
  #   1. sudo nix run .#nixos-facter -- -o hosts/nixos-ws/lnxx20a/facter.json
  #   2. hardware.facter.reportPath = ./facter.json;
  #   3. 用实际 UUID/分区替换下面的占位。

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
