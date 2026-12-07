# sd：跨平台的 sed 替代（Rust）。
#
# 为什么需要：`sed -i` 在 macOS(BSD sed) 和 Linux(GNU sed) 上语义不同，
# 跨平台替换一直是个坑。sd 用 Rust 写，两边行为一致，语法也更直接：
#
#   sd 'old' 'new' file
#
# replace() 是 zsh 函数而不是 writeShellScriptBin：它需要在**当前交互 shell**
# 所在的 git 仓库里工作，做成独立脚本只会多一层 PATH/仓库根定位的依赖。
#
# 设计取舍（对齐 babarot/dotfiles 的实现）：
#   - 只改 git 跟踪的文件（git grep -lz，-E 与 sd 的 Rust regex 语义对齐），
#     不误伤 untracked / build 产物；
#   - 用 -z + xargs -0，正确处理含空格/换行的文件名；
#   - 不加 xargs -r：BSD xargs 不一定支持；
#   - 默认按正则解释（sd 的默认行为）；要字面量匹配请直接用 `sd -F`；
#   - 改完不自动 `git add`，留给人在 `git diff` 里确认。
#
# 为什么没有 `modules.devops.sd.enable` 开关：
#   同目录的 cf/cicd/direnv/yazi 等是 host 可选项，但 sd 属于「shell 基础工具」，
#   和 home/core/shell/zsh.nix 里的 bat / fd / ripgrep / eza 同级——那些是
#   无门控的 `programs.*`，所有 host 无条件生效。sd 跟同一类，不开开关；
#   将来要关就改 host 的 imports，而不是多一个永远为 true 的 option。
{ pkgs, lib, ... }:
{
  home.packages = [ pkgs.sd ];

  programs.zsh.initContent = lib.mkAfter ''
    # replace <pattern> [replacement]
    #   0 参数  → 报错并打印用法
    #   1 参数  → 只预览：列出命中 <pattern> 的 git 跟踪文件，不修改
    #   ≥2 参数 → 实际替换：只改上面这些文件
    # <pattern> 默认按正则解释；要字面量匹配，直接 `sd -F`。
    replace() {
      emulate -L zsh

      if (( $# == 0 )); then
        print -u2 'usage: replace <pattern> [replacement]'
        print -u2 '  replace <pattern>               # 预览命中文件，不改'
        print -u2 '  replace <pattern> <replacement> # 替换（正则；字面量用 sd -F）'
        return 1
      fi

      if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        print -u2 'replace: not inside a git work tree'
        return 1
      fi

      local pattern=$1
      # 只扫一次工作树：-q 探测与 -l 列表合并成一次 git grep。
      local files
      # 依赖 zsh：$(...) 保留 NUL；bash 会丢弃 NUL 并把多文件名粘接成一个。
      files=$(git grep -lz -E -e "$pattern" 2>/dev/null)
      if [[ -z $files ]]; then
        print -u2 "replace: no git-tracked file matches: $pattern"
        return 0
      fi

      if (( $# == 1 )); then
        print -rn -- "$files" | tr '\0' '\n'
        return 0
      fi

      print -rn -- "$files" | xargs -0 sd -- "$pattern" "$2"
    }
  '';
}
