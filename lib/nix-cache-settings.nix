# 端口常量请直接用 lib/infra-ports.nix，这里不再转手导出。
{ fleet }:
let
  # 端口与 tailnet ACL、服务监听共用同一份常量（lib/infra-ports.nix）。
  # 三处（niks3 监听、host 侧 substituter、tailnet ACL）必须是同一个值。
  ports = import ./infra-ports.nix;
  inherit (ports) niks3Port;

  # 自建 niks3 跑在 dev，只走 tailnet。
  #
  # 用 tailnet IP 而不是域名：域名会引入一条 DNS 依赖，而 substituter 在
  # 每台机器每次 nix 操作的关键路径上，不值得为可读性付可用性代价。实测代价
  # 具体是什么：record 变更后，agt 的 mihomo 把旧答案持久化在
  # /var/lib/mihomo/cache.db，清 systemd-resolved 缓存、调 mihomo 的 flush API、
  # 甚至重启进程都不够，必须删掉那个文件才恢复；同期 dev/rn2 是立刻好的。
  #
  # IP 的 SSOT 仍然是 fleet registry（hosts/nixos-vps/dev/meta.nix 的
  # tailscale.ip），换机器 / 换 IP 只改 meta.nix 一处，不会散落到客户端配置。
  devIp = fleet.nodes."nixos-vps-dev".tailscale.ip;
  niks3Url = "http://${devIp}:${toString niks3Port}";

  # cache 与它的签名公钥必须成对增删：只加 substituter 不加 key，该 cache
  # 的路径会因签名不可验证而被拒；只加 key 而漏了 URL 则悄悄没生效。
  # 用一个列表派生两份配置，就不会出现单侧改动导致的错位。
  caches = [
    {
      url = "https://cache.nixos.org";
      key = "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=";
    }
    # {
    #   url = "https://cache.garnix.io";
    #   key = "cache.garnix.io:CTFPyKSLcx5RMJKfLo5EEPUObbA78b0YQ2DTCJXqr9g=";
    # }
    {
      url = "https://nix-community.cachix.org";
      key = "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=";
    }
    {
      url = "https://watersucks.cachix.org";
      key = "watersucks.cachix.org-1:6gadPC5R8iLWQ3EUtfu3GFrVY7X6I4Fwz/ihW25Jbv8=";
    }
    {
      url = "https://cache.numtide.com";
      key = "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=";
    }
    # 自建 niks3（dev，仅 tailnet 可达）。Hydra 构建产物经 post-build-hook 推送，
    # narinfo 由服务端用 dots-cache-1 签名。
    {
      url = niks3Url;
      key = "dots-cache-1:7rLGfL7RW4kGLIv+mJnwF7Se/g+27YrgQkhD+1SBuLs=";
    }
  ];

  substituters = map (c: c.url) caches;
  trustedPublicKeys = map (c: c.key) caches;
in
{
  inherit
    substituters
    trustedPublicKeys
    niks3Url
    ;
}
