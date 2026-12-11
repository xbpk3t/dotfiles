# 提示符。和 zsh 的关系只有 `enableZshIntegration = true`：换 shell 时改那一行，
# 提示符配置本身不动（starship 是跨 shell 的）。
{ lib, ... }:
{
  programs = {
    starship = {
      enable = true;

      enableZshIntegration = true;

      # 使用提供的 starship.toml 配置
      settings = {
        # Get editor completions based on the config schema
        "$schema" = "https://starship.rs/config-schema.json";

        format = lib.concatStrings [
          "$all"
          "$character"
        ];

        right_format = lib.concatStrings [
          #            "$time"
          "$cmd_duration"
        ];

        # Inserts a blank line between shell prompts
        add_newline = true;

        # Replace the '❯' symbol in the prompt with '➜'
        character = {
          success_symbol = "[➜](bold green)";
          error_symbol = "[➜](bold red)";
        };

        # 开启time
        time = {
          disabled = true;
          format = " [$time]($style)"; # 前面有空格，在路径行末尾显示
          time_format = "%T"; # 24 小时制，显示小时:分钟:秒
          style = "bright-cyan";
        };

        # Disable the package module, hiding it from the prompt completely
        package = {
          disabled = true;
        };

        directory = {
          truncation_length = 0;
          truncate_to_repo = false;
          style = "bold #82AAFF";
        };

        git_branch = {
          format = "[$symbol$branch(:$remote_branch)]($style) ";
        };

        git_status = {
          style = "bold #82AAFF";
        };

        #      env_var = {
        #        all_proxy = {
        #          variable = "all_proxy";
        #          format = "[$env_value]($style) ";
        #          default = "";
        #          style = "bold #82AAFF";
        #        };
        #      };

        cmd_duration = {
          format = "[$duration]($style) ";
          min_time = 0; # 单位：ms，500ms 即 0.5 秒
          style = "bright-yellow";
        };

        hostname = {
          disabled = true;
        };

        username = {
          disabled = true;
        };

        os = {
          disabled = true;
          #        symbols = {
          #          Ubuntu = "󰕈 ";
          #        };
        };
      };
    };
  };
}
