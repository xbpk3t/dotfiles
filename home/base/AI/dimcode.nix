{
  config,
  globals,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.AI.dimcode;

  # 原生 CLI 只认这几个 env（npm 启动器就是这么传的；它本身不用装，见
  # pkgs/dimcode 里的注释）。
  nativeCli = "${pkgs.dimcode}/libexec/dimcode/bin/dimcode";
  webAssets = "${pkgs.dimcode}/share/dimcode/web";
  modelConfigPath = "${config.home.homeDirectory}/.config/dim/model.json";

  # 实测 model.json 不是默认路径：把 HOME 指到临时目录并放好 model.json 后，
  # `account` / `models` 仍报 provider_not_found，必须显式传参。
  #
  # 注意 effort：`--effort` / DIM_EFFORT_LEVEL 只接受"有 capability 声明的
  # product provider"，配 --model-config 会直接报错（实测），所以 effort 只能
  # 写进 model.json 的 config.reasoning.effort。

  # 上游还没有 home-manager 模块（已提 issue），这里用一层 wrapper 顶替 npm
  # 启动器原本做的三件事：传 web 资源、关自更新、固定 --model-config。
  # 不写进 pkgs/dimcode：mode 是 home 级选择，不该让包的 hash 跟着变。
  #
  # writeShellApplication：构建期加 `set -euo pipefail` + shellcheck。
  # 脚本里只有 export / 数组拼接 / exec，没有依赖「失败继续」的逻辑；
  # 依赖全部是 store 绝对路径，不需要 runtimeInputs。
  dima = pkgs.writeShellApplication {
    name = "dima";
    text = ''
      export DIMCODE_WEB_ASSETS="${webAssets}"

      # dim 会把自身复制到 <home>/rust/dimcode-server 当 daemon，并支持
      # `dima update` 自替换安装目录；nix store 只读，直接关掉。
      export DIMCODE_DISABLE_AUTOUPDATER=1

      args=()
      ${lib.optionalString (cfg.mode == "model-config") ''
        args+=(--model-config "${modelConfigPath}")
      ''}
      exec "${nativeCli}" "''${args[@]}" "$@"
    '';
  };

  # dim 的 skills 只能来自 plugin（用户级 skills 目录完全不扫描）。plugin 的
  # 最小形态就是一个目录：dim-plugin.json 里写 `"skills": "skills"`，skills/
  # 下按 <id>/SKILL.md 放。直接把仓库里 agent-skills 共用的那份打包成 plugin。
  skillsPlugin = pkgs.runCommand "dim-skills-plugin" { } ''
    mkdir -p $out/skills
    cp -r ${./skills}/. $out/skills/
    cat > $out/dim-plugin.json <<'JSON'
    {
      "name": "dots-skills",
      "description": "Skills managed by the dots repo (shared with claude/codex via agent-skills)",
      "skills": "skills"
    }
    JSON
  '';

  # <home>/mcp.json 只收 stdio 条目（实测 http 条目写在文件里一律解不出来，
  # 报 "No MCP server is configured"），http 条目必须走 `dima mcp import` 落库。
  # 好消息：header 里的 ${VAR} 会在请求时展开（实测 context7 带模板真连上并
  # 列出了工具），所以 secret 不用进 store。
  mcpImportFile = pkgs.writeText "dim-mcp.json" (builtins.toJSON { inherit (cfg) mcpServers; });
in
{
  options.modules.AI.dimcode = with lib; {
    enable = mkEnableOption "Dim (dimcode alpha) coding agent";

    mode = mkOption {
      type = types.enum [
        "model-config"
        "provider"
      ];
      default = "model-config";
      description = ''
        - "model-config": 走 `~/.config/dim/model.json` + LLM gateway（本仓库
          的默认形态，模型/网关跟着 globals 走）
        - "provider": 不注入 --model-config，用 dim 自己的 `dima login`/account
          登录态和 provider 目录
      '';
    };

    contextWindow = mkOption {
      type = types.ints.positive;
      default = 1000000;
      description = "model.json 里声明的 contextWindow（模型真实容量）。";
    };

    maxOutputTokens = mkOption {
      type = types.ints.positive;
      default = 32768;
      description = "model.json 里的 maxOutputTokens / config.maxTokens。";
    };

    reasoningEffort = mkOption {
      type = types.nullOr types.str;
      default = "max";
      description = ''
        model.json 的 config.reasoning.effort（与 claude.nix 的
        CLAUDE_CODE_EFFORT_LEVEL 对齐）。null 表示不写这个字段。
        不能用 DIM_EFFORT_LEVEL 顶替：model-config 模式下它会被拒绝（实测）。
      '';
    };

    mcpServers = mkOption {
      type = types.attrsOf types.attrs;
      default = {
        # 与 mcp.nix 的 hostedServers 对齐（那边是 mcp-servers-nix flavor，
        # dim 吃标准 mcpServers 文档，只能各写一份）。
        context7 = {
          type = "http";
          url = "https://mcp.context7.com/mcp";
          headers.CONTEXT7_API_KEY = "\${CONTEXT7_API_KEY}";
        };
        tavily = {
          type = "http";
          url = "https://mcp.tavily.com/mcp/";
          headers.Authorization = "Bearer \${TAVILY_API_KEY}";
        };
        # linear 不在 mcp.nix 的 hostedServers 里（那里只给 Claude Code 单独
        # 覆盖），dim 这份必须自己写，否则 dim 完全看不到 linear。
        linear = {
          type = "http";
          url = "https://mcp.linear.app/mcp";
          headers.Authorization = "Bearer \${LINEAR_API_KEY}";
        };
      };
      description = ''
        dim 的 MCP 条目（标准 mcpServers 文档）。这里是声明式来源，实际落地由
        activation 跑 `dima mcp import --yes` + `mcp enable`（幂等），因为 dim
        的持久配置在 SQLite 里，没有可写的配置文件。

        - http 条目：`${VAR}` 在请求时展开，secret 继续由 sops →
          sessionVariables 提供，不进 store。
        - stdio 条目：一并导入，但 dim 没有 mcp-servers-nix 的
          passwordCommand 等价物，需要 command 自己拿到凭据。
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home = {
      packages = [ dima ];

      # 日常命令还是叫 dima（上游 alpha 通道的 bin 名）。
      shellAliases.dimcode = "dima";
    };

    # 和 claude/codex 共用同一份 gateway 声明，别再手改 json。
    home.file.".config/dim/model.json" = lib.mkIf (cfg.mode == "model-config") {
      # 该文件原本是 `dima` 自己写出来的（用户手改过），force 直接接管。
      force = true;
      text = builtins.toJSON {
        defaultModel = {
          providerId = "axonhub";
          modelId = globals.models.dsf;
        };
        providers = [
          {
            id = "axonhub";
            kind = "openai-chat";
            # 只写 env 名，真值由 sops → sessionVariables 提供
            # （LLM_AxonHub 由 claude.nix 设置，单独开 dimcode 的 host 需自带）。
            apiKeyEnv = "LLM_AxonHub";
            baseUrl = "${globals.llmGateway}/v1";
            models =
              map
                (id: {
                  inherit id;
                  inherit (cfg) contextWindow maxOutputTokens;
                  config = {
                    maxTokens = cfg.maxOutputTokens;
                  }
                  // lib.optionalAttrs (cfg.reasoningEffort != null) {
                    reasoning.effort = cfg.reasoningEffort;
                  };
                })
                [
                  globals.models.dsf
                  globals.models.glm
                ];
          }
        ];
      };
    };

    # 只能落库的两块：MCP、skills。两段都幂等，重复 activation 不会重复写。
    home.activation.dimcode = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      _dim=${dima}/bin/dima

      if [ -x "$_dim" ]; then
        ${lib.optionalString (cfg.mcpServers != { }) ''
          # import 本身幂等（内容相同报 identical），但导入后默认 disabled。
          # 守卫不能静默：旧 daemon 在跑（model profile 不一致）时这里必然失败，
          # 静默会让 activation 看起来成功、实际什么都没写。
          if ! _err=$("$_dim" mcp import ${mcpImportFile} --yes 2>&1); then
            echo "dimcode: mcp import 未执行（daemon 可能在跑旧配置）：$_err" >&2
          else
            for _id in ${lib.escapeShellArgs (builtins.attrNames cfg.mcpServers)}; do
              "$_dim" mcp enable "$_id" >/dev/null 2>&1 || true
            done
          fi
        ''}

        # skills：只有 plugin 能提供；已装过就不再装。
        if ! "$_dim" plugin list 2>/dev/null | grep -q '^dots-skills '; then
          if ! _err=$("$_dim" plugin install ${skillsPlugin} 2>&1); then
            echo "dimcode: plugin install 未执行：$_err" >&2
          fi
        fi
      fi
    '';

    # 已知不可声明式（都在 ~/.dimcode-alpha/rust/dimcode.sqlite 的
    # settings_documents 表里，没有对应的配置文件）：
    #   - user/permission  → commandRules，只能用 `dima permissions add/remove`
    #   - user/hooks       → `dima hooks set PATH`
    #   - user/schedule    → `dima scheduled set/add`
    #   - ~/.dimcode-alpha/config.json 是 legacy CLI 设置入口（二进制里写作
    #     "Legacy CLI settings"），启动时读一次做迁移，写它没有预期效果；
    #     skills.json / plugins.json 同样不被当作配置源。
  };
}
