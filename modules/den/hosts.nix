# den.hosts / den.homes from hosts/**/meta.nix.
#
# Core idea (see LUC-645): meta.nix IS the host entity. We do not translate it
# into a second declaration shape — the node attrset produced by
# lib/fleet/nodes.nix is assigned verbatim to `den.hosts.<system>.<name>`, so
# `host.tailscale.ip` and `meta.tailscale.ip` are the same value at the same
# path. There is no intermediate field whitelist: adding a field to meta.nix
# needs no change here.
#
# What den needs that meta.nix must not carry (derived from the path / kind):
#   - `system`: registry key          -> den.hosts.<system>.<name>
#   - `name` / `hostName`: registry key (nodes.nix already derives both)
#   - `class`: from kind (nixos | darwin | systemManager)
#   - `aspect`: defaults to den.aspects.<name>, so it is left unset
#
# sm (system-manager) is split into two den entities (S2 decision):
#   den.hosts.<sys>.<name>        class = "systemManager" -> systemConfigs.<name>
#   den.homes.<sys>."<user>@<name>"                        -> homeConfigurations."<user>@<name>"
# That replaces the old single node with two outputs plus hand-written pairing.
{ lib, ... }:
let
  inherit (import ../../lib/fleet/nodes.nix { inherit lib; }) nodes;

  # The fleet's primary human user comes from globals.identity (lib/globals.nix),
  # never from meta.nix. The same values back the typed
  # `den.schema.conf.globals` option (modules/den/globals.nix), so aspects and
  # this file cannot drift. Additional users come from meta.nix `users.<name>`.
  primaryUser = (import ../../lib/globals.nix).identity.user.username;

  # kind -> den host class. `home` is not a host class at all: it only ever
  # produces a standalone home, so it is filtered out of den.hosts below.
  # NOTE: written as explicit if/else because `<attrset>.${x} or null` parses as
  # `(<attrset>.${x}) or ...` over the whole dynamic path and silently yields an
  # attrset instead of null for an unknown kind.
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

  # Nodes that produce an OS-class configuration (nixos / darwin / sm).
  hostNodes = lib.filterAttrs (_: node: hostClassOf node.kind != null) nodes;

  # Nodes that only produce a standalone Home Manager configuration.
  # Home-only nodes plus sm nodes: both need a standalone home entity
  # (S2 decision: sm = systemConfigs.<name> + homeConfigurations.<user>@<name>).
  # sm's home.nix is the Home Manager entry point for that machine.
  homeOnlyNodes = lib.filterAttrs (_: node: node.kind == "home") nodes;
  smNodesWithHome = lib.filterAttrs (_: node: node.kind == "sm" && hasHome node) nodes;
  standaloneHomeNodes = homeOnlyNodes // smNodesWithHome;

  # The fleet's single human user. `globals.identity.user.username` is the
  # source of truth (flake.nix); meta.nix must not repeat it.
  defaultUser = primaryUser;

  # A host has Home Manager content when its directory contains home.nix
  # (mirrors lib/mkHost.nix's `hasHome`).
  hasHome = node: builtins.pathExists (node.path + "/home.nix");

  # meta.nix already carries `system`, so group by it instead of hardcoding
  # the supported system list.
  bySystem = lib.groupBy (node: node.system) (lib.attrValues hostNodes);

  # Home Manager entry point per user.
  #
  # Convention (keeps the wiring declarative, no per-host code):
  #   primary user -> hosts/<family>/<machine>/home.nix   (the existing chain)
  #   other users  -> home/<user>/default.nix             (shared, user-scoped)
  # A user with no file simply gets no home modules.
  homeImportsFor =
    node: user:
    let
      hostHome = node.path + "/home.nix";
      sharedHome = ../../home + "/${user}/default.nix";
    in
    if user == primaryUser then
      lib.optional (builtins.pathExists hostHome) hostHome
    else
      lib.optional (builtins.pathExists sharedHome) sharedHome;

  # The primary user is always present; meta.nix `users` ADDS accounts, it does
  # not replace the primary one.
  usersFor =
    node: if node.kind == "sm" then { } else { ${primaryUser} = { }; } // (node.users or { });

  mkHostEntry =
    node:
    let
      users = usersFor node;
      userHomeImports = lib.mapAttrs (user: _: homeImportsFor node user) users;
    in
    (removeAttrs node [ "kind" ])
    // {
      class = hostClassOf node.kind;
      # den's `users` attrset: the primary user by default, or `meta.users`.
      #
      # systemManager (S2): the HOME is a separate den.homes entity, and the sm
      # system config has no user account of its own (legacy lib/mkHost.nix's
      # mkSmSystem passes system-modules only, no users). Declaring users here
      # would make den emit users.users.<n> into the system-manager config,
      # which has no `group` to satisfy the assertion.
      inherit users;
    }
    // lib.optionalAttrs (lib.any (v: v != [ ]) (lib.attrValues userHomeImports)) {
      # Read by modules/den/instantiate.nix as `host.__userHomeImports`.
      # Kept on the host ENTITY (not the aspect): den treats unknown aspect
      # keys as content and would silently ignore them.
      #
      # Presence rule: only hosts where SOME user has home imports get the
      # Home Manager module. A per-user map with all-empty lists (hosts without
      # home.nix) must NOT count as "has a home" — that would register
      # home-manager.users.<n> with no modules and fail on home.stateVersion.
      __userHomeImports = userHomeImports;
    };

  hostsBySystem = lib.mapAttrs (
    _: list: lib.listToAttrs (map (node: lib.nameValuePair node.name (mkHostEntry node)) list)
  ) bySystem;

  # Home-only nodes: a standalone home named "<user>@<host>" so it can reach
  # the host's facts and (when the host is declared) its osConfig.
  homesBySystem = lib.groupBy (node: node.system) (lib.attrValues standaloneHomeNodes);

  mkHomeEntry =
    node:
    (removeAttrs node [ "kind" ])
    // {
      class = "homeManager";
      userName = (node.users or { }).primary or defaultUser;
    };

  homesFlat = lib.mapAttrs (
    _: list:
    lib.listToAttrs (
      map (
        node:
        lib.nameValuePair "${(node.users or { }).primary or defaultUser}@${node.name}" (mkHomeEntry node)
      ) list
    )
  ) homesBySystem;
in
# Single `den` attrset: statix's repeated_keys rule flags `den.x` / `den.y`
# spelled separately.
{
  den = {
    # den.hosts.<system>.<name> = <node>. Values are the meta.nix attrset
    # verbatim (minus `kind`, which den does not know about).
    hosts = hostsBySystem;

    # Standalone homes: kind = "home" nodes, plus sm nodes (S2: a sm node
    # produces both a system config and a home).
    homes = homesFlat;

    # Walk exactly the systems that actually have nodes; adding a host on a new
    # platform needs no edit here.
    systems = lib.unique (map (node: node.system) (lib.attrValues nodes));

    # Output names are den's defaults for hosts (nixosConfigurations /
    # darwinConfigurations / systemConfigs).
    #
    # Homes are pinned to the NODE name instead of den's `user@host` default:
    # everything downstream (deploy nodes, Taskfile routes, hostEvalChecks)
    # keys homes by node name, and Phase 4 must not change any output name.
    # TODO(Phase 5): when the second (test) user lands, revisit this — two
    # users on one host would collide on the node name and need `user@host`
    # keys plus consumer updates.
    schema.home =
      {
        config,
        lib,
        ...
      }:
      {
        intoAttr = lib.mkDefault [
          "homeConfigurations"
          (lib.last (lib.splitString "@" config.name))
        ];
      };
  };
}
