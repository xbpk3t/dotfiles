let
  # 统一维护可用 cache 列表（仅保留有对应 public key 的源）。
  substituters = [
    "https://cache.nixos.org"
    # "https://cache.garnix.io"
    "https://nix-community.cachix.org"
    "https://watersucks.cachix.org"
    "https://cache.numtide.com"
    # 自建 niks3（dev，仅 tailnet 可达）。Hydra 构建产物经 post-build-hook 推送。
    "http://100.101.189.7:5753"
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
  inherit substituters trustedPublicKeys;
}
