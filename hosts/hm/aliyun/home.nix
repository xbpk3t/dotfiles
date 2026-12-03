{
  config,
  lib,
  mylib,
  ...
}:
{
  imports = [
    (mylib.relativeToRoot "home/hm")
    (mylib.relativeToRoot "secrets/default.nix")
    # 透明出网：mihomo TUN（HM user service）。
    (mylib.relativeToRoot "home/hm/mihomo.nix")
  ];

  # Claude Code 在 root 下需要 IS_SANDBOX；PA 只授权 root。
  home.sessionVariables.IS_SANDBOX = "1";

  # 单份 fleet secret；age key 由 first-contact 从控制节点下发。
  sops.age.keyFile = lib.mkForce "${config.home.homeDirectory}/.config/sops/age/keys.txt";

  modules.hm.nezha = {
    enable = true;
    # 新节点 UUID，不复用 lightvela 或已掉线的旧 aliyun PA。
    uuid = "ee928b09-b569-4f48-aab2-a459107411d6";
  };
}
