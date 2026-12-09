use ./eval.nu [nix-eval-json]

# Evaluate the repository fleet view.
export def load-fleet [root: path]: nothing -> record {
    let expr = '
let
  flake = builtins.getFlake (toString ./.);
  lib = flake.inputs.nixpkgs.lib;
  fleet = import ./lib/fleet { inherit lib; };
in {
  nodes = fleet.nodes;
  deployRoutes = fleet.deployRoutes;
  singboxServers = fleet.singboxServers;
  nezha = fleet.nezha;
  knownDevices = (import ./lib/globals.nix).tailnet.knownDevices;
  checks = fleet.checks;
}
'
    nix-eval-json $expr --expression --cwd $root
}

# Evaluate .#deployRoutes for the repository flake.
export def load-deploy-routes [root: path]: nothing -> record {
    nix-eval-json '.#deployRoutes' --cwd $root
}
