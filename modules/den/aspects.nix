# den.aspects.<node> from hosts/<family>/<machine>/{default,home}.nix
#
# This is the bridge that makes den use the EXISTING host modules unchanged.
#
# Each node gets ONE aspect named after it, and the aspect carries every class
# that node participates in:
#   nixos / darwin  hosts : { <class> = { imports = [ default.nix ]; }; homeManager = ... }
#   sm hosts (S2)         : { systemManager = ...; homeManager = ...; }
#   home-only hosts       : { homeManager = ...; }
#
# Why one aspect per node and not "<user>@<host>" homes:
#   den resolves a home's aspect by `home.name`, which is the registry key
#   (the node name here), not the `user@host` spelling. Putting the
#   systemManager and homeManager keys on the same aspect lets the host
#   instance pick the systemManager key and the home instance pick the
#   homeManager key — one declaration, two consumers, no name juggling.
#
# Nothing is rewritten: the modules are imported as-is, so `nix flake check`
# keeps exercising the same code while den and the legacy path coexist.
#
# Layout contract (from lib/fleet/nodes.nix):
#   hosts/<family>/<machine>/default.nix  -> OS class (nixos | darwin | systemManager)
#   hosts/<family>/<machine>/home.nix     -> Home Manager (only when present)
{ lib, ... }:
let
  inherit (import ../../lib/fleet/nodes.nix { inherit lib; }) nodes;

  # kind -> den host class. NOTE: explicit if/else; `<attrset>.${x} or null`
  # silently yields an attrset instead of null for an unknown kind.
  hostClassOf =
    kind:
    if kind == "nixos" then
      "nixos"
    else if kind == "darwin" then
      "darwin"
    else if kind == "sm" then
      "systemManager"
    else
      null;

  # den host class -> the aspect key that class content is written under.
  # `os` is a den battery that forwards to nixos + darwin ONLY, so
  # systemManager needs its own key.
  classKeyOf = {
    nixos = "nixos";
    darwin = "darwin";
    systemManager = "systemManager";
  };

  hostNodes = lib.filterAttrs (_: node: node.kind != "home") nodes;
  homeOnlyNodes = lib.filterAttrs (_: node: node.kind == "home") nodes;

  hostDefault = node: node.path + "/default.nix";
  hostHome = node: node.path + "/home.nix";
  hasHome = node: builtins.pathExists (hostHome node);

  # The Home Manager half. Present for any node with home.nix.
  homePart =
    node:
    lib.optionalAttrs (hasHome node) {
      homeManager = {
        imports = [ (hostHome node) ];
      };
    };

  mkHostAspect =
    node:
    let
      hostClass = hostClassOf node.kind;
      classKey = classKeyOf.${hostClass} or (throw "den: no aspect key for class '${hostClass}'");
    in
    {
      ${classKey} = {
        imports = [ (hostDefault node) ];
      };
    }
    // homePart node;

  mkHomeAspect = homePart;
in
# Single `den` attrset: statix's repeated_keys rule flags `den.x` / `den.y`
# spelled separately.
{
  den = {
    # systemManager is a native den host class (host.nix's `class` default
    # table) but den does not pre-register it in den.classes. Registering it
    # makes the aspect key of the same name valid class content instead of a
    # nested aspect.
    classes.systemManager = {
      description = "system-manager (non-NixOS Linux) configuration";
    };

    aspects = lib.mapAttrs (_: mkHostAspect) hostNodes // lib.mapAttrs (_: mkHomeAspect) homeOnlyNodes;
  };
}
