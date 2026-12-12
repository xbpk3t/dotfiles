# terranix 第二个试点：把 tailscale/tailnet 从 HCL 迁到 Nix。
#
# 生成：
#   task tf:terranix
# 等价命令（仓库根目录）：
#   nix develop .#infra --command bash -c \
#     'terranix --with-nulls infra/stacks/homelab/tailscale/tailnet/terranix.nix \
#        | jq -S . > infra/stacks/homelab/tailscale/tailnet/generated.tf.json'
#
# 回退：本 commit 删除了同目录的 main.tf / locals.tf / imports.tf /
# versions.tf / provider.tf，`git revert` 即可恢复。
{ lib, ... }:
let
  facts = import ../../../../facts.nix;
  infraLib = import ../../../../terranix-lib.nix;

  # fleet 是 hosts/**/meta.nix 的派生视图；tailnet IP/设备名从 meta.nix 取，
  # 不在 Terraform 里再写一份。
  fleet = import ../../../../../lib/fleet { inherit lib; };
  tailscaleRoles = import ../../../../../lib/tailscale.nix { inherit lib; };

  # 端口来自共享常量（lib/infra-ports.nix），不在这里写死：服务监听、
  # 客户端 URL、ACL 三处必须一致，写死字面量的后果是改端口时 ACL 不跟着变，
  # 表现为 UI/cache 被静默拒绝。
  ports = import ../../../../../lib/infra-ports.nix;

  # 手机不是 fleet 节点，是唯一留在本地的地址事实。
  phoneIp = "100.123.207.1";

  macosIp = fleet.nodes."macos-ws-mba".tailscale.ip;
  devIp = fleet.nodes."nixos-vps-dev".tailscale.ip;
  # agt 的 DERP 事实（域名/公网 IP）与 DNS/ACME 同源，见 hosts/nixos-vps/agt/meta.nix。
  agtNode = fleet.nodes."nixos-vps-agt";
  agtIp = agtNode.tailscale.ip;

  owner = "xbpk3t@github";

  # tailnet 的 DNS 后缀（MagicDNS）。
  # `data.tailscale_device` 用 `name`（DNS name）查设备时需要拼全名；
  # 见下方 data.tailscale_device.servers 里为什么不用 hostname。
  tailnetDnsSuffix = "tailf19540.ts.net";

  # 节点改名记录：旧设备名 -> 新设备名。
  # 只用于生成 `moved` 块，避免 Terraform 把旧地址上的 device_key/tags
  # 当成要销毁的资源（会短暂重开 key 过期 / 清空 tag）。
  # 改名稳定后可以删掉对应条目（moved 块留着也无害）。
  deviceRenames = {
    "macos-ws" = "macos-ws-mba";
    "nixos-wsl" = "nixos-wsl-gs";
  };

  # 改名后的设备名。通用 moved 块要跳过它们，否则同一目标会有两个来源，
  # Terraform 报 "Ambiguous move statements"。
  renamedTargets = lib.attrValues deviceRenames;

  # Tailscale Services 的唯一定义：ACL 的 autoApprovers/grants/tests 与
  # terraform resource 都从这里派生，避免服务名多处漂移。
  # 列表顺序决定 ACL 里的服务顺序（保持生成物稳定）。
  serviceDefs = [
    {
      key = "ninerouter";
      name = "svc:9router";
      comment = "9router dashboard (HTTP over tailnet)";
      ports = [ "tcp:80" ];
    }
    {
      key = "nezha";
      name = "svc:nezha";
      comment = "Nezha dashboard (HTTP over tailnet)";
      ports = [ "tcp:80" ];
    }
  ];
  serviceNames = map (svc: svc.name) serviceDefs;
  serviceResources = lib.listToAttrs (
    map (svc: lib.nameValuePair svc.key (removeAttrs svc [ "key" ])) serviceDefs
  );

  # ── 角色 / 能力模型 ─────────────────────────────────────────────
  # 暴露面 role：vps（公网/低信任）、ws（个人设备/高信任）。
  # 能力 tag：svc（Tailscale Services host）、exit（exit node）、
  # hm（hosts/hm home-only 机器，使用 agt 共享代理）。
  # tag 是扁平的；一台设备可以叠加多个（dev = vps + svc + exit；
  # hm PA = vps + hm）。
  tagOwners = {
    "tag:vps" = [ owner ];
    "tag:ws" = [ owner ];
    "tag:svc" = [ owner ];
    "tag:exit" = [ owner ];
    "tag:hm" = [ owner ];
  };

  # ACL host alias。fleet 节点若需要在 grants 里作为 src/dst，也在这里起
  # 别名；ACL 里直接写 hostname 会被控制面拒绝（invalid address）。
  # hm 机器统一用 tag:hm，不再为每台 PA 起 host alias。
  hosts = {
    "macos-ws-mba" = macosIp;
    "agt" = agtIp;
    "dev" = devIp;
    "nod-am" = phoneIp;
  };

  grants = [
    # 个人设备 → VPS/hermes：只开 SSH（部署/开发）。
    {
      src = [ "tag:ws" ];
      dst = [ "tag:vps" ];
      ip = [ "22" ];
    }
    # China clients reach the agt Caddy relay (80 redirect / 443 TLS); the relay reaches dev Caddy.
    {
      src = [ "tag:ws" ];
      dst = [ "agt" ];
      ip = [
        "80"
        "443"
      ];
    }
    # VPS 节点（dev/agt/rn2）也走同一个 relay；AxonHub 仍要求 API key。
    {
      src = [ "tag:vps" ];
      dst = [ "agt" ];
      ip = [
        "80"
        "443"
      ];
    }
    {
      src = [ "agt" ];
      dst = [ "dev" ];
      ip = [ "8082" ];
    }
    # Magpie WebUI（dev host Caddy）。个人设备直连 dev，不走 agt relay。
    {
      src = [ "tag:ws" ];
      dst = [ "dev" ];
      ip = [ (toString ports.magpiePort) ];
    }
    # 个人设备之间：只开 SSH；其他端口用 SSH 隧道或按需加。
    {
      src = [ "tag:ws" ];
      dst = [ "tag:ws" ];
      ip = [ "22" ];
    }
    # VPS/hermes 之间：只开 SSH；Nezha 走单独的 8008。
    {
      src = [ "tag:vps" ];
      dst = [ "tag:vps" ];
      ip = [ "22" ];
    }
    # → dev 的 niks3 cache。两类消费方：
    #   - tag:vps（comin 在 agt/rn2 上 substitute 整机 closure）
    #   - tag:ws（个人设备的 nix 也把这台配成了 substituter，见
    #     lib/nix-cache-settings.nix；不给这条，ws 每次 narinfo 拉取都会
    #     被控制面拒绝直到超时，然后退回本地重编）
    # 只开这一个端口，不扩大通用访问。cache 不可达时 comin 无限重试，不会半切换。
    {
      src = [
        "tag:vps"
        "tag:ws"
      ];
      dst = [ "dev" ];
      ip = [ (toString ports.niks3Port) ];
    }
    # Hydra UI：个人设备直连 dev（不经 agt relay）。
    {
      src = [ "tag:ws" ];
      dst = [ "dev" ];
      ip = [ (toString ports.hydraPort) ];
    }
    # Nezha agent → hub（dev 带 tag:svc）。
    {
      src = [ "tag:vps" ];
      dst = [ "tag:svc" ];
      ip = [ "8008" ];
    }
    # macos-ws-mba 上的 Nezha agent → hub。只开 8008，不扩大 ws→vps 的其他端口。
    {
      src = [ "macos-ws-mba" ];
      dst = [ "tag:svc" ];
      ip = [ "8008" ];
    }
    # 个人设备 → Tailscale Services VIPs。
    {
      src = [ "tag:ws" ];
      dst = serviceNames;
      ip = [ "80" ];
    }
    # 手机 exit node：只给 nod-am（IP 别名），Mac 不配 exit；只允许走 tag:exit（dev）。
    # 手机已打 tag:ws：服务/SSH 网络权限由 tag:ws 规则覆盖，这里只保留手机专属的 exit。
    {
      src = [ "nod-am" ];
      dst = [ "autogroup:internet" ];
      ip = [ "*" ];
      via = [ "tag:exit" ];
    }
    # hm 机器 local-build exit node：只在构建 HM generation 时用 dev，
    # 构建完成后会清掉 exit node。只允许走 tag:exit。
    {
      src = [ "tag:hm" ];
      dst = [ "autogroup:internet" ];
      ip = [ "*" ];
      via = [ "tag:exit" ];
    }
    # peer relay：只允许 Mac/hm 机器用 agt 做 UDP 中继。
    # 两端都在 NAT 后，Mac 侧对称 NAT；peer relay 只在直连失败时启用，
    # 不改 home DERP，所以不会影响 Mac↔dev（见 LUC-555）。
    {
      src = [
        "macos-ws-mba"
        "tag:hm"
      ];
      dst = [ "agt" ];
      app = {
        "tailscale.com/cap/relay" = [ ];
      };
    }
    # NOTE(2026-11-21): 维护通道，不是最终信任模型。
    # agt 是公网 VPS；这里只允许 agt → macos-ws-mba:22，用于从 agt 部署/维护 Mac。
    # 等有固定的、可信的开发机后删除这条 grant，恢复 vps↛ws。
    {
      src = [ "agt" ];
      dst = [ "macos-ws-mba" ];
      ip = [ "22" ];
    }
  ];

  # ── DERP map（方案 B：只把 agt 加进来）──────────────────────────
  # agt（上海）作为低延迟 DERP fallback；保留默认 region。
  # dev(LA) / tc(SGP) 不加入：dev→agt TCP 10043 被 GFW 挡，
  # 加入后会重演 cn-sh 的 Mac↔dev 单向回归；tc 机器已不在线。
  derpMap = {
    OmitDefaultRegions = false;
    Regions = {
      "900" = {
        RegionID = 900;
        RegionCode = "agt";
        RegionName = "agt-sh";
        Nodes = [
          {
            Name = "900a";
            RegionID = 900;
            HostName = agtNode.derper.domain;
            IPv4 = agtNode.publicIpv4;
            DERPPort = 10043;
            STUNPort = 10078;
          }
        ];
      };
    };
  };

  aclFinal = {
    inherit
      tagOwners
      hosts
      grants
      derpMap
      ;

    autoApprovers = {
      # 只允许带 tag:exit 的设备自动批准 exit node（当前只有 dev）。
      # 不再用用户身份或 service tag 自动批准；routes 已删（没有 subnet router）。
      exitNode = [ "tag:exit" ];
      services = lib.genAttrs serviceNames (_: [ "tag:svc" ]);
    };

    # 防止以后改 ACL 时回归。tests 在 policy 变更时由控制面执行，
    # 失败会拒绝整份 policy。
    tests = [
      {
        src = "tag:ws";
        accept = [
          "tag:vps:22"
          "tag:ws:22"
          "agt:80"
          "agt:443"
          "dev:${toString ports.hydraPort}"
          "dev:${toString ports.magpiePort}"
          "dev:${toString ports.niks3Port}"
        ]
        ++ map (name: "${name}:80") serviceNames;
        deny = [
          "tag:vps:80"
          "198.51.100.8:22"
        ];
      }
      {
        src = "agt";
        accept = [ "dev:8082" ];
      }
      {
        src = "tag:vps";
        accept = [
          "tag:vps:22"
          "tag:svc:8008"
          "agt:80"
          "agt:443"
          "dev:${toString ports.niks3Port}"
        ];
        deny = [
          "tag:ws:22"
          "dev:${toString ports.hydraPort}"
          "dev:${toString ports.magpiePort}"
        ];
      }
      {
        # macos-ws-mba 上的 Nezha agent → hub gRPC。
        src = "macos-ws-mba";
        accept = [ "tag:svc:8008" ];
      }
      {
        src = "nod-am";
        accept = map (name: "${name}:80") serviceNames;
        # 8008 只给 macos-ws-mba，不随 tag:ws 扩散到手机。
        deny = [ "tag:svc:8008" ];
      }
    ];
  };

  # Phase 1：给设备打 tag / 重新认证期间保留 *→*，避免默认拒绝把自己锁死。
  # 注意 `dst = "*"` 只覆盖 tailnet/子网 IP，不包含 autogroup:internet（exit node）
  # 和 app capability（peer relay），所以必须继续叠加最小权限 grants。
  # Phase 2（默认）：上面的最小权限 ACL。
  aclTagging = aclFinal // {
    grants = [
      {
        src = [ "*" ];
        dst = [ "*" ];
        ip = [ "*" ];
      }
    ]
    ++ aclFinal.grants;
    tests = [ ];
  };

  # lib.tf.ref 接收 HCL 表达式；ACL 作为字符串交给 provider，所以需要两层
  # toJSON（对象 -> JSON 文本 -> 带引号/转义的 HCL 字符串字面量）。
  asHclString = acl: builtins.toJSON (builtins.toJSON acl);

  # auth key 的公共策略；只有 tags 不同。
  joinKeyPolicy = {
    reusable = true;
    ephemeral = false;
    preauthorized = false;
    expiry = 7776000;
    depends_on = [ "tailscale_acl.main" ];
  };

  # 每台设备的能力 tag；角色 tag（tag:ws / tag:vps）从 fleet meta 的
  # tailscale.role 派生，避免与 auth key 的 tag 两处漂移。
  # key 是 fleet 节点名；只列当前实际在 tailnet 的设备。
  deviceCapabilityTags = {
    nixos-vps-dev = [
      "tag:exit"
      "tag:svc"
    ];
    hm-lightvela = [ "tag:hm" ];
    # DELETED(2026-12): 删掉 hm-aliyun（tailnet 设备名 aliyun-local）的 tag 管理。
    # why:     Aliyun PA 实例已被厂商回收，设备已不在 tailnet。
    # 替代品: 无。
    # 恢复:   git revert 本 commit，并重新跑 task tf:terranix 生成 JSON。
    macos-ws-mba = [ ];
    nixos-vps-agt = [ ];
    nixos-wsl-gs = [ ];
  };

  tfName = lib.replaceStrings [ "-" ] [ "_" ];

  # Terraform 按 tailnet device name 索引；meta.nix 可用 tailscale.hostname
  # 覆盖派生的节点名（hm PA 的 tailnet 设备名是 hermes-wb）。
  devices = lib.mapAttrs' (
    name: capabilityTags:
    let
      node = fleet.nodes.${name};
      role = tailscaleRoles.roleInfo node.tailscale.role;
    in
    lib.nameValuePair (node.tailscale.hostname or name) {
      tags = capabilityTags ++ [ role.tag ];
    }
  ) deviceCapabilityTags;
in
{
  terraform = infraLib.mkTerraform {
    stateKey = "homelab/tailscale/tailnet/terraform.tfstate";
    r2Endpoint = facts.cloudflare.r2_endpoint;
    providers.tailscale = {
      source = "tailscale/tailscale";
      version = "~> 0.18";
    };
  };

  # Phase 1 rollout 开关：
  #   tofu apply -var tailscale_acl_allow_all=true   # 打 tag / re-auth
  #   tofu apply                                      # 默认 false，切最小权限
  variable.tailscale_acl_allow_all = {
    type = "bool";
    default = false;
    description = "Keep the legacy *→* grant while devices are tagged and re-authenticated. Default false = least-privilege ACL.";
  };

  provider.tailscale = {
    tailnet = facts.tailscale.tailnet;
  };

  resource = {
    tailscale_acl.main = {
      # ACL 是静态数据，在 Nix 侧编码；用 Terraform 变量在
      # “打 tag 阶段（保留 *→*）”和“最终阶段（默认拒绝）”之间切换。
      acl = lib.tf.ref "var.tailscale_acl_allow_all ? ${asHclString aclTagging} : ${asHclString aclFinal}";
    };

    tailscale_dns_preferences.main = {
      magic_dns = true;
    };

    tailscale_service = serviceResources;

    # auth keys：VPS 自动带 tag:vps，个人设备带 tag:ws，hm 机器带
    # tag:vps + tag:hm（hm_join）。90 天 reusable；泄露一个只影响一类角色；
    # 到期/泄露后 revoke 并轮换该类 key。Tailnet Lock 已在 LUC-556 关闭，
    # 控制面只依赖 ACL + tagged key。必须先有 ACL 的 tagOwners。
    tailscale_tailnet_key = {
      vps_join = joinKeyPolicy // {
        tags = [ tailscaleRoles.roles.vps.tag ];
      };
      ws_join = joinKeyPolicy // {
        tags = [ tailscaleRoles.roles.ws.tag ];
      };
      hm_join = joinKeyPolicy // {
        tags = [
          tailscaleRoles.roles.vps.tag
          "tag:hm"
        ];
      };
    };

    # 部分 tag 更新可以直接通过 API 完成；只有移除全部 tag 才需要 reauth。
    # deviceCapabilityTags 只列当前在 tailnet 的设备；角色 tag 从 fleet meta 派生。
    tailscale_device_tags = lib.mapAttrs' (
      device: cfg:
      lib.nameValuePair (tfName device) {
        device_id = lib.tf.ref "data.tailscale_device.servers[\"${device}\"].id";
        inherit (cfg) tags;
        depends_on = [ "tailscale_acl.main" ];
      }
    ) devices;

    tailscale_device_key.servers = {
      for_each = lib.tf.ref "data.tailscale_device.servers";
      device_id = lib.tf.ref "each.value.id";
      key_expiry_disabled = true;
    };
  };

  data.tailscale_device.servers = {
    # 旧 HCL 对所有设备关闭了 key 过期。terranix 迁移后只保留 dev/agt，
    # 若直接 destroy 旧的 device_key 会在 provider Delete 时重新启用过期
    # （macos-ws-mba 2026-11-25 到期）。把 client 也纳入管理，保持不过期。
    for_each = lib.genAttrs (lib.attrNames devices) (_: true);

    # 用设备的 tailnet DNS name 查，而不是 hostname。
    # Why：provider 的 `hostname` 匹配设备**自己上报的 OS hostname**；
    # 在控制台改名只改 tailnet 设备名（DNS name），OS hostname 要等机器
    # 应用新配置后才变。用 hostname 会让 plan 依赖「机器是否已重新部署」，
    # 改名过渡期直接把 plan 打红（实测 could not find device）。
    name = "\${each.key}.${tailnetDnsSuffix}";
  };

  # 迁移旧 HCL 的 per-device 地址，避免 destroy→create：
  # - device_key 的 Delete 会 SetKey(key_expiry_disabled=false)，重新启用过期；
  # - device_tags 的 Delete 会清空设备 tag，dev 的 svc 服务会出现空 tag 窗口。
  #
  # 改名过的设备（deviceRenames 的目标）在这里跳过：它们的 state 已经在
  # `servers[旧名]` 上，直接由下面的改名 moved 接到新地址。若两条都写，
  # Terraform 会报 "Ambiguous move statements"（同一目标两个来源）。
  moved =
    lib.concatMap (device: [
      {
        from = "tailscale_device_key.devices[\"${device}\"]";
        to = "tailscale_device_key.servers[\"${device}\"]";
      }
      {
        from = "tailscale_device_tags.devices[\"${device}\"]";
        to = "tailscale_device_tags.${tfName device}";
      }
    ]) (builtins.filter (d: !(builtins.elem d renamedTargets)) (lib.attrNames devices))
    # 节点改名（LUC-628: macos-ws -> macos-ws-mba、nixos-wsl -> nixos-wsl-gs）。
    # 不声明这两条的话，plan 会把旧地址上的 device_key / device_tags 当作要
    # destroy 的资源：key 删除会重新启用过期，tags 删除会短暂清空设备 tag。
    ++ lib.concatMap (
      old:
      let
        new = deviceRenames.${old};
      in
      [
        {
          from = "tailscale_device_key.servers[\"${old}\"]";
          to = "tailscale_device_key.servers[\"${new}\"]";
        }
        {
          from = "tailscale_device_tags.${tfName old}";
          to = "tailscale_device_tags.${tfName new}";
        }
      ]
    ) (lib.attrNames deviceRenames);

  # 方便把新 key 写入 sops（sensitive output）。
  #   tofu output -raw vps_join_key
  #   tofu output -raw ws_join_key
  #   tofu output -raw hm_join_key
  output = {
    vps_join_key = {
      value = lib.tf.ref "tailscale_tailnet_key.vps_join.key";
      sensitive = true;
    };
    ws_join_key = {
      value = lib.tf.ref "tailscale_tailnet_key.ws_join.key";
      sensitive = true;
    };
    hm_join_key = {
      value = lib.tf.ref "tailscale_tailnet_key.hm_join.key";
      sensitive = true;
    };
  };
}
