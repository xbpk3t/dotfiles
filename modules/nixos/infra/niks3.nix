# niks3：S3-backed binary cache。
#
# Why niks3 而不是 nix-serve / attic：
#   - 签名：narinfo 用 Ed25519 签名，host 侧不需要关掉全局 `require-sigs`；
#     nix-serve 没有签名，只能靠 `require-sigs = false`，等于给所有
#     substituter 降级。
#   - 存储：直接写 Cloudflare R2（已有凭据），不占 dev 的 /nix；GC 由 niks3
#     自己的引用跟踪做，和 nix GC 解耦。
#   - 未来：comin 的 niks3 pin 模式（nlewo/comin#207）落地后，host 侧可以
#     完全跳过 eval，只需要 pin → realise。
#
# 拓扑：只有 dev 跑 server。读路径经内置 read-proxy（R2 桶私有，不给公网
# 直读），因此 substituter 是 `http://<dev tailnet ip>:5753`，仅 tailnet 可达。
{
  config,
  inputs,
  lib,
  mylib,
  ...
}:
let
  # 与 Terraform / terranix 共用同一份 infra facts，不在模块里再写一遍
  # account id。endpoint 由 account_id 派生，唯一来源是 infra/facts.nix。
  infraFacts = import ../../../infra/facts.nix;
  ports = import ../../../lib/infra-ports.nix;

  cfg = config.modules.infra.niks3;
  cache = mylib.nixCacheSettings;
in
{
  imports = [ inputs.niks3.nixosModules.niks3 ];

  options.modules.infra.niks3 = {
    enable = lib.mkEnableOption "niks3 S3-backed binary cache";

    port = lib.mkOption {
      type = lib.types.port;
      default = ports.niks3Port;
      defaultText = lib.literalExpression "ports.niks3Port";
      description = ''
        HTTP port of the niks3 server (socket-activated). 与 host 侧
        substituter 用的是同一个常量（lib/nix-cache-settings.nix）。
      '';
    };

    publicUrl = lib.mkOption {
      type = lib.types.str;
      default = cache.niks3Url;
      description = ''
        URL hosts use as a substituter. Tailnet-only by design (a DNS-only A
        record pointing at dev's tailnet IP); the R2 bucket itself is private,
        reads go through niks3's read proxy.
      '';
    };

    bucket = lib.mkOption {
      type = lib.types.str;
      default = "dots-cache";
      description = "R2 bucket holding NARs and narinfos.";
    };

    gcOlderThan = lib.mkOption {
      type = lib.types.str;
      default = "720h";
      description = ''
        Retention for cached closures. 30 days covers several rollbacks without
        letting R2 usage grow unbounded (free tier is 10 GB).
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.niks3 = {
      enable = true;
      # 监听所有接口，访问控制交给防火墙（只放行 tailscale0）。socket activation
      # 让 niks3 重启期间连接排队而不是被拒绝。
      httpAddr = "0.0.0.0:${toString cfg.port}";
      cacheUrl = cfg.publicUrl;

      s3 = {
        endpoint = infraFacts.cloudflare.r2_endpoint;
        inherit (cfg) bucket;
        region = "auto";
        useSSL = true;
        accessKeyFile = config.sops.secrets.NIKS3_S3_AK.path;
        secretKeyFile = config.sops.secrets.NIKS3_S3_SK.path;
      };

      apiTokenFile = config.sops.secrets.NIKS3_API_TOKEN.path;
      signKeyFiles = [ config.sops.secrets.NIKS3_SIGN_KEY.path ];

      # 桶私有：Nix 客户端经 niks3 代理读，不直连 R2。
      readProxy.enable = true;

      abortIncompleteUploadsDays = 0;

      gc = {
        enable = true;
        olderThan = cfg.gcOlderThan;
        schedule = "daily";
      };
    };

    # R2 的生命周期规则需要 GetLifecycleConfiguration/PutLifecycleConfiguration，
    # 现有 R2 token 没这两个权限；用模块自己的 option 关掉这条 backstop
    # （0 = 不安装规则，也不刷 warning），而不是注入一个不存在的环境变量。

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ cfg.port ];

    # 四个 secret 用同一份 owner/mode：niks3 服务自己读。
    # NIKS3_S3_AK/SK 与 CF_R2_AK/SK 是同一个 sops key，但后者是 owner=luck
    # 的 user secret（0400），niks3 用户读不到；sops-nix 每个 secret 一个文件。
    sops.secrets = {
      NIKS3_S3_AK = {
        key = "cf/r2/ak";
        owner = "niks3";
        group = "niks3";
        mode = "0400";
      };
      NIKS3_S3_SK = {
        key = "cf/r2/sk";
        owner = "niks3";
        group = "niks3";
        mode = "0400";
      };
      NIKS3_API_TOKEN = {
        key = "niks3/api_token";
        owner = "niks3";
        group = "niks3";
        mode = "0400";
      };
      NIKS3_SIGN_KEY = {
        key = "niks3/sign_key";
        owner = "niks3";
        group = "niks3";
        mode = "0400";
      };
    };
  };
}
