# 端口注册表：一个 appId 对应一组端口，避免手写散落在 compose / Caddyfile。
#
# 可以理解为各种服务的 port 的 SSOT
#
#
# 灵感来自 badele/nix-homelab 的 portRegistry（homelab/default.nix:708），
# 但按本仓库的实际散点收窄了范围（CHANGES-TODO T25，Q8）：
#
#   ✅ 纳管：.cntr/*/compose.yml 的 host 端口、hosts/*/Caddyfile 的 upstream
#   ❌ 不纳管：
#      - Caddy 监听口（:80 / :443 / :8082）—— 属于「服务自身身份」，不是 app 端口
#      - singbox 协议口（8500 / 9443 / 10443 / 11443）—— 公网协议约定，在 lib/fleet/nodes.nix
#      - 本地工具口（8081 / 4096）—— 不进容器、不被 Caddy 反代
#      - mihomo mixed-port 7890 —— 客户端约定
#      - infra 服务口（hydra / niks3 / magpie）—— 见 lib/infra-ports.nix，
#        它们出现在服务监听 + tailnet ACL + 防火墙三处，是另一类 SSOT
#
# 为什么不把所有端口都塞进来：一旦要同时表达「HTTP 段」「协议段」「监听口」，
# 唯一性断言就要从「集合无重复」升级成「区间不相交」，复杂度上一个台阶。
# 目前没有这个需求，不要提前付这笔钱。
#
# ── 两个构造器 ──────────────────────────────────────────────────────────────
# mk id     派生：新服务用。http = 20000 + id，保证落在 20000-29999 段。
# legacy {} 存值：存量服务用。端口已经写进 compose，不能改，只能登记。
#
# 两者分开是为了让断言能区分「应该符合派生规则」和「历史遗留」。
let
  # 新服务的 HTTP 段起点。存量服务不在这个段里（它们的端口已经固定）。
  httpBase = 20000;

  # 派生：id 必须 1-9999，保证 http 落在 20001-29999。
  mk =
    id:
    if !(builtins.isInt id) || id < 1 || id > 9999 then
      throw "ports.mk: id must be an int in 1..9999, got ${toString id}"
    else
      {
        inherit id;
        http = httpBase + id;
        # 来源标记：测试用它区分 mk 派生段与 legacy 存值（legacy 允许任何段）。
        derived = true;
      };

  # 存值：只做形状校验，不校验数值范围（历史端口可能在任何段）。
  legacy =
    {
      id,
      http,
      note ? null,
    }:
    if !(builtins.isInt id) then
      throw "ports.legacy: id must be an int"
    else if !(builtins.isInt http) then
      throw "ports.legacy: http must be an int"
    else
      {
        inherit id http;
        derived = false;
      }
      // (if note == null then { } else { inherit note; });
in
{
  inherit mk legacy;

  # ── 存量（按 appId 升序，方便一眼看出 next_free）────────────────────────
  #
  # next_free = 900（rsshub 120 之后还有很多空位，但和存量段不连续，
  #                  新服务直接用 mk，不要往存量段里插）

  rsshub = legacy {
    id = 120;
    http = 1200;
    note = "RSSHub；Caddyfile upstream 引用";
  };

  openlist = legacy {
    id = 524;
    http = 5244;
    note = "OpenList；Caddyfile upstream 引用";
  };

  axonhub = legacy {
    id = 809;
    http = 8090;
    note = "LLM 网关（Bifrost，原 AxonHub）；Caddyfile upstream 引用";
  };

  # ── 原 axonhub compose 内的附属服务（已随迁移移除，端口登记保留备查）────
  axonhub-sub2 = legacy {
    id = 811;
    http = 20228;
    note = "已退役：9router（2026-12-12 随 AxonHub→Bifrost 迁移移除）";
  };

  axonhub-metrics = legacy {
    id = 812;
    http = 2260;
    note = "已退役：resin（2026-12-12 随 AxonHub→Bifrost 迁移移除）";
  };

  axonhub-sub4 = legacy {
    id = 813;
    http = 8317;
    note = "已退役：cpa（2026-12-12 随 AxonHub→Bifrost 迁移移除）";
  };

  axonhub-sub5 = legacy {
    id = 814;
    http = 3431;
    note = "magpie WebUI（现属 .cntr/llm stack；容器内 3430）";
  };

  # ── Caddy 反代的内部目标 ─────────────────────────────────────────────────
  # dev 的 Caddy 监听 8082，agt 的 Caddy 把它当 upstream 引用。
  # 监听口本身不进表（见文件头），但「被反代的目标」要进。
  dev-caddy-upstream = legacy {
    id = 900;
    http = 8082;
    note = "dev 的 Caddy 监听口；agt 的 Caddyfile 通过 tailnet 反代到这里";
  };
}
