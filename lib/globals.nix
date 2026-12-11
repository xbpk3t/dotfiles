# Cross-host shared configuration that is NOT host identity metadata.
#
# Single source of truth for values that every host/user/home shares.
# Consumed by:
#   - modules/den/globals.nix  -> typed `den.schema.conf` option (den context)
#   - lib/special-args.nix     -> `globals` specialArg (NixOS/HM modules)
#   - outputs/default.nix      -> perSystem plumbing
#
# LUC-645 Phase 5 (Q4-A): these values moved out of flake.nix so the option can
# live in den's schema (typed) instead of a flake-parts `attrs` blob.
{
  # Gateway 模型 id：claude/codex/worktrunk/dimcode 共用，升级只改这里。
  # 存裸 id；claude 的 alias 再拼 CC 侧 1M context 标记 [1m]。
  # 列表以 gateway /v1/models 实测为准（2026-12-11）。
  models = {
    dsf = "deepseek-v4.1-flash";
    glm = "glm-5.3-flash";
    gpt = "gpt-6.2-astra";
  };

  # LLM gateway origin：claude/codex/opencode/dsh/ocr 共用。
  # 存裸 origin（anthropic 协议直接用）；OpenAI 兼容路径由各端自行拼 /v1。
  # 服务别名（DNS-only A 指向 agt relay）；agt 负责 TLS + kernel-TCP relay。
  # 注意：dev 本地 client 也会绕 agt 一次；后续可按 host 覆盖。
  llmGateway = "https://llm.lucc.dev";

  # 全局身份常量：所有 host 共享。
  # Why: user/time/editor 不是 fleet topology，不该每个节点在
  # fleet registry 里复制一份；per-host 差异由 host 模块覆盖。
  identity = {
    user = {
      username = "luck";
      mail = "yyzw@live.com";
    };
    time = {
      timeZone = "Asia/Shanghai";
    };
    editor = {
      command = "hx";
      desktopEntry = "Helix.desktop";
      lazygitPreset = "helix";
    };
  };

  networking.nameservers = [
    "119.29.29.29"
    "223.5.5.5"
    "2400:3200::1"
    "2606:4700:4700::1111"
  ];

  # Tailnet devices that are not fleet hosts (phones/tablets/...).
  # `task nix:hosts:peers` treats these as known, not undeclared.
  tailnet.knownDevices = [
    {
      name = "nod-am";
      owner = "luck";
      note = "phone";
    }
  ];

  # Global system preferences shared across hosts.
  # 用户密码 hash 走 sops（ME_PASS_HASH），见 secrets/default.nix。
  auth = {
    # Human/ops keys trusted across the fleet.
    adminKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDth3yFJZ2p5tID2W2AHI3s6t6B8oU3nSVBIJANNxyIG nixos-cntr"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF7x+rABbX8F5M7o3JhuzC3nifn3/ePgLXp5WaW/8FiE nixos-vps"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFbnHbU+syywmhd+ywtJwsc8+IKuuph5Ol+TmxC8pZHH luck@macos-ws"
    ];

    # Dedicated deploy keys, trusted on VPS hosts only. Keeping
    # these separate from adminKeys lets a compromised node's
    # deploy key be rotated without touching human access.
    deployKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIzVmb4UevRyQgVJ649u1fc7yghYic3gdK7BF4dryEmn nixos-vps-agt-deploy"
    ];
  };
}
