# 本地 `build-vm` 验证变体（只影响 config.system.build.vm，不影响真机部署）。
#
# 用途：在任意支持 KVM 的 x86_64 机器上跑 QEMU 看 GNOME 桌面（llvmpipe），
# Mac 用 VNC 客户端连。当前 dev box 没有 /dev/kvm 且只有 3GB RAM，不适合跑。
# VM 里没有 fleet age key，sops 解不开，所以换成 VM 专用口令 + 自动登录。
#
#   nix build --impure .#nixosConfigurations.nixos-ws-lnxx20a.config.system.build.vm
#   QEMU_OPTS="-vnc 127.0.0.1:0" ./result/bin/run-nixos-ws-lnxx20a-vm
#   # Mac: ssh -L 5900:127.0.0.1:5900 <linux-box> 后连 vnc://127.0.0.1:5900
{ lib, ... }:
{
  # qemu-vm 模块只在 VM 变体里加载，所以 VM 参数必须写在这里面。
  virtualisation.vmVariant = {
    virtualisation = {
      memorySize = 8192;
      cores = 4;
      # MiB；default "auto" 会贴 closure 上限，没有余量给 /var 和 HM 激活。
      diskSize = 24576;
    };

    # VM 专用登录：跳过 sops 的密码 hash（文件不存在会让用户创建失败）。
    users.users.luck = {
      hashedPasswordFile = lib.mkForce null;
      password = "luck";
    };

    # 不用在 GDM 里输密码，直接进桌面。
    services.displayManager.autoLogin = {
      enable = true;
      user = "luck";
    };

    # 相应去掉「解密 secret 后才能建用户」的排序依赖。
    sops.secrets.ME_PASS_HASH.neededForUsers = lib.mkForce false;
  };
}
