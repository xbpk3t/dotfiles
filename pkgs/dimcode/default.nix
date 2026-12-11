{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:
let
  # Dim (dimcode) 的 alpha 通道只发 npm 包，没有 standalone release 可抓：
  #   dimcode-alpha            JS 启动器（我们不装，见下）
  #   dimcode-<platform>       原生 CLI + App Server（真正的可执行文件）
  #   dimcode-web              Web workspace 静态资源（只有 `dima web` 用到）
  #
  # 升级流程（alpha 掉版很快，这是唯一维护点）：
  #   1. 改 version
  #   2. 重算 hash：
  #        nix store prefetch-file --json https://registry.npmjs.org/dimcode-linux-x64/-/dimcode-linux-x64-$VER.tgz
  #      （linux-x64 / linux-arm64 / darwin-arm64 / web 四个）
  #
  # 为什么不用 nvfetcher：它拿不到 npm 的 prerelease tag（alpha 通道的
  # dist-tag 就是 alpha），而这里只活几天、等上游 HM 模块，不值得引入一套
  # 版本源。上游出官方 HM module 后整个 pkgs/dimcode 删掉。
  version = "0.1.0-alpha.31";

  platformPackages = {
    x86_64-linux = {
      name = "linux-x64";
      hash = "sha256-Gcb0LEsu+p87hTw4Iz1gUMj1qDVWx/lZxhY7XZEzuXk=";
    };
    aarch64-linux = {
      name = "linux-arm64";
      hash = "sha256-rTU5QRJv+UgkKl5WrTVrbq4bQ3QlPQxP/r01OL5V7j8=";
    };
    aarch64-darwin = {
      name = "darwin-arm64";
      hash = "sha256-sv/oIJuxM2PtaW48Pp4uThfjAju6YMtDeU9+Oj/k2iU=";
    };
  };

  platform =
    platformPackages.${stdenv.hostPlatform.system}
      or (throw "dimcode: unsupported system ${stdenv.hostPlatform.system}");

  webPackage = fetchurl {
    url = "https://registry.npmjs.org/dimcode-web/-/dimcode-web-${version}.tgz";
    hash = "sha256-vQlT7yD4cCx2pwI72Uv3yZ70LkcmiHzqLc0+jL+glTw=";
  };

  nativePackage = fetchurl {
    url = "https://registry.npmjs.org/dimcode-${platform.name}/-/dimcode-${platform.name}-${version}.tgz";
    inherit (platform) hash;
  };
in
stdenv.mkDerivation {
  pname = "dimcode";
  inherit version;

  src = nativePackage;

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  # 原生 CLI 用到 libgcc_s.so.1（dim-terminal-transport / dim-sharing 也是同一份
  # 依赖）；darwin 不需要。
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib ];

  # 原生包已经编译好，别动符号。
  dontStrip = true;
  dontConfigure = true;
  dontBuild = true;

  # npm tarball 是 package/ 根：--strip-components=1 后得到
  # bin/ default-plugins.json plugins/ licenses/ NOTICE LICENSE。
  # 目录形状必须和 npm 包一致：CLI 按"自身可执行文件的上一级目录"去找
  # plugins/ 与 default-plugins.json（实测：把整包拷到别处仍能列出
  # plugin-authoring），所以这里不能把二进制单独拎到 $out/bin。
  unpackPhase = ''
    runHook preUnpack
    mkdir -p native web
    tar -xzf ${nativePackage} -C native --strip-components=1
    tar -xzf ${webPackage} -C web --strip-components=1
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/libexec/dimcode $out/share/dimcode
    cp -a \
      native/bin \
      native/default-plugins.json \
      native/plugins \
      native/licenses \
      native/NOTICE \
      native/LICENSE \
      native/release-manifest.json \
      $out/libexec/dimcode/

    cp -a web/web $out/share/dimcode/web

    runHook postInstall
  '';

  meta = {
    description = "Dim (dimcode alpha) coding agent, native CLI and App Server";
    homepage = "https://github.com/arcships/dim";
    license = lib.licenses.mit;
    mainProgram = "dimcode";
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = builtins.attrNames platformPackages;
  };

  # 本地打包只因为 nixpkgs 没有它。nixpkgs 收编后由
  # tests/nixpkgs-absence.nix 报错。
  passthru.absentFromNixpkgs = "dimcode";
}
