# 内部服务的监听端口：单一事实来源。
#
# 这些端口出现在四个互不相邻的地方，必须保持一致：
#   1. 服务自己的监听配置（模块的 option 默认值）
#   2. host 侧的客户端配置（substituter URL、Hydra URL）
#   3. tailnet ACL 的 grant（放行 src → dst:port）
#   4. ACL 的 tests（回归断言）
#
# 之前它们是各写一遍的字面量，改端口时 ACL 不会跟着变，表现为「服务在跑但
# 访问被控制面静默拒绝」，排查成本很高。集中到这里之后，改一处即可。
{
  # Hydra UI / REST。dev 上的 hydra-server 监听此端口。
  hydraPort = 3000;

  # niks3 read-proxy / push API。dev 上的 niks3-server 监听此端口，
  # 同时是所有 host 的 substituter 端口。
  niks3Port = 5753;

  # Magpie WebUI（dev 上的 host Caddy）。
  magpiePort = 3430;
}
