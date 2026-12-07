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
  entries = builtins.removeAttrs ports [
    "mk"
    "legacy"
  ];
  names = builtins.attrNames entries;

  # 先找出缺字段的条目，再对完整条目做唯一性检查：否则 `.id` / `.http`
  # 的解引用会先抛原始 "attribute missing"，永远到不了 missingFields 的
  # 友好诊断。
  missingFields = builtins.filter (n: !(entries.${n} ? id) || !(entries.${n} ? http)) names;
  completeNames = builtins.filter (n: !(builtins.elem n missingFields)) names;

  ids = map (n: entries.${n}.id) completeNames;
  https = map (n: entries.${n}.http) completeNames;

  countOf = x: l: builtins.length (builtins.filter (y: y == x) l);

  dupIds = builtins.filter (x: countOf x ids > 1) ids;
  dupHttps = builtins.filter (x: countOf x https > 1) https;

  # 用 mk/legacy 写入的 derived 标记区分来源；legacy 允许任意端口段。
  derived = builtins.filter (n: entries.${n}.derived or false) completeNames;
  badDerived = builtins.filter (n: entries.${n}.http > 29999) derived;
  badDerivedFormula = builtins.filter (n: entries.${n}.http != 20000 + entries.${n}.id) derived;

  allTestsPass =
    dupIds == [ ]
    && dupHttps == [ ]
    && missingFields == [ ]
    && badDerived == [ ]
    && badDerivedFormula == [ ];
in
{
  testResults = {
    inherit
      dupIds
      dupHttps
      missingFields
      badDerived
      badDerivedFormula
      ;
    inherit allTestsPass;
  };

  assertion = lib.assertMsg allTestsPass ''
    Port registry consistency test failed!

    Duplicate ids:    ${toString dupIds}
    Duplicate https:  ${toString dupHttps}
    Missing fields:   ${toString missingFields}
    Derived out of range: ${toString badDerived}
    Derived formula mismatch (http != 20000 + id): ${toString badDerivedFormula}
  '';
}
