{
  config,
  lib,
  pkgs,
  ...
}:
# Vicinae：Raycast 风格启动器（替代 GNOME 自带的应用网格）。
#
# ── 为什么放在 home/base/desktop/ 而不是 home/nixos/ ─────────────────────────
# 语义上这是「桌面才用得上的 GUI app」，和同目录的 firefox / ghostty / zed 同类。
# 放 home/nixos/ 等于把「GNOME 启动器」伪装成「NixOS 系统能力」，反而更难找。
#
# 跨平台由 enable 开关兜住，不由目录兜住：
#   - home/darwin/default.nix 有 `imports = [ ../base ]`，macOS 也会求值本文件；
#   - vicinae 本身支持 macOS，但本仓 macos-ws 不开这个开关，那边不产生配置；
#   - Linux-only 的部分（GNOME 扩展包）单独用 hostPlatform 包一层，
#     避免 Darwin 求值时触碰不存在的 pkgs.gnomeExtensions。
#
# ── 为什么 GNOME 的 dconf 设置也收在这里 ────────────────────────────────────
# 「装扩展包」「在 GNOME 里启用它」「给它绑快捷键」是同一件事的三个面，
# 拆在三个文件里，任一件漏了都是静默失效（装了没启用 / 启用了但没键可触发）。
# 所以本文件把 vicinae 的三件套收拢，gnome.nix 保持「GNOME 通用调优」的定位。
#
# 合并语义（依据 home-manager 的 modules/lib/types.nix 与 modules/lib/gvariant.nix）：
#   - dconf.settings 是 attrsOf (attrsOf gvariant)，按 path 合并；
#   - enabled-extensions / custom-keybindings 是 gvariant 数组，
#     gvariant.merge 对同类型数组做 concatenate，
#     所以这里 append 不会覆盖 gnome.nix 里已有的扩展。
# （本仓没有为它单独写测试文件；上面是上游实现的行为，不是本仓自造的断言。）
let
  cfg = config.modules.desktop.vicinae;

  # 扩展 UUID，与 pkgs.gnomeExtensions.vicinae.extensionUuid 一致。
  # 不直接引用包属性：那个包是 Linux-only，Darwin 求值会失败。
  gnomeExtensionUuid = "vicinae@dagimg-dot";

  # 触发键。
  # 刻意避开 Super+Space：GNOME 默认拿它切输入源，而本机跑 fcitx5
  # （modules/nixos/desktop/fcitx5.nix），两个都抢这个键会互相打架。
  # Super+Return 在 GNOME 里默认未占用（默认终端是 Ctrl+Alt+T）。
  toggleBinding = "<Super>Return";
in
{
  options.modules.desktop.vicinae = {
    enable = lib.mkEnableOption "Vicinae launcher (GNOME integration included)";
  };

  # 用 mkMerge + 多个 mkIf，而不是 `mkIf ... // optionalAttrs`：
  # `//` 会在定义 config 顶层结构时就求值 cfg.enable，
  # 而 cfg 又来自 config 自己 → infinite recursion。
  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      programs.vicinae = {
        enable = true;

        # 显式指定 nixpkgs 版本（Hydra 构建，无需 vicinae.cachix）。
        # 写出来是为了表明「我们吃的是 nixpkgs 那份」，也方便将来单独 pin。
        package = pkgs.vicinae;

        # GUI 里改设置不被 HM 覆盖。
        # 注意：settings 里声明的键仍然优先（通过 VICINAE_OVERRIDES），
        # 所以下面只声明「确定想要的」，其余留给 GUI。
        mutableSettings = true;

        systemd = {
          enable = true;
          # GNOME 40+ 会正常到达 graphical-session.target，用默认值即可。
          autoStart = true;
        };

        # 不装 Firefox 原生消息宿主。
        # 本仓 home.stateVersion = 24.11，而该 option 对 <26.11 默认是 true，
        # 会往 ~/.mozilla 写一份用不到的 native-messaging-host。
        enableFirefoxIntegration = false;

        # ── 扩展 ────────────────────────────────────────────────
        # 默认为空：**刷完系统后在 vicinae GUI 里装**（官方扩展商店，
        # https://www.vicinae.com/extensions），不要在 Nix 里声明。
        #
        # 为什么默认不用声明式：`programs.vicinae.extensions` 走 buildNpmPackage，
        # 每个扩展都要跑一次 npm install（要 npmDepsHash 或 importNpmLock），
        # 而且上游一发新版就得重算 hash。4G 机器上每次 rebuild 都付这笔钱不划算。
        #
        # 什么时候值得改成声明式：
        #   1. 同一套扩展要在多台机器上完全一致（不靠 GUI 手装）
        #   2. 扩展版本需要跟 flake.lock 一起锁
        #
        # 写法（需要真实 hash，不要编）：
        #   extensions = [
        #     (config.lib.vicinae.mkRayCastExtension {
        #       name = "gif-search";
        #       rev = "<commit>";
        #       sha256 = "sha256-...";
        #       npmDepsHash = "sha256-...";
        #     })
        #   ];
        #
        # 本地开发的扩展用 mkExtension + src = ./path（不需要 rev/sha256）。
        extensions = [ ];

        settings = {
          # ── 外观交给 stylix ─────────────────────────────────
          # stylix 的 vicinae target（modules/vicinae/hm.nix）会接管：
          #   font.normal.{family,size}  ← fonts.sansSerif / sizes.applications
          #   theme.{light,dark}.name    ← 生成名为 "stylix" 的主题
          #   launcher_window.opacity    ← opacity.popups
          # 在这里重复声明会直接报 conflicting definition，所以本文件不碰这些键。
          # 想调字体/配色请改 stylix.nix，别改这里。

          # ── 行为 ────────────────────────────────────────────
          # 关掉窗口就回到根搜索，下次打开不会停在上次的深层页面。
          pop_to_root_on_close = true;
          # 点别处就收起（GNOME 扩展会把这个信号转给 vicinae）。
          close_on_focus_loss = true;
          # 根搜索不直接搜文件：会明显抬 CPU，且 vicinae 有独立的 files:search 命令。
          search_files_in_root = false;
          # 输入法预编辑串实时参与搜索。有 fcitx5 时必须开，
          # 否则中文还没上屏时的拼音搜不到东西。
          consider_preedit = true;

          # ── 全局快捷键 ──────────────────────────────────────
          # Hyper+Space = super+control+alt+shift + Space。
          # 注意：Wayland 下只有实现了 xx-hotkey-v1 的合成器（Hyprland / Niri）
          # 才吃这个键；GNOME(Mutter) 不支持，实际触发仍靠下面 dconf 的
          # custom-keybinding（<Super>Return）。这个键在 X11 / macOS 上才生效。
          global_shortcuts.toggle = "super+control+alt+shift+space";

          # 导航键位方案：default | vim | emacs。
          keybinding = "vim";

          # nixpkgs 包不走自更新，关掉「有新版本」提示。
          updates.show_notice = false;

          # 遥测：不发送系统信息（桌面环境 / 版本等）。
          telemetry.system_info = false;

          launcher_window = {
            # 注意：Mutter 不实现 wlr-layer-shell。
            # 这里的 enabled 是靠 GNOME 扩展「模拟」layer-shell 行为
            # （关 overview、点别处收起），不是真的协议。
            layer_shell.enabled = true;
            # 圆角 stylix 不管，由本模块自己定。
            rounding = 16;
            # compact 形态：根搜索只显示搜索条，输入后才展开成完整列表。
            compact_mode.enabled = true;
            # 状态栏浮在内容之上（上游默认值，显式钉住，避免 GUI 改完后与本仓漂移）。
            floating_status_bar = true;
          };
        };
      };

      # GNOME 侧：启用扩展 + 绑快捷键。
      dconf.settings = {
        "org/gnome/shell".enabled-extensions = [ gnomeExtensionUuid ];

        "org/gnome/settings-daemon/plugins/media-keys" = {
          custom-keybindings = [
            "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/vicinae/"
          ];
        };

        "org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/vicinae" = {
          name = "Vicinae";
          command = "${lib.getExe pkgs.vicinae} toggle";
          binding = toggleBinding;
        };
      };
    })

    # 扩展包：只在 Linux 侧装，且跟随 cfg.enable。
    #
    # 为什么走 home.packages 而不是 NixOS 的 environment.systemPackages：
    # 这是「某个用户的桌面偏好」，不是系统能力，和 vicinae 本体一样属于 home 层。
    #
    # 为什么 GNOME 能找到它：useUserPackages = true 会把 home profile 挂进
    # environment.profiles（/etc/profiles/per-user/$USER），
    # 而 XDG_DATA_DIRS 基于 profileRelativeSessionVariables 展开，
    # 所以 $profile/share/gnome-shell/extensions 在搜索路径里。
    (lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
      home.packages = [ pkgs.gnomeExtensions.vicinae ];
    })
  ];
}
