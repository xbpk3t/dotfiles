# nix-unit suite：mihomo outbounds 的协议映射。
# 被测：lib/mihomo/outbounds.nix（与源码同目录）。
{ lib }:
let
  uuid = "00000000-0000-0000-0000-000000000000";
  publicKey = "PUBLIC_KEY";
  shortId = "SHORT_ID";
  password = "PASSWORD";

  mkOutbounds =
    servers:
    import ./outbounds.nix {
      inherit
        lib
        servers
        uuid
        publicKey
        shortId
        password
        ;
    };

  allProtocols = {
    label = "node-a";
    server = "203.0.113.10";
    vlessPort = 443;
    vmessWs = {
      port = 8443;
      domain = "vmess.example.com";
      path = "/ws";
    };
    hy2 = {
      port = 443;
      domain = "hy2.example.com";
      up_mbps = 100;
      down_mbps = 50;
    };
    tuic = {
      port = 443;
      domain = "tuic.example.com";
      congestionControl = "bbr";
    };
    anytls = {
      port = 443;
      domain = "anytls.example.com";
      alpn = [ "h2" ];
    };
  };

  minimal = {
    label = "minimal";
    server = "203.0.113.20";
    vlessPort = 443;
  };

  byType = type: outbounds: lib.lists.findFirst (p: p.type == type) null outbounds.proxies;
in
{
  testAllProtocols = {
    expr =
      let
        outbounds = mkOutbounds [ allProtocols ];
      in
      {
        count = builtins.length outbounds.proxies;
        inherit (outbounds) tags;
        types = map (p: p.type) outbounds.proxies;
      };
    expected = {
      count = 5;
      tags = [
        "node-a-vless"
        "node-a-vmess"
        "node-a-hy2"
        "node-a-tuic"
        "node-a-anytls"
      ];
      types = [
        "vless"
        "vmess"
        "hysteria2"
        "tuic"
        "anytls"
      ];
    };
  };

  testOptionalProtocolsFiltered = {
    expr =
      let
        outbounds = mkOutbounds [ minimal ];
      in
      {
        count = builtins.length outbounds.proxies;
        inherit (outbounds) tags;
        types = map (p: p.type) outbounds.proxies;
      };
    expected = {
      count = 1;
      tags = [ "minimal-vless" ];
      types = [ "vless" ];
    };
  };

  testProtocolFields = {
    expr =
      let
        outbounds = mkOutbounds [ allProtocols ];
        vless = byType "vless" outbounds;
        vmess = byType "vmess" outbounds;
        hy2 = byType "hysteria2" outbounds;
        tuic = byType "tuic" outbounds;
        anytls = byType "anytls" outbounds;
      in
      {
        vlessPort = vless.port;
        vlessPublicKey = vless."reality-opts"."public-key";
        vlessShortId = vless."reality-opts"."short-id";
        vmessHost = vmess."ws-opts".headers.Host;
        vmessPath = vmess."ws-opts".path;
        hy2Up = hy2.up;
        hy2Down = hy2.down;
        tuicCongestion = tuic."congestion-controller";
        anytlsAlpn = anytls.alpn;
      };
    expected = {
      vlessPort = 443;
      vlessPublicKey = "PUBLIC_KEY";
      vlessShortId = "SHORT_ID";
      vmessHost = "vmess.example.com";
      vmessPath = "/ws";
      hy2Up = "100Mbps";
      hy2Down = "50Mbps";
      tuicCongestion = "bbr";
      anytlsAlpn = [ "h2" ];
    };
  };

  testHy2WithoutSpeedFields = {
    expr =
      let
        hy2 = byType "hysteria2" (mkOutbounds [
          {
            label = "hy2-no-speed";
            server = "203.0.113.21";
            vlessPort = 443;
            hy2 = {
              port = 443;
              domain = "hy2.example.com";
            };
          }
        ]);
      in
      {
        hasUp = hy2 ? up;
        hasDown = hy2 ? down;
      };
    expected = {
      hasUp = false;
      hasDown = false;
    };
  };

  testLabelFallback = {
    expr =
      let
        outbounds = mkOutbounds [
          {
            name = "by-name";
            server = "203.0.113.22";
            vlessPort = 443;
          }
          {
            tag = "by-tag";
            server = "203.0.113.23";
            vlessPort = 443;
          }
          {
            server = "203.0.113.24";
            vlessPort = 443;
          }
        ];
      in
      outbounds.tags;
    expected = [
      "by-name-vless"
      "by-tag-vless"
      "203.0.113.24-vless"
    ];
  };
}
