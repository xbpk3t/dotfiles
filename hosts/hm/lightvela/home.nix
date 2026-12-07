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
  ]
  ++ map mylib.relativeToRoot [
    # 透明出网：mihomo TUN（HM user service，复用 lib/mihomo/client-config.nix）。
    "home/hm/mihomo.nix"

    # dev 环境：与 macos-ws / vps-dev 同一套 home/base 开关，节点显式 import。
    "home/base/devops/direnv.nix"
    "home/base/devops/docs-alfred.nix"
    "home/base/devops/helix.nix"
    # home/core/shell/zsh.nix 的 `yz` 别名引用 modules.devops.yazi 的 option，
    # standalone HM 走 home/hm/default.nix 导入整个 home/core/shell，必须显式
    # 导入 option 定义所在模块，否则求值报 attribute 'yazi' missing。
    "home/base/devops/yazi.nix"
    "home/base/infra/nix-tools.nix"
    "home/base/langs"

    # host 的 modules.AI.* 开关需要这些 option 定义；不 import dagu
    # （它的顶层 config 引用在 standalone HM 里会触发 infinite recursion）。
    "home/base/AI/apm.nix"
    "home/base/AI/claude.nix"
    "home/base/AI/dimcode.nix"
    "home/base/AI/codex.nix"
    "home/base/AI/dsh.nix"
    "home/base/AI/mcp.nix"
    "home/base/AI/ocr.nix"
    "home/base/AI/opencode.nix"
    "home/base/AI/skills.nix"
  ];

  # 厂商 PA 当前授权的是 root（hermes-workbench-client）；不建 luck。
  # home.username 由 home/hm/default.nix 从 meta.nix 的 ssh.user 派生；
  # homeDirectory/stateVersion 由 home/core/init.nix 派生。
  home = {
    # Claude Code 2.1.325 refuses bypassPermissions when getuid()==0 unless
    # IS_SANDBOX=1. The PA is the vendor's systemd-nspawn sandbox and root is
    # the only authorized account; declaring it here avoids a second HM user
    # plus duplicate sops credentials just for the root check.
    sessionVariables.IS_SANDBOX = "1";
  };

  # Single fleet secret file; the PA uses the fleet master key.
  # Derive from homeDirectory so a non-root platform user only changes meta.nix.
  sops.age.keyFile = lib.mkForce "${config.home.homeDirectory}/.config/sops/age/keys.txt";

  # `ff` 系统信息入口；其他 host 走 modules.devops.fetch，hm 轨也补上。
  modules = {
    devops = {
      # docs-alfred CLIs（flake 提供；开关在 host 层决定装哪些）。
      docs-alfred = {
        enable = true;
        cli = {
          docs-cli.enable = true;
          data-cli.enable = true;
          dots.enable = true;
          skx.enable = true;
          ccx.enable = true;
        };
      };

      fetch = {
        enable = true;
        driver = "microfetch";
      };

      helix.enable = true;
      direnv.enable = false;
    };

    infra.nix-tools.enable = true;

    langs = {
      # PA 的持久卷是 819200 inode 的 XFS project quota（字节从来不是瓶颈），
      # 所以按组裁剪：主技术栈（Go / TS / Python）保留，桌面向的工具链和
      # LSP 组不开。新增分组不会自动进入这里（lsp 用显式 groups 列表）。
      basePackages.enable = false;

      lsp = {
        enable = true;
        # 只装 Go / Python 三个语言服务：gopls / pyright / ruff。
        groups = [
          "go"
          "python"
        ];
      };

      treefmt.enable = true;

      golang = {
        enable = true;
        # 核心 + lint 保留；codegen / release / test / gotools 按需再开。
        quality.enable = true;
        codegen.enable = false;
        release.enable = false;
        test.enable = false;
      };

      python.enable = true;

      ts = {
        enable = true;
        # nodejs / pnpm / typescript + lint/format 保留；
        # bun/tsx、npm-check、yaml LSP 不开。
        quality.enable = true;
        runtime.enable = false;
        deps.enable = false;
        yaml.enable = false;
      };
    };

    hm.nezha = {
      enable = true;
      uuid = "42ff60cb-0845-4a85-bb67-509475d7e05f";
    };

    AI = {
      apm.enable = true;
      ocr.enable = true;
      dimcode.enable = true;
      claude = {
        enable = true;
        permissionMode = "yolo";
      };
      skills.enable = true;
      mcp.isDesktop = false;
    };
  };
}
