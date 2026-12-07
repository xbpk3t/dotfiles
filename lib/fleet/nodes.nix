# Node discovery: hosts/**/meta.nix -> node-keyed attrset.
#
# This is the ONLY place that walks the hosts/ tree. Both consumers read it:
#   - modules/den/hosts.nix  -> den.hosts.<system>.<name> = <node>   (entity)
#   - lib/fleet/default.nix  -> derived fleet views (derper/singbox/nezha/deploy)
#   - infra/**/terranix.nix  -> fleet facts for Terraform
#
# Layout contract (strictly two levels, violations fail at eval time):
#   hosts/<family>/<machine>/    node lives at the leaf; node name = "<family>-<machine>"
#   hosts/_base/<name>/          shared layers (type/family), never a node
#
# meta.nix IS the host entity: whatever it declares becomes the node's freeform
# attributes verbatim. This module only adds identity derived from the path
# (name / hostName / path) and deployDriver, and normalizes singbox defaults.
# Adding a field to meta.nix therefore needs no change here.
{
  lib,
  hostsDir ? ../../hosts,
}:
let
  isDir = type: type == "directory";

  topEntries = builtins.readDir hostsDir;

  # Family / machine names allow lowercase letters, digits and single dashes
  # (they are concatenated into hostnames).
  nameSegment = name: builtins.match "[a-z0-9]+(-[a-z0-9]+)*" name != null;

  # kind -> den host class. `home` has no OS class (null).
  # Single source: modules/den/{hosts,aspects}.nix read this map, and knownKinds
  # is derived from it, so validation and mapping cannot drift.
  # Unknown kinds throw instead of mapping to null: a null would silently drop
  # the node from den.hosts, with no config and no error.
  kindToClass = {
    nixos = "nixos";
    darwin = "darwin";
    sm = "systemManager";
    home = null;
  };
  knownKinds = builtins.attrNames kindToClass;

  hostClassOf =
    kind:
    kindToClass.${toString kind}
    or (throw "fleet: unknown kind '${toString kind}' (expected one of ${lib.concatStringsSep ", " knownKinds})");

  # A node has Home Manager content when its directory contains home.nix.
  hasHome = node: builtins.pathExists (node.path + "/home.nix");

  # Remote deploy drivers. Derived per node below; exported so
  # modules/den/schema.nix uses the same enum instead of repeating the list.
  deployDrivers = [
    "deploy-rs"
    "ansible-hm"
  ];

  # sing-box protocol ports/paths are fleet conventions, not per-machine facts:
  # defaults live only here, meta declares just the fields that actually vary.
  singboxProtocolDefaults = {
    hy2 = {
      port = 8500;
    };
    vmessWs = {
      port = 9443;
      path = "/vmess";
    };
    tuic = {
      port = 10443;
      congestionControl = "bbr";
    };
    anytls = {
      port = 11443;
      alpn = [
        "h2"
        "http/1.1"
      ];
    };
  };

  # Only fill defaults for protocols the meta actually declares, so we never
  # conjure an unenabled protocol (singbox-server tests `singbox ? hy2`).
  # `domain` has no default: declaring a protocol requires a non-empty domain.
  normalizeSingbox =
    name: meta:
    if !(meta ? singbox) then
      meta
    else
      let
        sb = meta.singbox;
        declaredDefaults = lib.intersectAttrs sb singboxProtocolDefaults;
        missingDomains = lib.filter (protocol: (lib.attrByPath [ protocol "domain" ] "" sb) == "") (
          builtins.attrNames declaredDefaults
        );
      in
      assert lib.assertMsg (missingDomains == [ ])
        "fleet: '${name}' singbox protocols require non-empty domain: ${lib.concatStringsSep ", " missingDomains}";
      meta
      // {
        singbox =
          sb
          // {
            vlessPort = sb.vlessPort or 8443;
          }
          // lib.mapAttrs (protocol: defaults: defaults // sb.${protocol}) declaredDefaults;
      };

  # Tailscale 设备名（MagicDNS label）默认等于节点名；只有设备名与节点名
  # 不同的 host 才需要显式写 tailscale.hostname（例如 hm-lightvela → hermes-wb）。
  # 注意：`tailscale status` 的 HostName 是 OS hostname，DNSName 才是设备名；
  # 这里对齐的是后者。
  normalizeTailscale =
    name: meta:
    if !(meta ? tailscale) then
      meta
    else
      meta
      // {
        tailscale = meta.tailscale // {
          hostname = meta.tailscale.hostname or name;
        };
      };

  scanNode =
    name: path:
    let
      meta = import (path + "/meta.nix");
      forbidden = lib.filter (field: meta ? ${field}) [
        "hostName"
        "name"
        "path"
        "deployDriver"
      ];

      # The deploy driver is part of node identity but is derived from kind and
      # the deploy block, so no machine repeats it:
      #   - explicit deploy.driver wins (extension point for future drivers)
      #   - kind = "home" (vendor-managed PA) -> ansible-hm
      #   - any other node with a deploy block -> deploy-rs
      #   - no deploy block and not home -> not remotely deployable
      deployDriver =
        if meta ? deploy && meta.deploy ? driver then
          meta.deploy.driver
        else if meta.kind == "home" then
          "ansible-hm"
        else if meta ? deploy then
          "deploy-rs"
        else
          null;

      driverKnown = deployDriver == null || builtins.elem deployDriver deployDrivers;

      homeDriverValid = !(meta.kind == "home" && deployDriver == "deploy-rs");

      # Cheap pre-check for a friendly error with the node name; hostClassOf
      # itself now throws on unknown kinds, so this cannot drift into a
      # silent drop even if the assert is removed.
      kindKnown = builtins.elem meta.kind knownKinds;
    in
    assert lib.assertMsg kindKnown
      "fleet: '${name}' has unknown kind '${toString meta.kind}' (expected one of ${lib.concatStringsSep ", " knownKinds})";
    assert lib.assertMsg (forbidden == [ ])
      "fleet: '${name}' meta.nix must not declare ${lib.concatStringsSep ", " forbidden} (derived from the hosts path)";
    assert lib.assertMsg driverKnown
      "fleet: '${name}' has unknown deploy.driver '${toString deployDriver}' (expected deploy-rs or ansible-hm)";
    assert lib.assertMsg homeDriverValid
      "fleet: '${name}' is kind=home but deploy.driver=deploy-rs; use ansible-hm (default) or omit deploy.driver";
    normalizeTailscale name (normalizeSingbox name meta)
    // {
      inherit name path;
      hostName = name;
      inherit deployDriver;
    };

  # Directory contract (strictly two levels; violation = eval error):
  #   hosts/<family>/<machine>/   node always at the leaf; name = "<family>-<machine>"
  #   hosts/_base/<name>/         shared layer (type/family), not part of a hostname
  # A family directory may not contain non-node dirs (shared layers go to _base/).
  scanTop =
    topName:
    let
      topPath = hostsDir + "/${topName}";
      entries = builtins.readDir topPath;
      dirs = lib.filterAttrs (_: isDir) entries;
      children = lib.filterAttrs (
        childName: _:
        !(lib.hasPrefix "_" childName) && builtins.pathExists (topPath + "/${childName}/meta.nix")
      ) dirs;
      strays = lib.filter (childName: !(lib.hasPrefix "_" childName) && !(children ? ${childName})) (
        lib.attrNames dirs
      );
      kinds = lib.unique (
        lib.mapAttrsToList (childName: _: (import (topPath + "/${childName}/meta.nix")).kind) children
      );
      childNodes = lib.mapAttrs' (
        childName: _:
        lib.nameValuePair "${topName}-${childName}" (
          scanNode "${topName}-${childName}" (topPath + "/${childName}")
        )
      ) children;
    in
    assert lib.assertMsg (!(entries ? "meta.nix"))
      "fleet: '${topName}' is a top-level node; nodes must live at hosts/<family>/<machine>/, shared layers at hosts/_base/<name>/";
    assert lib.assertMsg (nameSegment topName)
      "fleet: family '${topName}' must be lowercase [a-z0-9-] (it becomes part of every hostname)";
    assert lib.assertMsg (children != { })
      "fleet: family '${topName}' has no machines; add hosts/${topName}/<machine>/ or delete the directory";
    assert lib.assertMsg (strays == [ ])
      "fleet: hosts/${topName}/ has non-node dirs: ${lib.concatStringsSep ", " strays} (prefix with _ for a non-node dir, or move shared layers to hosts/_base/)";
    assert lib.assertMsg (lib.all nameSegment (
      lib.attrNames children
    )) "fleet: machine dirs under hosts/${topName}/ must be lowercase [a-z0-9-]";
    assert lib.assertMsg (lib.length kinds == 1)
      "fleet: family '${topName}' mixes kinds (${lib.concatStringsSep ", " kinds}); a family is one kind of machine";
    {
      ${topName} = childNodes;
    };

  groups = lib.foldl' (acc: topName: acc // (scanTop topName)) { } (
    lib.filter (name: isDir topEntries.${name} && !(lib.hasPrefix "_" name)) (lib.attrNames topEntries)
  );

  # Node names must be globally unique: "<group>-<node>" derived from a group
  # subdir can collide with a top-level node dir, and foldl' `//` would silently
  # keep one -> fail loudly instead of letting a host vanish from outputs.
  allNodes = lib.foldl' (
    acc: group:
    let
      duplicates = lib.filter (nodeName: acc ? ${nodeName}) (lib.attrNames group);
    in
    if duplicates != [ ] then
      throw "fleet: duplicate node name(s): ${lib.concatStringsSep ", " duplicates}"
    else
      acc // group
  ) { } (lib.attrValues groups);
in
{
  inherit
    allNodes
    hostClassOf
    hasHome
    deployDrivers
    ;
  nodes = allNodes;
}
