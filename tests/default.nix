{
  pkgs,
  lib ? pkgs.lib,
}:
let
  # 注意：这里把“可 import 的测试表达式”包装成真正的 derivation，
  # 这样它们才能进入 flake `checks`，成为默认质量闸门的一部分。
  mkEvalCheck =
    name: testFile:
    let
      testResult = import testFile { inherit lib; };
    in
    assert testResult.assertion;
    pkgs.writeText "${name}.json" (builtins.toJSON testResult.testResults);
in
{
  # 真实目录测试：验证仓库里的 services tree 仍然满足 `scanPaths` 的契约。
  # 注：原 mock 版（scan-paths-test.nix）已删除——real 版对真实目录断言，
  #     并且直接调用 mylib.scanPaths，是更强的契约。
  scan-paths = mkEvalCheck "real-scan-paths-test" ./real-scan-paths-test.nix;

  # 端口注册表一致性（CHANGES-TODO T25）：id/http 唯一、字段齐全、派生段不越界。
  ports = mkEvalCheck "ports-test" ./ports-test.nix;
}
