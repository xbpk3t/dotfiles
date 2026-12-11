# nushell：和 zsh 并列的另一个 shell 实现（不是 zsh 的工具）。
# nixos-anywhere / 运维脚本里用 nu，日常交互仍用 zsh。
{ pkgs, editorMeta, ... }:
{
  programs = {
    nushell = {
      enable = true;
      # 保持 legacy 行为，匹配当前 home.stateVersion；同时消除默认值变更警告。
      loadSessionVariables = false;

      # 环境变量配置
      environmentVariables = {
        # 编辑器配置
        EDITOR = editorMeta.command;
        VISUAL = editorMeta.command;
      };

      # Nushell 核心设置
      settings = {
        # 关闭欢迎信息
        show_banner = false;

        # 历史配置
        history = {
          file_size = 1 * 1024 * 1024; # 1MB
          max_size = 100000;
          sync_on_enter = true;
          file_format = "sqlite";
        };

        # 完成配置
        completions = {
          external = {
            enable = true;
            max_results = 100;
            completer = {
              # 使用外部完成器
              case_sensitive = false;
            };
          };
        };

        # 错误显示
        error_style = "fancy";
        display_errors = {
          exit_code = true;
        };

        # 表格显示
        table = {
          mode = "rounded"; # rounded,basic,compact,compact_double,light,thin
          index_mode = "always"; # always,never,auto
          trim = {
            methodology = "truncating"; # wrapping,truncating
            max_length = 80;
          };
        };

        # 文件大小显示
        filesize = {
          metric = true; # 使用公制 (KB, MB) 而不是二进制 (KiB, MiB)
          format = "auto"; # auto,b,kb,kib,mb,mib,gb,gib,tb,tib,pb,pib,eb,eib,zb,zib
        };

        # 钩子配置
        hooks = {
          pre_execution = "";
          pre_prompt = "";
        };
      };

      plugins = with pkgs.nushellPlugins; [
        # 格式支持插件
        formats
        # 可以添加更多插件：
        # inc
        # query
        # gstat
      ];
    };
  };

  # nu-lint：仓库 .nu 脚本的 linter（规则在 .github/linters/nu-lint.toml）。
  # pre-commit 的 nu-lint hook 与 CI devShell 通过 lib/precommit-tools.nix 装同一个包，
  # 这里装一份是为了本地交互环境能直接跑 `nu-lint check`。
  home.packages = [ pkgs.nu-lint ];
}
