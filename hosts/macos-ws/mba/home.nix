{ mylib, ... }: {
  imports = [
    (mylib.relativeToRoot "secrets/default.nix")
    (mylib.relativeToRoot "home/core")
    (mylib.relativeToRoot "home/darwin")
  ];

  # nix develop / nix-shell 默认只能进 bash；nix-your-shell 让它们直接进当前 zsh。
  # 开关就是 HM 自带的 programs.nix-your-shell.enable（不加自定义 modules.* 层）。
  # zsh 集成默认跟随 home.shell.enableZshIntegration（默认 true）。
  programs.nix-your-shell.enable = true;

  modules = {
    # 漂移检测：扫 ~/.local/bin 等目录，只打一行摘要 + 写 JSON。
    audit.stray-bins.enable = true;

    infra = {
      basePackages.enable = true;
      # NOTE(size-gate): android-tools + scrcpy 在 darwin deny（合计 ~3 GiB，
      # 见 .taskfile/nix/size-budgets.yaml）。需要 adb 时用 `nix shell nixpkgs#android-tools`。
      android.enable = false;
      nix-tools = {
        enable = true;
        packaging.enable = true;
        analysis.enable = true;
      };
      nh.enable = true;
      networking.enable = true;
    };

    os = {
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
      # yazi：mac 上用 Finder/终端自带的文件管理习惯，不开。
      # 关掉时 stylix 的 yazi target 必须一起关（否则会往
      # ~/.config/yazi/theme.toml 写一份没人读的主题文件）。
      yazi.enable = false;
      # herdr-app：mac 侧原本走 brew cask（modules/darwin/desktop/brew.nix）；
      # 改用 llm-agents 的包，两平台共用同一份链法。
      # ⚠ 启用后要记得把 brew.nix 里的 "herdr-app" cask 删掉，否则两套并存。
      herdr-app.enable = true;
      ssh = {
        enable = true;
      };
      # PR TUI（nixpkgs）+ review-first diff（herdr-reviewr plugin）；herdr keys: ctrl+alt+p / d
      hunk.enable = false;
      # 评审 agent diff 的另一个入口：tuicr（见 home/base/devops/tuicr.nix）。
      tuicr.enable = true;
      # Rex：app 自带 server（services.rex 在 darwin 会报错），二进制也由 cask 提供，
      # 这里只让它写 ~/.config/rex/init.lua。
      rex = {
        enable = true;
        server = false;
        installCli = false;
      };
      fetch = {
        enable = true;
        driver = "macchina";
      };
    };

    desktop = {
      stylix.enable = true;

      # Host plan during herdr trial: cmux remains daily Terminal/cockpit.
      # Ghostty wide window was the preferred herdr host in eval — flip when ready;
      # do not force herdr into GoLand narrow terminal.
      ghostty.enable = false;

      zed.enable = true;
    };

    AI = {
      apm.enable = true;
      ocr.enable = true;
      codex.enable = false;
      claude = {
        enable = true;
        permissionMode = "yolo";
      };
      # dsh 配置走 ~/.dsh/cordis.patch.yml（home 层），见 home/base/AI/dsh.nix
      dsh.enable = false;

      # Dim alpha（macOS arm64 有官方平台包）。权限 commandRules / hooks /
      # schedule 在 SQLite 里，见 home/base/AI/dimcode.nix 底部注释。
      dimcode.enable = true;

      dagu = {
        enable = true;
        # 单机只需要月历 DAG，不需要把健康检查端口暴露到所有接口。
        schedulerPort = 0;
      };

      skills.enable = true;
      # isDesktop 在 darwin 上默认就是 true（mcp.nix），无需显式声明。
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
      # NOTE(size-gate): rust 工具链当前 deny（独占 ~1.5 GiB，见
      # .taskfile/nix/size-budgets.yaml）。要写 Rust 用 `nix develop` 的 devShell。
      rust.enable = false;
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
      helm.enable = true;
      docker-cli.enable = true;
      colima.enable = true;
    };

    langs.golang.scaffolding.enable = true;

    works = {
      crawler.enable = true;
      recon.enable = true;
      test.enable = true;
    };

    zzz.enable = true;
    darwin.basePackages.enable = true;
    darwin.default-apps.enable = true;
  };
}
