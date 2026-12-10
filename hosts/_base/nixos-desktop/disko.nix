# 桌面真机分区布局（纯 UEFI + systemd-boot）。
#
# 机器差异只有设备名：节点写 disko.devices.disk.main.device = "/dev/nvme0n1";
#
# 改之前先读这四条约束：
#   1. ESP 必须挂 /boot：systemd-boot 的 efiSysMountPoint 是 /boot
#      （hosts/nixos-ws/lnxx20a/default.nix）。/boot/efi 是 VPS 的 grub 形态，别照抄。
#   2. 不建 EF02 分区：disko 的 gpt 只在存在 EF02 时才注入
#      boot.loader.grub.devices，不建就不会碰 systemd-boot。
#   3. 不留 swap：sysctl.nix 默认开 zram（priority=5，24G→memoryMax 4G）。
#      磁盘 swap 优先级更低，只在 zram 也满时用，那时已无救。
#   4. 子卷拆分服务于将来的 btrbk：@nix 要能单独排除，@log 要能在回滚根时保留。
#
# 开关在下面的 options 里。一个 host 同时 import 本 base 和 _base/nixos-vps 时，
# 必须把其中一个布局关掉：两套布局都定义 fileSystems."/"，同时生效会在
# fsType 上直接冲突（ext4 vs btrfs）。
{ config, lib, ... }:
{
  options.modules.disk.desktopLayout.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Whether this host uses the desktop disk layout (btrfs + four subvolumes,
      pure UEFI, see this file).

      The layout lives in the desktop base because every desktop-class machine
      shares it; the device name stays a node-level fact
      (`disko.devices.disk.main.device`).
    '';
  };

  config = lib.mkIf config.modules.disk.desktopLayout.enable {
    disko.devices.disk.main = {
      type = "disk";
      # 节点用普通赋值覆盖；这里给 NVMe 兜底。
      device = lib.mkDefault "/dev/nvme0n1";
      content = {
        type = "gpt";
        partitions = {
          esp = {
            # 1G：systemd-boot 要同时放多个 generation 的 kernel+initrd。
            size = "1G";
            type = "EF00";
            label = "ESP";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            size = "100%";
            type = "8300";
            label = "NIXOS_ROOT";
            content = {
              type = "btrfs";
              extraArgs = [ "-f" ];
              mountOptions = [
                "compress=zstd:3"
                "noatime"
              ];
              subvolumes = {
                "@root" = {
                  mountpoint = "/";
                  mountOptions = [
                    "compress=zstd:3"
                    "noatime"
                  ];
                };
                "@home" = {
                  mountpoint = "/home";
                  mountOptions = [
                    "compress=zstd:3"
                    "noatime"
                  ];
                };
                "@nix" = {
                  mountpoint = "/nix";
                  mountOptions = [
                    "compress=zstd:3"
                    "noatime"
                  ];
                };
                "@log" = {
                  mountpoint = "/var/log";
                  mountOptions = [
                    "compress=zstd:3"
                    "noatime"
                  ];
                };
              };
            };
          };
        };
      };
    };
  };
}
