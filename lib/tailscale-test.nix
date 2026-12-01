# nix-unit suite：tailscale 角色 -> tag / join key 映射。
# 被测：lib/tailscale.nix（与源码同目录）。
# 这份映射同时被 NixOS、Darwin、terranix 消费，漂移是静默的。
{ lib }:
let
  tailscale = import ./tailscale.nix { inherit lib; };
in
{
  testRoleWs = {
    expr = tailscale.roleInfo "ws";
    expected = {
      tag = "tag:ws";
      secretName = "TAILSCALE_AUTH_KEY_WS";
      secretPath = "tailscale/auth_key_ws";
    };
  };

  testRoleVps = {
    expr = tailscale.roleInfo "vps";
    expected = {
      tag = "tag:vps";
      secretName = "TAILSCALE_AUTH_KEY_VPS";
      secretPath = "tailscale/auth_key_vps";
    };
  };

  testUnknownRoleRejected = {
    expr = (builtins.tryEval (tailscale.roleInfo "typo")).success;
    expected = false;
  };
}
