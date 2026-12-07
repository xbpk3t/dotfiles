# OS 层：让单机作为 Unix 正常工作所需的用户态工具（系统面向，不是 shell）。
#
# 边界（防 bias）：
#   - 要用来维护这台机器（磁盘/压缩/gpg/ssh/网络诊断）→ 本层
#   - 只在交互式 shell 里用（bat/eza/fd/rg/zoxide）→ home/core/shell
#   - 跨机服务（tailscale/mihomo/nezha）→ modules/nixos/infra
{
  mylib,
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.modules.os.basePackages;
in
{
  options.modules.os.basePackages.enable =
    lib.mkEnableOption "base OS/system CLI (compression / disk / HTTP tools)";

  imports = mylib.scanPaths ./.;

  config.home.packages = lib.optionals cfg.enable (
    with pkgs;
    [
      # 分类3：基础系统与文本处理工具

      # 基础工具

      # tags(desc): 基础工具 > Unix工具集 > 系统命令
      # coreutils

      # tags(desc): 基础工具 > 文件检索 > Unix
      # findutils
      # # tags(desc): 基础工具 > diff比较 > Unix
      # diffutils
      # # tags(desc): 基础工具 > 文本处理 > awk
      # gawk
      # # tags(desc): 基础工具 > 文本处理 > sed
      # gnused

      # 其他实用工具
      # tags(desc): 基础工具 > 监控观察 > 实时刷新
      # watch
      # rsync

      # 压缩工具
      ouch-rar
      xz
      zstd
    ]
    ++ [
      # === 磁盘使用分析 ===

      dua # du 替代（Rust）
      gdu # du 替代（Go）
      dysk # df 替代（Rust）
    ]
    ++ [

      xh # curl 替代（Rust）
      httpie
      httpyac
    ]
    ++ [
      curl
      # wget
      # screen
      # tree
      file
      which
      # dos2unix
    ]
    ++ [
      shellcheck
      shfmt
    ]
    ++ [ gum ]
  );
}
