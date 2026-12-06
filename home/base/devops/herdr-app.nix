# herdr-app 的配置文件纳管（CHANGES-TODO T17）。
#
# ── 为什么不「用 nix 生成配置」──────────────────────────────────────────────
# herdr-app 的 settings.json / keys.json 是**双向**的：app 的 Settings 界面会
# 直接写回这两个文件（以及 layouts/ 下每次启动都重写的 .state/）。用
# home.file 生成 store 副本的后果有两个：
#   1. 下一次 activation 会把 GUI 里的改动 clobber 掉；
#   2. GUI 改动根本落不回 repo。
# 所以这里用 mkOutOfStoreSymlink 指回工作树：app 写 → 落到 repo → 可以 commit。
# 代价是 repo 必须可写，且不能在 activation 时被当成 store path 处理。
#
# ── 为什么只链「人的文件」，不整目录链 ───────────────────────────────────────
# ~/.config/herdr-app/ 里混着 app state（socket、data/、layouts/.state/）。
# 整目录链会把 app 的运行时状态也塞进 repo。所以：
#   - 顶层只链明确属于「人的配置」的文件，且**存在才链**（lib.filter pathExists）
#   - layouts/ mods/ themes/ 逐条目链接，跳过 . 开头的状态文件
#
# ── 为什么 herdr-core 不进 home.packages ────────────────────────────────────
# 见 home/hm/default.nix:9-11：core 的包与 wrapper 走 first-contact 的
# ~/.local/bin；HM 再装一份 ~/.nix-profile/bin/hc 会 shadow 掉那些
# socket-aware wrapper，herdr-app 选错 socket。所以这里只装 app。
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.devops.herdr-app;

  # repo 里的 raw 配置目录。用运行时绝对路径，不用 mylib.relativeToRoot：
  # 后者返回 path 类型，会被拷进 store，mkOutOfStoreSymlink 就失效了。
  #
  # 为什么放仓库根的 files/ 而不是 home/base/devops/herdr-app/：
  # home/base/devops/default.nix 用 mylib.scanPaths，会把任何子目录都当 nix 模块
  # 导入 —— 里面没有 default.nix 就会报 path does not exist。files/ 不被任何
  # scanPaths 覆盖，适合放这种纯数据目录。
  rawDir = "${config.home.homeDirectory}/Desktop/dotfiles/files/herdr-app";

  # 顶层「人的文件」。都存在才链；programs.json / AGENTS.local.md 是可选的，
  # 没有就跳过（AGENTS.md 由 app 自己每次启动重写，不该由 nix 管）。
  topFiles = [
    "settings.json"
    "keys.json"
    "programs.json"
    "AGENTS.local.md"
  ];

  # 这些目录里的每个条目单独链，跳过 . 开头的运行时状态。
  entryDirs = [
    "layouts"
    "mods"
    "themes"
  ];

  # 只保留 repo 里真实存在的条目。用 builtins.pathExists 而不是 tryEval：
  # 路径不存在是正常情况（第一版可能只放 settings.json），不是错误。
  existing = lib.filter (name: builtins.pathExists (rawDir + "/${name}")) topFiles;

  existingEntries =
    dir:
    let
      dirPath = rawDir + "/${dir}";
    in
    if !(builtins.pathExists dirPath) then
      [ ]
    else
      lib.filter (name: !(lib.hasPrefix "." name)) (builtins.attrNames (builtins.readDir dirPath));
in
{
  options.modules.devops.herdr-app = {
    enable = lib.mkEnableOption "Herdr desktop app with dotfiles-managed config (raw files symlinked back into the repo)";
  };

  config = lib.mkIf cfg.enable {
    # app 本体。core 刻意不在这里（见文件头）。
    home.packages = [
      inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr-app
    ];

    # 顶层文件 + 子目录逐条目：~/.config/herdr-app/<name> 与 <dir>/<entry>。
    # 全部指向工作树，app 写回就落到 repo。
    home.file = lib.mkMerge [
      (lib.listToAttrs (
        map (name: {
          name = ".config/herdr-app/${name}";
          value.source = config.lib.file.mkOutOfStoreSymlink (rawDir + "/${name}");
        }) existing
      ))
      (lib.mkMerge (
        map (
          dir:
          lib.listToAttrs (
            map (entry: {
              name = ".config/herdr-app/${dir}/${entry}";
              value.source = config.lib.file.mkOutOfStoreSymlink (rawDir + "/${dir}/${entry}");
            }) (existingEntries dir)
          )
        ) entryDirs
      ))
    ];
  };
}
