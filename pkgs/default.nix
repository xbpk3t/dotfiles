pkgs:
let
  sources = pkgs.callPackage ./sources.nix { };
in
{
  voltagent-subagents = sources.voltagent-subagents.src;
  dagu = pkgs.callPackage ./dagu { };
  apm-bin = pkgs.callPackage ./apm-bin {
    inherit (sources)
      apm-bin-x86_64-linux
      apm-bin-aarch64-linux
      apm-bin-aarch64-darwin
      apm-bin-x86_64-darwin
      ;
  };

  # dimcode: 上游只发 npm 包（alpha 通道），包内自带原生二进制与 web 资源。
  # 版本/哈希在包内维护（pkgs/dimcode/default.nix），不进 nvfetcher。
  dimcode = pkgs.callPackage ./dimcode { };
}
