{
  hostMeta,
  mylib,
  ...
}:
let
  tailnetIp = hostMeta.tailscale.ip;
in
{
  imports = [
    ../../_base/nixos-vps/home.nix
  ]
  ++ map mylib.relativeToRoot [
    # server 是 curated cockpit：不整包 import home/base。
    "home/base/devops/rclone.nix"
    "home/base/devops/ghui.nix"
    "home/base/devops/hunk.nix"
    "home/base/devops/herdr-core.nix"
    "home/base/devops/yazi.nix"
    "home/base/langs/lsp.nix"
    "home/base/devops/helix.nix"
    "home/base/AI/claude.nix"
    # claude.nix 会 mkDefault 打开 modules.AI.mcp.enable；单独 import agent
    # 文件的 host 必须同时 import mcp.nix 来声明该 option（见 mcp.nix 注释）。
    "home/base/AI/mcp.nix"
    "home/base/AI/skills.nix"
    "home/base/AI/dagu.nix"
    # claude.nix 的 MCP gating 需要 mcp.nix 的 option 定义（aef5d1fd）；
    # mcp.nix 又引用 codex 的 option，两者成对 import。
    "home/base/AI/codex.nix"
    "home/base/AI/mcp.nix"
  ];

  modules = {
    devops = {
      helix.enable = true;

      herdr-core = {
        enable = true;
        settings.restore_screen = true;
      };

      rclone.enable = false;
      hunk.enable = false;
      ssh.enable = false;
    };

    AI = {
      claude.enable = true;
      skills.enable = true;
      dagu = {
        enable = true;
        # 只跑 scheduler；web UI 已关闭。
        web.enable = false;
        # 避开 VPS 上 Bifrost（LLM 网关）的 8090 和给 qbittorrent 预留的 8080。
        host = tailnetIp;
        port = 8081;
        schedulerPort = 8091;
      };
    };
  };

  # compose 服务通过 external edge 网络暴露给 dev 上的 host Caddy；
  # edge 网络由 cntr.nu 幂等创建。
  home.sessionVariables.EDGE_NETWORK_EXTERNAL = "true";
}
