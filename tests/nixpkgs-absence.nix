{
  lib,
  pkgs,
  # 本仓库自己打包的包（dagu / dimcode 等）。带 passthru.absentFromNixpkgs 的
  # 才参与检查，其余忽略。
  candidates,
  # 不叠本仓 overlay 的 nixpkgs。用 legacyPackages 而不是重新 import，
  # 保证和 flake.lock 里同一个 nixpkgs。
  upstream,
}:

# 断言「因为 nixpkgs 没有才自己打包」的包，在 nixpkgs 收编后能被发现。
#
# 失败模式是静默的：nixpkgs 有了 dagu，但 overlay 继续遮蔽它，本地那份（带
# 自己的 patch / 版本策略）还是一直被用。这个 check 把「nixpkgs 追上了」变成
# 红色，逼人做决定：改用上游，或者删掉 passthru.absentFromNixpkgs 表示
# 刻意保留本地版本。
#
# 纯求值：`nix flake check --no-build` 就能抓到，不构建任何东西。

let
  landed = lib.concatLists (
    lib.mapAttrsToList (
      name: package:
      let
        # 只认显式声明的标记；没有标记的包不归这个 check 管。
        marker = (builtins.tryEval (package.absentFromNixpkgs or null)).value or null;
      in
      lib.optional (marker != null && upstream ? ${marker}) "`${marker}`（本地打包为 `${name}`）"
    ) candidates
  );
in

lib.throwIf (landed != [ ]) (
  "nixpkgs 已经有这些包了（${pkgs.stdenv.hostPlatform.system}）：\n  "
  + lib.concatStringsSep "\n  " landed
  + "\n\n  删掉本地包改用 nixpkgs 的，或去掉 passthru.absentFromNixpkgs"
  + " 表示刻意保留本地版本。"
) (pkgs.writeText "nixpkgs-absence" "nixpkgs has no locally-packaged package yet\n")
