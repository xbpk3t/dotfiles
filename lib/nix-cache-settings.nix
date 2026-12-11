let
  # 自建 niks3 跑在 dev，只走 tailnet。
  #
  # 用 DNS 名字而不是 tailnet IP：`cache.lucc.dev` 是 Cloudflare 上的
  # DNS-only A 记录，指向 dev 的 tailnet IP（见
  # infra/stacks/homelab/cloudflare/lucc.dev/dns/terranix.nix）。公网路由不到
  # 100.64/10，所以它天然只在 tailnet 内可用；换机器 / 换 IP 时只改 fleet，
  # 这里的 substituter 字符串不用动。
  #
  # 端口在这里定义：niks3 模块的监听端口和 host 侧的 substituter 必须是同一个
  # 值，分成两处默认值迟早漂移。
  niks3Port = 5753;
  niks3Url = "http://cache.lucc.dev:${toString niks3Port}";

  # 统一维护可用 cache 列表（仅保留有对应 public key 的源）。
  substituters = [
    "https://cache.nixos.org"
    # "https://cache.garnix.io"
    "https://nix-community.cachix.org"
    "https://watersucks.cachix.org"
    "https://cache.numtide.com"
    # 自建 niks3（dev，仅 tailnet 可达）。Hydra 构建产物经 post-build-hook 推送。
    niks3Url
  ];

  # 与 substituters 一一对应的 trusted public keys。
  trustedPublicKeys = [
    "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
    # "cache.garnix.io:CTFPyKSLcx5RMJKfLo5EEPUObbA78b0YQ2DTCJXqr9g="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "watersucks.cachix.org-1:6gadPC5R8iLWQ3EUtfu3GFrVY7X6I4Fwz/ihW25Jbv8="
    "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    "dots-cache-1:7rLGfL7RW4kGLIv+mJnwF7Se/g+27YrgQkhD+1SBuLs="
  ];
in
{
  inherit
    substituters
    trustedPublicKeys
    niks3Url
    niks3Port
    ;
}
