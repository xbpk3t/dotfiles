# rustnet：Rust 写的网络连接监控 TUI（按进程看 TCP/UDP 连接）。
#
# 为什么需要 sudo / capabilities：读原始包与内核 BPF 需要
# cap_net_raw / cap_bpf / cap_perfmon。直接装包的话每次都要 `sudo rustnet`，
# 这里用 security.wrappers 生成带 cap 的 /run/wrappers/bin/rustnet。
#
# ⚠ `+eip` 里的 `p` 是 permitted，不是 ambient：wrapper 只给自己（exec 后的
# 那个进程）保留 cap，它 fork 出去的子进程默认会丢掉。实测遇到权限错误时
# 先用 `sudo rustnet` 确认是不是这个原因，再考虑是否需要 ambient cap。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.infra.rustnet;
in
{
  options.modules.infra.rustnet.enable =
    lib.mkEnableOption "rustnet (network connection TUI with cap_net_raw)";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.rustnet ];

    # wrapper 会覆盖同名 PATH 项，所以装了包之后 `rustnet` 直接就是带 cap 的版本。
    security.wrappers.rustnet = {
      source = "${pkgs.rustnet}/bin/rustnet";
      owner = "root";
      group = "root";
      capabilities = "cap_net_raw,cap_bpf,cap_perfmon+eip";
    };
  };
}
