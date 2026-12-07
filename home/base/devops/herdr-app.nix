# herdr-app 的配置纳管（CHANGES-TODO T17）。
#
# ── 边界：哪些能声明式，哪些不能 ────────────────────────────────────────────
# 能（人写的、低频改、可 diff）：
#   keys.json            全局键位（alt-1..9 切 space、alt-hjkl 切 pane 等）
#   programs.json        外部程序映射
#   AGENTS.local.md      给 agent 的项目补充说明
#   themes/<name>.json   主题（也可以是 nix 生成的产物）
#   layouts/<name>.json  布局的静态部分
#   mods/<name>/         插件（raw JS，别塞进 nix 多行字符串：会丢高亮/lint/格式化）
#
# 不能（app 自己写的状态）：
#   settings.json        Settings 界面每次保存都会重写（见下面 NOTE）
#   layouts/.state/      点击/展开状态，app 每次启动重写
#   data/、socket 等     运行态，不是配置
#
# 所以这里只链「存在的人的文件」，且**不链整目录**：~/.config/herdr-app/ 里混着
# 运行态，整目录 mkOutOfStoreSymlink 会把 app state 一起拖进 repo。
#
# ── NOTE: settings.json 为什么不纳管 ────────────────────────────────────────
# 可以用 nix 纳管 ~/.config/herdr-app/settings.json，但暂时没处理。
# 原因：settings.json 由 GUI 频繁写入，纳管会导致「GUI 改了 → 下次 rebuild 被覆盖」
# （home.file 是 store 只读副本）；就算用 mkOutOfStoreSymlink 指回工作树，
# 每调一次设置都会让 repo 变脏，而它的内容（字体/主题/缩放）又高度随机器变。
# 如果将来要纳管，正确做法是逐条目 mkOutOfStoreSymlink 指回工作树的可变路径，
# 而不是复制进 store —— 也就是本文件对 keys.json 的做法。
#
# ── 为什么用 mkOutOfStoreSymlink 而不是 home.file ──────────────────────────
# 这些文件是双向的：app 的 UI 也会写（Settings 写 settings.json、布局会落盘）。
# home.file 生成 store 副本，下一次 activation 会把 GUI 的改动 clobber 掉，
# 且 GUI 改动永远落不回 repo。out-of-store 链接让「app 写 → 落到 repo → 可 commit」。
# 代价：repo 必须可写，且这些文件不能是 store path。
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
  # 后者返回 path 类型，flake 求值时会被拷进 store，mkOutOfStoreSymlink 就失效了。
  #
  # 默认指向**主 checkout**（~/Desktop/dotfiles），不是 .worktrees/ 下的工作树 ——
  # 部署出去的配置必须指向长期存在的目录。在 worktree 里工作时想链 worktree 的
  # files/，用 modules.devops.herdr-app.repoRoot 覆盖。
  #
  # 为什么放仓库根的 files/ 而不是 home/base/devops/herdr-app/：
  # home/base/devops/default.nix 用 mylib.scanPaths，会把任何子目录都当 nix 模块
  # 导入 —— 里面没有 default.nix 就会报 path does not exist。files/ 不被任何
  # scanPaths 覆盖，适合放这种纯数据目录。
  rawDir = "${cfg.repoRoot}/files/herdr-app";

  # 顶层「人的文件」：都存在才链。settings.json 刻意不在列表里，见文件头 NOTE。
  # programs.json / AGENTS.local.md 可选，没有就跳过（AGENTS.md 由 app 每次启动
  # 重写，不该由 nix 管）。
  topFiles = [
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
  # 路径不存在是正常情况（第一版可能只放 keys.json），不是错误。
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
    enable = lib.mkEnableOption "Herdr desktop app (config files symlinked back into the repo when present)";

    repoRoot = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Desktop/dotfiles";
      description = ''
        Absolute path of the dotfiles checkout that holds `files/herdr-app/`.
        Defaults to the main checkout; override with a worktree path when you
        want to version config from `.worktrees/<name>/files/herdr-app`.

        Must be an absolute runtime path — a nix path value would be copied
        into the store and mkOutOfStoreSymlink would point at a read-only copy.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # app 本体。core 刻意不在这里（见文件头）。
    home.packages = [
      inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr-app
    ];

    # 顶层文件 + 子目录逐条目：~/.config/herdr-app/<name> 与 <dir>/<entry>。
    # 全部指向工作树，app 写回就落到 repo。repo 里没有文件时这里什么都不链，
    # app 完全按自己的默认状态跑（这是当前选择：settings.json 不纳管）。
    #
    # force = true：这些目标文件正是 app GUI 先写过的地方。本模块的落地流程是
    # 「在 app 里配好 → 拷进 files/herdr-app/ → rebuild」，rebuild 时目标已存在
    # 且是普通文件，不加 force 会让 activation 以 "Existing file ... is in the way"
    # 中止（den 的 mkHomeManagerModule 设了 backupFileExtension = null，不会自动备份）。
    # 前提是文件已提交到 repo；force 会删掉本地旧文件。
    home.file = lib.mkMerge [
      (lib.listToAttrs (
        map (name: {
          name = ".config/herdr-app/${name}";
          value = {
            source = config.lib.file.mkOutOfStoreSymlink (rawDir + "/${name}");
            force = true;
          };
        }) existing
      ))
      (lib.mkMerge (
        map (
          dir:
          lib.listToAttrs (
            map (entry: {
              name = ".config/herdr-app/${dir}/${entry}";
              value = {
                source = config.lib.file.mkOutOfStoreSymlink (rawDir + "/${dir}/${entry}");
                force = true;
              };
            }) (existingEntries dir)
          )
        ) entryDirs
      ))
    ];
  };
}
