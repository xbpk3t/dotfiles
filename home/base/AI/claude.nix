{
  config,
  globals,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.modules.AI.claude;
  subagentSrc = "${pkgs.voltagent-subagents}";
in
{
  options.modules.AI.claude = with lib; {
    enable = mkEnableOption "Enable Claude Code";
    permissionMode = mkOption {
      type = types.enum [
        "default"
        "yolo"
      ];
      default = "default";
      description = ''
        Permission model for Claude Code:
        - "default": Interactive mode with fine-grained allow/ask/deny rules (workstation)
        - "yolo":    Headless/daemon mode with bypassPermissions (container agent)
      '';
    };
  };

  config = lib.mkMerge [
    {
      programs.claude-code.enableMcpIntegration = true;
    }
    (lib.mkIf cfg.enable {
      # https://x.com/yanhua1010/status/2044559129134698609

      programs.agent-skills = {
        # Claude 和 Codex 复用同一份 skills 发布管道，避免两边手工维护两套分发逻辑。
        # 注意：这只代表"分发机制复用"，不代表"技能语义天然通用"。
        # 像 `ce-codex` 这类 agent 绑定技能，后续应按 agent 维度拆 catalog，而不是继续共用同一 skill 集。
        targets.claude = {
          enable = true;
          dest = ".claude/skills";
          structure = "link";
        };
      };
      programs = {
        claude-code = {
          enable = true;
          package = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;

          # 全局 user-level rule：落到 ~/.claude/rules/instr.md，对所有项目生效。
          rules.instr = ./instr.md;

          agents = {
            # 本地自定义 sub-agent
            debugger = ./agents/debugger.md;

            # VoltAgent 社区 sub-agent（通过 nvfetcher 管理源码）
            python-pro = "${subagentSrc}/categories/02-language-specialists/python-pro.md";
            rust-engineer = "${subagentSrc}/categories/02-language-specialists/rust-engineer.md";
            frontend-developer = "${subagentSrc}/categories/01-core-development/frontend-developer.md";
            code-reviewer = "${subagentSrc}/categories/04-quality-security/code-reviewer.md";
          };

          # https://x.com/xiangxiang103/status/2043612207175602671 cc 稳定不降智的技巧：换稳定性：关掉超长上下文、adaptive thinking、auto memory，确实更像“固定档位”了。适合长任务复现，但一般会牺牲一点探索效率。
          settings = {
            # 默认 Model
            model = "${globals.models.dsf}[1m]";

            theme = "dark";
            # [2026-06-02] concise: 去除每 turn 的 Insight 框 + 原理展开，节省 30-50% 输出 token
            outputStyle = "concise";

            # [Fullscreen rendering - Claude Code Docs](https://code.claude.com/docs/en/fullscreen)
            # [2026-09-30] 固定 classic 渲染器，消灭每次启动的 "Try the new fullscreen renderer?" upsell。
            # "default" = 经典主屏渲染器；想试新 flicker-free 全屏改成 "fullscreen"。
            tui = "default";

            # [2026-09-29] cleanupPeriodDays 默认30天。根据mtime（而非ctime）判断。但是被我改成7天了，又因为这些session的 mtime本身就<7，所以没被清理掉。为了避免误删一些仍在用的session，改成60
            cleanupPeriodDays = 60;

            # 文件2建议：plan accept 页显示 clear context 按钮
            showClearContextOnPlanAccept = true;

            # [2026-06-12] 关掉离开 session 后的 recap，配合低噪音风格
            awaySummaryEnabled = false;

            # [2026-06-12] 真正关闭内置 auto memory（之前只禁了 claude-mem 插件，未关内置 auto memory）
            autoMemoryEnabled = false;

            # [2026-06-12] 禁用 auto mode，原因：
            #
            # 通过 ANTHROPIC_BASE_URL (api.lucc.dev，现为 llm.lucc.dev) 走自定义 gateway 时，
            # auto mode 的安全分类器 (deepseek-v4-flash) 频繁不可用，报：
            #   "auto mode cannot determine the safety of Bash right now"
            #
            # 分类器是独立模型调用，不受 /model 切换影响，
            # 并且官方文档确认这是 transient classifier outage，和 eligibility 无关。
            #
            # 当前工作流：
            #   defaultMode = "plan" → 日常只读探索
            #   需要执行时 Shift+Tab 切到 acceptEdits（少弹确认）或 bypassPermissions（完全跳过）
            #   auto 从 Shift+Tab 循环中移除，--permission-mode auto 也会被拒绝
            # disableAutoMode = "disable";

            # [2026-06-09] Agent View cache 优化：
            # 默认 bgIsolation = "worktree" 会把每个后台 session 放进独立 worktree，
            # 导致 cwd 不同 → system prompt 前缀不同 → prompt cache 全量 miss。
            # 实测同等 100M token 下 cost 差 ~10 倍，根因就是 worktree 隔离导致 cache hit rate 崩溃。
            # 设为 "none" 后所有后台 session 共享同一 cwd，cache prefix 可以对上。
            # 代价：多个后台 agent 会直接改主 checkout，不再有文件隔离保护。
            worktree = {
              bgIsolation = "none";
            };

            # [2026-06-09] 减少 system prompt 前缀变动：
            # includeGitInstructions 默认 true 会把 git status snapshot（branch + recent commits）
            # 塞进 system prompt，每次启动都不同，导致前缀变化 → cache miss。
            # 关掉后 git 工作流不受影响（CLAUDE.md 和 skills 里已有 git 指引）。
            includeGitInstructions = false;

            # [2026-09-08] 不注册 claude-cli:// 深链 handler。
            # 不设的话 macOS 会在首次发 prompt 时把 URL Handler.app 重建到
            # ~/Applications/（约每 24h 一次，手动删不掉，见 anthropics/claude-code#41015）。
            disableDeepLinkRegistration = "disable";

            # 走 Claude 原生插件生态：
            # 1) 先声明第三方 marketplace 来源（官方 marketplace 不需要声明）
            # 2) 再用 enabledPlugins 启用具体插件
            extraKnownMarketplaces = {
              # ponytail = "lazy senior dev" 规则集（公开 GitHub 仓库 marketplace）
              # 第三方来源才有必要声明；官方 `claude-plugins-official` 不需要。
              # [2026-08-30] source 是 entry 外层对象，git/github 源模式下没有 url/source_url 老字段
              ponytail = {
                source = {
                  source = "github";
                  repo = "DietrichGebert/ponytail";
                };
                # 第三方 marketplace 默认 autoUpdate=false（不后台自动刷新）
              };
            };

            # 插件启用清单（键格式：plugin-name@marketplace-name → bool）
            enabledPlugins = {
              "ponytail@ponytail" = true;
            };

            env = {
              # Agent shell: use the HM-managed bash, not the interactive zsh
              # with its aliases/plugins. No bash integrations are enabled.
              CLAUDE_CODE_SHELL = "${pkgs.bash}/bin/bash";

              # 降低运行噪音，避免额外 telemetry / survey 干扰
              # 它等价于同时设置 DISABLE_AUTOUPDATER、DISABLE_FEEDBACK_COMMAND、DISABLE_ERROR_REPORTING、DISABLE_TELEMETRY。而且 survey 在 DISABLE_TELEMETRY 或 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC 设置后也会被禁用。
              # 但这里仍显式列出关键开关，方便阅读和后续单独调整
              CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";
              # 关闭 Sentry error reporting，也就是 Claude Code 自己崩溃、异常、错误日志上报。
              DISABLE_ERROR_REPORTING = "1";
              DISABLE_TELEMETRY = "1";

              # 关闭旧版 /feedback 反馈命令；旧变量名 DISABLE_BUG_COMMAND 仍兼容
              DISABLE_FEEDBACK_COMMAND = "1";
              # 关闭 “How is Claude doing?” 这种 session quality survey 弹窗/调查。官方也说如果设置了 DISABLE_TELEMETRY 或 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC，survey 也会被关掉。
              CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";

              # 文件2建议：隐藏购买额外用量命令，纯 UI 清理
              DISABLE_EXTRA_USAGE_COMMAND = "1";

              # 文件2建议：Nix 管 Claude Code 包版本，不需要它自己更新
              DISABLE_AUTOUPDATER = "1";
              # [2026-09-08] 官方 marketplace（claude-plugins-official）默认在首次启动时
              # 自动注册并后台刷新（autoUpdate=true），我们只用 ponytail 市场。
              # 不设的话它会持续联网拉目录；需要时 /plugin 可手动加回。
              CLAUDE_CODE_DISABLE_OFFICIAL_MARKETPLACE_AUTOINSTALL = "1";

              # 强制启用 auto mode 后台 agent 的 resume 能力。
              #
              # 背景：Agent View 中 resume 一个 --permission-mode auto 的 session 时会报：
              #   "--bg with auto mode requires opting in first"
              # 而 --permission-mode plan 的 session 不受影响。
              #
              # 根因：CC 的安全模型里，"后台无人值守" 和 "自动执行" 是两个独立的风险维度，
              # 交叉时必须双重确认。Agent View 内部 resume 走 --bg 路径，CC 对 --bg +
              # --permission-mode auto 的组合有硬性安全门禁，要求显式 opt-in。
              # 设置该 env 即表示用户已知晓风险并允许此行为。
              CLAUDE_AUTO_BACKGROUND_TASKS = "1";

              # 建议新增：你用了 ANTHROPIC_BASE_URL 代理时，ToolSearch 默认会被关掉
              # | 值        | 行为                         | 我的判断                  |
              #| -------- | -------------------------- | --------------------- |
              #| `true`   | 永远 defer tools             | 激进，proxy 兼容性要求更高      |
              #| `auto`   | 工具占上下文不大时 upfront，否则 defer | 比较稳                   |
              #| `auto:5` | 超过 5% context 才 defer      | 更保守，适合 gateway        |
              #| `false`  | 全部 upfront load            | 最兼容，但 MCP 多时吃 context |
              # 文件2建议：true 太激进，auto:5 更保守（超过 5% context 才 defer），适合 gateway 环境
              ENABLE_TOOL_SEARCH = "auto:5";

              # [DS-V4-Pro， max模式很强，直接跳过high effort - 开发调优 - LINUX DO](https://linux.do/t/topic/2060808)
              # 关键：不要写 effortLevel = "max"，用 env 持久化 max
              # effortLevel 是否会耗费更多token?
              # 官方说 effort 会影响响应里的所有 token 消耗，包括文本解释、tool calls/function arguments、extended thinking；max 是“absolute maximum capability with no constraints on token spending”。但“多多少”没有固定倍数。原因是 effort 不是硬 token budget，而是行为信号；同一个任务可能只多一点，也可能因为更频繁思考、更多 tool call、更长分析链路而多很多。官方也明确说 max 适合最深推理，但可能收益递减、容易 overthinking，建议在采用为默认前测试。
              # 建议 claude --effort max 临时开启，或者在 prompt 里说 ultrathink。官方也提到 ultrathink 是单 turn 的 in-context 指令，不会改变 API effort level。
              # [2026-04-29] 从 max -> xhigh，避免耗费太多token
              CLAUDE_CODE_EFFORT_LEVEL = "max";

              # 只把 compact 收到真实 500k，而不是一直撑到假 1M
              # CLAUDE_CODE_AUTO_COMPACT_WINDOW = "500000";

              # 模型映射（gateway: api.lucc.dev，现为 llm.lucc.dev）
              # - settings.model = deepseek-v4.1-flash[1m]  ← session 默认（本块上方，勿与 alias 混淆）
              # - [1m] = CC 侧 1M context 标记；gateway /v1/models 为裸 id
              # - FABLE / OPUS / SONNET / HAIKU 均指向 deepseek-v4.1-flash[1m]（刻意重复）
              #   SONNET 是 bash 分类器用的模型
              # - grok-4.7 当前不在 gateway（422 model not found），不要放进 alias

              ANTHROPIC_DEFAULT_FABLE_MODEL = "${globals.models.dsf}[1m]";
              ANTHROPIC_DEFAULT_OPUS_MODEL = "${globals.models.dsf}[1m]";
              ANTHROPIC_DEFAULT_SONNET_MODEL = "${globals.models.dsf}[1m]";
              ANTHROPIC_DEFAULT_HAIKU_MODEL = "${globals.models.dsf}[1m]";

              # 用来在 /model picker 里多塞 1 条自定义模型，不替换 opus / sonnet / haiku / fable 那些内置 alias
              # - CUSTOM 仅支持 1 条；其它可用 id 手输 /model：gpt-5.4, mimo-v2.5-tts, oc/*
              ANTHROPIC_CUSTOM_MODEL_OPTION = globals.models.gpt;
              # ANTHROPIC_CUSTOM_MODEL_OPTION_NAME = "GPT-5.5";
              # ANTHROPIC_CUSTOM_MODEL_OPTION_DESCRIPTION = "OpenAI via gateway";

              # 可选：通过 gateway 时，减少系统 prompt 中客户端归因头变化，有助于 gateway 层 prompt cache 命中
              CLAUDE_CODE_ATTRIBUTION_HEADER = "0";

              # 可选：你确实要用 experimental agent teams 再开
              # 实验功能：多 Claude Code session 协作。会显著增加 token，用时再开。
              # CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS = "1";

              # ccx session export 配置
              # [2026-08-17] 注意这部分配置没有复用，而是在codex.nix 也写了一份。因为
              # - 如果 cc 都是从终端启动（cc alias / 手动开终端再跑）→ cc 进程会继承 shell 的 sessionVariables → 可以只写 sessionVariables 一份，settings env 那三行删掉即可。
              # - 如果 cc 有 launchd/daemon/后台任务 启动（不经过 shell）→ 只能靠 settings
              # env，必须保留两份。
              CCX_WIKI_ROOT = "${config.home.homeDirectory}/Desktop/docs/wiki";
              CCX_AI_MODEL = globals.models.dsf;
              CCX_AI_BASE_URL = "${globals.llmGateway}/v1";
            };

            # statusLine = {
            #   type = "command";
            #   command = "${pkgs.nushell}/bin/nu ${./claude-hud-wrapper.nu}";
            # };

            editor = {
              lineNumbers = true;
              wordWrap = true;
              minimap = false;
              theme = "auto";
            };

            # 默认不加 co-author
            attribution = {
              commit = "";
              pr = "";
            };

            #  behavior = {
            #    autoSave = true;
            #    confirmOnExit = false;
            #    showLineNumbers = true;
            #  };
          };
        };
      };

      home = {
        sessionVariables = {
          # 自定义 API 端点，用于连接到第三方模型服务
          #  ANTHROPIC_BASE_URL = "https://open.bigmodel.cn/api/anthropic";
          #  # API 认证令牌 - 使用 sops 管理，通过 cat 命令读取文件内容
          #  ANTHROPIC_AUTH_TOKEN = "$(cat ${config.sops.secrets.API_GLM.path})";

          ANTHROPIC_BASE_URL = globals.llmGateway;
          ANTHROPIC_AUTH_TOKEN = "$(cat ${config.sops.secrets.LLM_AxonHub.path})";

          # docs-cli / wiki digest 走 OpenAI 兼容接口时需要这两个名字。
          OPENAI_API_KEY = "$(cat ${config.sops.secrets.LLM_AxonHub.path})";
          LLM_AxonHub = "$(cat ${config.sops.secrets.LLM_AxonHub.path})";

          # AnyRouter 备用 key（cc-any alias 用）
          LLM_ANY_TOKEN = "$(cat ${config.sops.secrets.LLM_ANY_TOKEN.path})";
        };
        shellAliases = {
          # 默认 alias 保持权限模型生效，避免和 settings.permissions.defaultMode 冲突。
          cc = "claude";

          # AnyRouter 通道：默认仍走 AxonHub，需要时用 cc-any 显式切换。
          # 已验证可用：claude-opus-5[1m] + https://anyrouter.top（AnyRouter 只认 CC 客户端 + [1m] 后缀）
          # cc-any = "ANTHROPIC_BASE_URL=https://anyrouter.top ANTHROPIC_AUTH_TOKEN=$LLM_ANY_TOKEN claude --model 'claude-opus-5[1m]'";

          # [2026-05-01] 注释掉了，默认cc直接bypassPermissions
          # 兜底逃生开关：仅在明确需要跳过权限确认时手动使用。
          # cc-unsafe = "claude --dangerously-skip-permissions";
        };

        # keybindings 只写 delta（override-only）：未声明的键沿用 Claude Code 默认。
        # 不用 /keybindings 生成的全量模板——那会把旧版默认键位冻结进来。
        # force = true：首次接管已存在的普通文件时跳过冲突检查。
        file.".claude/keybindings.json" = {
          force = true;
          text = builtins.toJSON {
            "$schema" = "https://www.schemastore.org/claude-code-keybindings.json";
            "$docs" = "https://code.claude.com/docs/en/keybindings";
            bindings = [
              {
                # ctrl+q：一键压缩上下文（等价 /compact）
                context = "Chat";
                bindings."ctrl+q" = "command:compact";
              }
              {
                # h/l：vi 风格调整 effort
                context = "ModelPicker";
                bindings = {
                  "h" = "modelPicker:decreaseEffort";
                  "l" = "modelPicker:increaseEffort";
                };
              }
              {
                context = "EffortSlider";
                bindings = {
                  "h" = "effortSlider:decreaseEffort";
                  "l" = "effortSlider:increaseEffort";
                };
              }
              {
                # g / shift+g：vi 风格跳到首/尾
                context = "Select";
                bindings = {
                  "g" = "select:first";
                  "shift+g" = "select:last";
                };
              }
            ];
          };
        };
      };

      home.packages = with pkgs; [
        # claude-code-router

        # claude-run: Claude Code 历史 Web viewer，文件1推荐
        # 不在 nixpkgs 中，用 npx wrapper 提供 claude-run 命令
        # 这种写法是否在每次rebuild时，都要重新安装？
        ## rebuild 不会触发重装：脚本本身是几字节的 Nix store 文件，npm 包只在首次执行时
        ## 下载到 ~/.npm/_npx/，之后走 npx cache；npm cache 和 Nix store 互不干扰
        # (writeShellApplication {
        #   name = "claude-run";
        #   runtimeInputs = [nodejs_20];
        #   text = ''
        #     exec npx --yes claude-run@0.3.0 "$@"
        #   '';
        # })
      ];

      # Claude HUD 的独立配置文件：
      # 插件会在 ~/.claude/plugins/claude-hud/config.json 读取行为和显示项。
      # TOML 源码可自由使用 # 注释；部署时 fromTOML → toJSON 纯 eval 转换。
      # home.file.".claude/plugins/claude-hud/config.json" = {
      #   force = true;
      #   text = builtins.toJSON (builtins.fromTOML (builtins.readFile ./claude-hud-config.toml));
      # };

    })
    # 模式：default — 工作站交互式审批
    (lib.mkIf (cfg.enable && cfg.permissionMode == "default") {
      programs.claude-code.settings.permissions = {

        defaultMode = "acceptEdits";
        additionalDirectories = [
          "~/Desktop/dotfiles"
          "~/Desktop/docs"
          "~/Desktop/docs-alfred"
          "~/Desktop/docs-images"
        ];
        allow = [
          "Bash(*)"
          "Read(*)"
          "Edit(*)"
          "Write(*)"

          "WebSearch(*)"
          "WebFetch(*)"
          "Skill(*)"
          # MCP 插件工具的实际前缀是 `mcp__plugin_hm_*`；旧前缀
          # `mcp__plugin_claude-code-home-manager_*` 已不匹配，规则不生效。
          # chrome-devtools 插件：浏览器操作（导航、截图、点击等）
          "mcp__plugin_hm_chrome-devtools__*"
          # github 插件：仓库操作（拉取 commits、创建 PR 等）
          "mcp__plugin_hm_github__*"
          # linear 插件：issue 管理、sprint 操作、团队协作
          "mcp__plugin_hm_linear__*"
          # codegraph 插件：代码知识图谱搜索、探索、调用者分析
          # "mcp__plugin_hm_codegraph__*"
          # context7 插件：库/框架文档查询
          "mcp__plugin_hm_context7__*"
          # deepwiki 插件：公开 repo wiki 知识访问
          "mcp__plugin_hm_deepwiki__*"
          # tavily：通用网页搜索（hosted HTTP，避免每次搜索弹审批）
          "mcp__plugin_hm_tavily__*"
          # deja-vu：跨 harness session 检索（mcp.nix 注册；HM 集成后的前缀）
          "mcp__plugin_hm_deja__*"
        ];
        ask = [
          "Bash(git push *)"
          "Bash(git reset *)"
          "Bash(git clean *)"

          "Bash(rm *)"
          "Bash(sudo *)"
          "Bash(chmod *)"
          "Bash(chown *)"
          "Bash(dd *)"

          "Bash(npm publish *)"
          "Bash(pnpm publish *)"
          "Bash(cargo publish *)"

          "Bash(terraform apply *)"
          "Bash(terraform destroy *)"
          "Bash(tofu apply *)"
          "Bash(tofu destroy *)"

          "Bash(kubectl delete *)"
          "Bash(docker rm *)"
          "Bash(docker rmi *)"
          "Bash(docker system prune *)"
        ];
        deny = [ ];
      };
    })

    # 模式：yolo — 无值守 daemon 模式（容器 agent）
    (lib.mkIf (cfg.enable && cfg.permissionMode == "yolo") {
      programs.claude-code.settings = {
        # [2026-11-18] 跳过启动时 "WARNING: Claude Code running in Bypass
        # Permissions mode" 的 Yes, I accept / No, exit 确认弹窗。
        #
        # 弹窗条件（cc 2.1.325 bundle）：
        #   if (p !== "bypassPermissions" && !u || Ree()) return null;
        # 即 bypassPermissions 模式且 Ree() === false 才弹；而 Ree() 检查
        # userSettings / localSettings / flagSettings / policySettings 里的
        # skipDangerousModePermissionPrompt。
        #
        # 手动点 "Yes, I accept" 本身也是写 userSettings 的这个 key，但
        # ~/.claude/settings.json 由 home-manager 生成（mutableSettings 默认
        # false → store 只读链接），写入失败且没有报错 → 弹窗每次启动复现。
        # 无人值守场景没人按按钮，所以必须在声明式配置里写死。
        skipDangerousModePermissionPrompt = true;

        permissions = {
          defaultMode = "bypassPermissions";
          # bypassPermissions is the permission profile; avoid carrying the
          # workstation allow/ask lists into container agents.
          deny = [ ];
        };
      };
    })
  ];
}
