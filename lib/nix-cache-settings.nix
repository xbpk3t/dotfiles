# 无参 attrset：调用方直接 `import ./nix-cache-settings.nix`，不需要知道端口常量。
let
  # 端口与 tailnet ACL、服务监听共用同一份常量（lib/infra-ports.nix）。
  ports = import ./infra-ports.nix;
  # 自建 niks3 跑在 dev，只走 tailnet。
  #
  # 用 DNS 名字而不是 tailnet IP：`cache.lucc.dev` 是 Cloudflare 上的
  # DNS-only A 记录，指向 dev 的 tailnet IP（见
  # infra/stacks/homelab/cloudflare/lucc.dev/dns/terranix.nix）。公网路由不到
  # 100.64/10，所以它天然只在 tailnet 内可用；换机器 / 换 IP 时只改 fleet，
  # 这里的 substituter 字符串不用动。
  #
  # 端口来自 lib/infra-ports.nix：niks3 模块的监听端口、host 侧的
  # substituter、tailnet ACL 三处必须是同一个值。
  inherit (ports) niks3Port;
  niks3Url = "http://cache.lucc.dev:${toString niks3Port}";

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
    niks3Port
    ;
}
