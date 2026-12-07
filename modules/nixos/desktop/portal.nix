# XDG desktop portal 的唯一 owner（NixOS 层）。
#
# 为什么单独成文件：
#   - portal 不是 GNOME 的私有配置，而是「会话需要什么能力」的公共契约；
#   - 之前 NixOS 层（modules/nixos/desktop/gnome.nix）和 Home Manager 层
#     （home/nixos/gnome.nix）各写了一份 `config.common.default`，
#     两份值相同所以能 eval 通过，但改一处忘另一处就会静默分叉；
#   - 现在只在这里定义，HM 层不再碰 portal。
#
# 配置语义（xdg-desktop-portal 1.17+）：
#   - `config.common.default`：没有 per-desktop 配置时的 fallback 顺序；
#   - `configPackages`：包自带的 `$desktop-portals.conf`，按 desktop 名匹配；
#   - `extraPortals`：真正要装进系统的 portal backend 实现。
#
# 当前只有一个 session（GNOME），所以顺序是 gnome → gtk：
#   - gnome portal 提供 GNOME 专属能力（截图 UI、全局快捷键、远程桌面）；
#   - gtk portal 兜底文件选择器等通用能力。
# 将来若增加第二个 session，在这里按 session 追加，而不是在各 DE 模块里各写一份。
{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.modules.desktop.gnome.enable {
    xdg.portal = {
      enable = true;

      extraPortals = [ pkgs.xdg-desktop-portal-gnome ];

      config.common.default = [
        "gnome"
        "gtk"
      ];
    };
  };
}
