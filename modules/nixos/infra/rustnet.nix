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
    #
    # 为什么需要 sudo / capabilities：读原始包与内核 BPF 需要
    # cap_net_raw / cap_bpf / cap_perfmon。直接装包的话每次都要 `sudo rustnet`，
    # 这里用 security.wrappers 生成带 cap 的 /run/wrappers/bin/rustnet。
    security.wrappers.rustnet = {
      source = "${pkgs.rustnet}/bin/rustnet";
      owner = "root";
      group = "root";

      # **给这个二进制发 Linux capabilities，而不是给它 setuid root**。三个能力对应它要干的事：
      #
      # - `cap_net_raw` —— 抓原始包（看连接、协议）；
      # - `cap_bpf` + `cap_perfmon` —— 挂 eBPF 程序做**按进程**归因（这就是它跟 `btop`/`nethogs` 的差别：它能告诉你「是哪个 PID 在吃带宽」，靠 eBPF 拿 socket→进程映射）。
      #
      # ⚠ `+eip` 里的 `p` 是 permitted，不是 ambient：wrapper 只给自己（exec 后的那个进程）保留 cap，它 fork 出去的子进程默认会丢掉。实测遇到权限错误时先用 `sudo rustnet` 确认是不是这个原因，再考虑是否需要 ambient cap。
      capabilities = "cap_net_raw,cap_bpf,cap_perfmon+eip";
    };
  };
}
