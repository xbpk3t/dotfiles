# 端口注册表的一致性断言（CHANGES-TODO T25，Q7）。
#
# 四件事：
#   1. id 全表唯一
#   2. http 全表唯一
#   3. 每个条目都有 id / http
#   4. mk 派生段（http >= 20000）必须 <= 29999
#
# 挡不住的：compose.yml / Caddyfile 里手写的字面量。那需要扫文件，二期再做。
{
  lib ? import <nixpkgs/lib>,
}:
let
  ports = import ../lib/ports.nix;

  # 去掉构造器，只剩数据条目。
  entries = builtins.removeAttrs ports [ "mk" "legacy" ];
  names = builtins.attrNames entries;

  ids = map (n: entries.${n}.id) names;
  https = map (n: entries.${n}.http) names;

  countOf = x: l: builtins.length (builtins.filter (y: y == x) l);

  dupIds = builtins.filter (x: countOf x ids > 1) ids;
  dupHttps = builtins.filter (x: countOf x https > 1) https;

  missingFields = builtins.filter (
    n: !(entries.${n} ? id) || !(entries.${n} ? http)
  ) names;

  derived = builtins.filter (n: entries.${n}.http >= 20000) names;
  badDerived = builtins.filter (n: entries.${n}.http > 29999) derived;

  allTestsPass =
    dupIds == [ ]
    && dupHttps == [ ]
    && missingFields == [ ]
    && badDerived == [ ];
in
{
  testResults = {
    inherit
      dupIds
      dupHttps
      missingFields
      badDerived
      ;
    allTestsPass = allTestsPass;
  };

  assertion = lib.assertMsg allTestsPass ''
    Port registry consistency test failed!

    Duplicate ids:    ${toString dupIds}
    Duplicate https:  ${toString dupHttps}
    Missing fields:   ${toString missingFields}
    Derived out of range: ${toString badDerived}
  '';
}
