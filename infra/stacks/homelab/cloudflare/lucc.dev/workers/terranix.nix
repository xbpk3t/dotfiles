# terranix: Cloudflare Workers custom domains for lucc.dev.
#
# 生成：
#   task tf:terranix
# 回退：git revert 会恢复同目录被删除的 HCL 文件。
#
# Worker 脚本由各自的部署链路负责，infra 只负责域名/DNS ownership。
#
# docs.lucc.dev / blog.lucc.dev 由各自仓库的 cf 配置管理，刻意不纳入这里，
# 避免 Terraform 和 cf 双写。dp / cloudflare_temp_email 已下线并从 Terraform 移除。
_:
let
  facts = import ../../../../../facts.nix;
  infraLib = import ../../../../../terranix-lib.nix;
in
{
  terraform = infraLib.mkTerraform {
    stateKey = "homelab/cloudflare/lucc.dev/workers/terraform.tfstate";
    r2Endpoint = facts.cloudflare.r2_endpoint;
    providers.cloudflare = {
      source = "cloudflare/cloudflare";
      version = "~> 5.0";
    };
  };

  provider.cloudflare = { };

  # custom domain 由 Cloudflare 自动创建/接管 DNS 记录和证书。
  resource.cloudflare_workers_custom_domain.music = {
    account_id = facts.cloudflare.account_id;
    zone_id = facts.cloudflare.zone_id;
    hostname = "music.lucc.dev";
    service = "music";
  };
}
