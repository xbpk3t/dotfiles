_final: prev:
let
  customPkgs = import ./default.nix prev;
  # nixpkgs 27.05 的 haskellPackages 尚未适配 GHC 9.12：
  # language-docker / spdx 的 Cabal bounds 过窄，导致 hadolint 构建失败。
  # 临时 jailbreak；nixpkgs 修复后删掉这段。
  hs = prev.haskellPackages.override {
    overrides = _self: super: {
      language-docker = prev.haskell.lib.doJailbreak super.language-docker;
      spdx = prev.haskell.lib.doJailbreak super.spdx;
      hadolint = prev.haskell.lib.doJailbreak super.hadolint;
    };
  };
in
customPkgs
// {
  mihomo = prev.mihomo.overrideAttrs {
    tags = [
      "with_gvisor"
      "with_vless"
    ];
  };

  inherit (hs) hadolint;
}
