# deploy-rs node construction, decoupled from configuration building.
#
# Before LUC-645 this logic lived in lib/mkHost.nix, which built the NixOS /
# darwin / system-manager configurations AND the deploy nodes in one pass.
# Den now owns configuration building (den.hosts / den.homes), so this file
# takes the ALREADY-BUILT configurations and only wires deploy-rs.
#
# Why keep this at all: den has no deploy concept. deploy-rs is ours to own.
#
# Per kind:
#   nixos  -> one `system` profile via deployLib.activate.nixos
#   darwin -> one `system` profile via activate.custom ./activate
#   sm     -> two profiles: `system` (system-manager) + `home` (standalone HM)
#   home   -> no deploy nodes (ansible-hm is driven by the Taskfile instead)
{
  inputs,
  mylib,
}:
{
  name,
  node,
  # Pre-built configurations from den. Only the ones this kind needs.
  nixosConfiguration ? null,
  darwinConfiguration ? null,
  systemConfiguration ? null,
  homeConfiguration ? null,
}:
let
  inherit (node) system;
  deployLib = inputs."deploy-rs".lib.${system};
  primaryUser = (import ./globals.nix).identity.user.username;

  # deploy-rs only exists for nodes with a deploy driver. `home` nodes are
  # vendor-managed and deploy through ansible-hm (Taskfile route), never here.
  deployDriver = node.deployDriver or null;

  mkNixosDeploy = mylib.fleet.deployRsNode {
    inherit name node deployLib;
    inherit nixosConfiguration;
    remoteBuild = node.deploy.remoteBuild or true;
  };

  mkDarwinDeploy =
    (mylib.fleet.deployTarget {
      inherit name node;
      defaultSshUser = primaryUser;
      remoteBuild = node.deploy.remoteBuild or true;
    })
    // {
      magicRollback = node.deploy.magicRollback or false;
      profiles.system = {
        user = "root";
        path = deployLib.activate.custom darwinConfiguration.system "./activate";
      };
    };

  mkSmDeploy = mylib.fleet.deploySmHmNode {
    inherit name node deployLib;
    systemToplevel = systemConfiguration.config.build.toplevel;
    homeActivationPackage = homeConfiguration;
    remoteBuild = node.deploy.remoteBuild or true;
  };
in
# Returns the deploy-rs node value, or null when this node is not deployed by
# deploy-rs. Callers filter with `node.deployDriver == "deploy-rs"`, so null
# only surfaces if that filter and this function ever disagree.
if deployDriver != "deploy-rs" then
  null
else if node.kind == "nixos" then
  mkNixosDeploy
else if node.kind == "darwin" then
  mkDarwinDeploy
else if node.kind == "sm" then
  mkSmDeploy
else if node.kind == "home" then
  # Unreachable by construction (nodes.nix rejects home + deploy-rs), kept as a
  # loud failure instead of a silent skip.
  throw "deploy-node: kind=home node '${name}' cannot use deploy-rs"
else
  throw "deploy-node: unsupported kind '${node.kind}' for node '${name}'"
