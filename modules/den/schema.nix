# Declared schema for the fleet metadata carried by hosts/**/meta.nix.
#
# LUC-645: `meta.nix` is assigned verbatim to `den.hosts.<sys>.<name>`, so every
# field it can contain must be a declared option before den's strict mode can be
# turned on (`den.schema.host.isStrict`). Declared on `den.schema.conf` so the
# same shape is shared by host, user and home entities (a kind="home" node also
# carries the whole meta).
#
# What this buys (MEASURED, not assumed):
#   * a TYPO in a meta.nix field name fails immediately:
#       STRICT MODE: "bogusField" is not declared on host (instance at ...)
#   * that is the whole win. den's strict check is NAME-LEVEL: the option TYPES
#     declared here are NOT enforced at the declaration site. Measured on this
#     repo: `stateVersion = 123`, `deploy.auto = "notabool"` and
#     `tailscale.role = "bogus-role"` are all accepted.
#   * therefore the shape assertions in lib/fleet/default.nix are NOT redundant
#     and must stay (hardware completeness, deploy.auto is bool, no deploy.sshUser,
#     no per-node identity, no hardware.mode/profile).
#
# Shape only, no defaults that change behaviour: every optional field defaults to
# null / empty so existing meta.nix files keep their exact meaning.
{ lib, ... }:
let
  opt = type: default: lib.mkOption { inherit type default; };
  maybe =
    type:
    lib.mkOption {
      type = lib.types.nullOr type;
      default = null;
    };
  opts = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
  };

  tailscaleType = lib.types.submodule {
    options = {
      ip = maybe lib.types.str;
      # ws = personal device, vps = public server.
      role = maybe (
        lib.types.enum [
          "ws"
          "vps"
          "hm"
        ]
      );
      # Overrides the node name when the tailnet device keeps another name.
      hostname = maybe lib.types.str;
    };
  };

  sshType = lib.types.submodule {
    options = {
      host = maybe lib.types.str;
      user = maybe lib.types.str;
      port = maybe lib.types.int;
      inherit opts;
      # Interactive high-latency hosts opt in to connection multiplexing.
      multiplex = opt lib.types.bool false;
    };
  };

  deployType = lib.types.submodule {
    options = {
      driver = maybe (
        lib.types.enum [
          "deploy-rs"
          "ansible-hm"
        ]
      );
      auto = opt lib.types.bool false;
      remoteBuild = opt lib.types.bool true;
      magicRollback = opt lib.types.bool true;
    };
  };

  hardwareType = lib.types.submodule {
    options = {
      cpuCores = lib.mkOption { type = lib.types.int; };
      memGiB = lib.mkOption { type = lib.types.int; };
      bwMbps = lib.mkOption { type = lib.types.int; };
      rttMs = lib.mkOption { type = lib.types.int; };
    };
  };

  derperType = lib.types.submodule {
    options = {
      domain = lib.mkOption { type = lib.types.str; };
      dnsKey = lib.mkOption { type = lib.types.str; };
      dnsComment = maybe lib.types.str;
    };
  };

  nezhaType = lib.types.submodule {
    options = {
      hub = opt lib.types.bool false;
      port = maybe lib.types.int;
    };
  };

  # sing-box protocol defaults are filled by lib/fleet/nodes.nix, so by the time
  # the entity sees them every declared protocol has port (and friends) set.
  singboxProtoType = lib.types.submodule {
    options = {
      port = lib.mkOption { type = lib.types.port; };
      path = maybe lib.types.str;
      domain = maybe lib.types.str;
      congestionControl = maybe lib.types.str;
      alpn = opts;
    };
  };

  singboxType = lib.types.submodule {
    options = {
      label = maybe lib.types.str;
      server = maybe lib.types.str;
      vlessPort = maybe lib.types.port;
      hy2 = maybe singboxProtoType;
      vmessWs = maybe singboxProtoType;
      tuic = maybe singboxProtoType;
      anytls = maybe singboxProtoType;
    };
  };
in
# Single `den` attrset: statix's repeated_keys rule flags `den.x` / `den.y`
# spelled separately.
{
  den.schema = {
    # Strict HOST entities: any attribute on a host that is not declared below
    # (nor built into den's entity type) fails at eval time. This is the whole
    # point of the schema module: meta.nix typos surface immediately.
    host.isStrict = true;

    # Same for standalone homes: `kind = "home"` nodes carry the same meta, so a
    # typo there must fail too. Verified to leave every home drv byte-identical.
    home.isStrict = true;

    conf.options = {
      # Bumped when the on-disk state schema changes; also the HM state anchor.
      stateVersion = maybe lib.types.str;

      # hosts/<family>/<machine> — set by lib/fleet/nodes.nix from the path.
      path = maybe lib.types.path;

      # host 级 nixpkgs 通道（lib/special-args.nix）。strict 模式必须声明，
      # 否则照文档在 meta.nix 写这个字段会被 "not declared on host" 拒绝。
      nixpkgsChannel = maybe (
        lib.types.enum [
          "rolling"
          "stable"
        ]
      );

      # Derived by lib/fleet/nodes.nix from kind + the deploy block.
      deployDriver = maybe (
        lib.types.enum [
          "deploy-rs"
          "ansible-hm"
        ]
      );

      tailscale = opt tailscaleType { };
      ssh = opt sshType { };
      deploy = opt deployType { };
      hardware = maybe hardwareType;
      derper = maybe derperType;
      nezha = opt nezhaType { };
      singbox = maybe singboxType;

      # Public IPv4, used by DNS/DERP records and sing-box endpoints.
      publicIpv4 = maybe lib.types.str;

      # Home Manager entry points per user (the few imports this host owns).
      # Kept on the host entity because den treats unknown ASPECT keys as content.
      __userHomeImports = opt (lib.types.attrsOf (lib.types.listOf lib.types.path)) { };
    };
  };
}
