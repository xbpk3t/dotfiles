# 占位 hardware：真机到货后按实际安装结果重写。
# facter 只负责机器事实；fileSystems/swap 属于安装结果，仍需手写。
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

    cpu = {
      intel.updateMicrocode = lib.mkDefault true;
      amd.updateMicrocode = lib.mkDefault true;
    };

    # Intel iGPU 媒体栈：VA-API 硬解，降低 CPU 占用与功耗。
    # 到货后确认是 AMD 核显则删掉这两行（AMD 走 mesa 自带 RADV/radeonsi）。
    graphics.extraPackages = with pkgs; [
      intel-media-driver # iHD driver，Gen8+ 主力
      vpl-gpu-rt # oneVPL runtime，给新版媒体栈
    ];
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/NIXOS_ROOT";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/ESP";
    fsType = "vfat";
    options = [
      "fmask=0077"
      "dmask=0077"
    ];
  };

  swapDevices = [ ];

  nixpkgs.hostPlatform = "x86_64-linux";
}
