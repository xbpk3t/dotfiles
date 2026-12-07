# `ports` 作为 den shared entity schema 上的 typed option。
#
# 照 modules/den/globals.nix 的模式：
#   * SHAPE 是 submodule（拼错 key / 缺字段在 eval 期失败）
#   * 每个 entity（host / user / home）通过 `den.schema.conf` 继承，
#     aspect 可以直接 `{ ports, ... }` 拿到
#   * VALUES 仍来自 lib/ports.nix（单一来源）
#
# 消费方式：den 把 ports 注册成 shared entity 上的 typed option，host/home
# 实体（以及 aspect）可以用 `config.ports` 读到它。specialArgs 不注入 ports。
#
# ⚠ 目前还没有任何 NixOS/HM 模块读它（compose/Caddyfile 里的端口仍是手写
# 字面量，由 tests/ports-test.nix 保一致性）。新增消费方时用 `config.ports`，
# 不要再从 specialArgs 找。两者最终都指向 lib/ports.nix，不存在第二份数据。
{ lib, ... }:
let
  values = import ../../lib/ports.nix;

  portEntry = lib.types.submodule {
    options = {
      id = lib.mkOption {
        description = "appId，全表唯一。新服务用 ports.mk 派生，存量用 ports.legacy 存值。";
        type = lib.types.ints.positive;
      };
      http = lib.mkOption {
        description = "宿主侧 HTTP 端口。mk 派生的是 20000+id；legacy 是历史原值。";
        type = lib.types.port;
      };
      note = lib.mkOption {
        description = "这端口是谁、被谁引用（给人看的，不参与求值）。";
        type = lib.types.nullOr lib.types.str;
        default = null;
      };
      derived = lib.mkOption {
        description = "true = ports.mk 派生（http 必须落在 20000-29999）；false = legacy 存值。";
        type = lib.types.bool;
        default = false;
      };
    };
  };

  portsType = lib.types.submodule {
    options = {
      mk = lib.mkOption {
        description = "派生构造器：mk id → { id; http = 20000 + id; }。";
        type = lib.types.functionTo portEntry;
        readOnly = true;
      };
      legacy = lib.mkOption {
        description = "存值构造器：legacy { id; http; note ? null; }。";
        type = lib.types.functionTo portEntry;
        readOnly = true;
      };
    }
    //
      lib.mapAttrs
        (
          name: _:
          lib.mkOption {
            description = "端口条目 ${name}。";
            type = portEntry;
          }
        )
        (
          builtins.removeAttrs values [
            "mk"
            "legacy"
          ]
        );
  };
in
{
  den.schema.conf.options.ports = lib.mkOption {
    description = "端口注册表：appId → { id; http; note }。只纳管 compose host 端口与 Caddy upstream。";
    type = portsType;
    default = values;
  };
}
