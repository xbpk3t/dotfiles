# NixOS 桌面类型层的 home 开关。
#
# 口径（N2-A）：macos-ws 当前全集 − Darwin-only（colima / modules.darwin.*）
# ＋ 旧 nixos-ws 独有项（ms.k8s、ms.gateway.grpc、xdg）。
# 节点只写差异；想整类调整改这里。
{ mylib, ... }:
{
  imports = [
    (mylib.relativeToRoot "secrets/default.nix")
    (mylib.relativeToRoot "home/core")
    (mylib.relativeToRoot "home/base")
    (mylib.relativeToRoot "home/nixos")
  ];

  modules = {
    infra = {
      basePackages.enable = true;
      # 旧 nixos-ws 显式关闭 adb/fastboot 工具集；需要时在节点覆盖。
      android.enable = false;
      nix-tools = {
        enable = true;
        packaging.enable = true;
        analysis.enable = true;
      };
      nh.enable = true;
      networking.enable = true;
    };

    kernel = {
      basePackages.enable = true;
      disk.enable = true;
      gpg.enable = true;
      network.enable = true;
      ssh.enable = true;
    };

    devops = {
      basePackages.enable = true;
      cicd.enable = true;
      cf.enable = true;
      helix.enable = true;
      rclone.enable = true;
      tf = {
        enable = true;
        opentofu.enable = true;
        terramate.enable = true;
        lint.enable = true;
        ansible.enable = true;
      };
      yazi.enable = true;
      ssh.enable = true;
      hunk.enable = false;
      fetch = {
        enable = true;
        driver = "macchina";
      };
    };

    desktop = {
      stylix.enable = true;
      gnome.enable = true;
      # Raycast 风格启动器；GNOME 扩展 + 快捷键一并由该模块管理。
      vicinae.enable = true;
      # 旧 nixos-ws 显式关闭；需要时在节点覆盖。
      zed.enable = false;
      ghostty.enable = false;
      firefox.enable = false;
    };

    AI = {
      apm.enable = true;
      ocr.enable = true;
      codex.enable = false;
      claude = {
        enable = true;
        permissionMode = "yolo";
      };
      dsh.enable = false;
      dagu = {
        enable = true;
        schedulerPort = 0;
      };
      skills.enable = true;
      mcp.isDesktop = true;
    };

    langs = {
      basePackages.enable = true;
      golang = {
        enable = true;
        gotools.enable = true;
      };
      markdown.enable = true;
      pandoc.enable = true;
      python.enable = true;
      rust.enable = true;
      treefmt.enable = true;
      ts.enable = true;
      lsp.enable = true;
    };

    ms = {
      gateway = {
        enable = true;
        caddy.enable = true;
        grpc.enable = true;
      };
      k8s = {
        enable = true;
        core.enable = true;
        cluster.enable = true;
      };
      helm.enable = true;
      docker-cli.enable = true;
    };

    sys.basePackages.enable = true;

    works = {
      crawler.enable = true;
      recon.enable = true;
      test.enable = true;
    };

    zzz.enable = true;
    xdg.enable = true;
  };
}
