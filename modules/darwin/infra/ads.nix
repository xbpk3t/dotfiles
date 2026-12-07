# macOS 广告个性化 / 诊断上报的关闭项。
#
# 来源：isabelroses/dotfiles modules/darwin/security/ads.nix
#   https://github.com/isabelroses/dotfiles/blob/main/modules/darwin/security/ads.nix
#
# 域归属（关键）：
# - com.apple.AdLib 是**用户域**偏好（~/Library/Preferences），走 CustomUserPreferences。
# - com.apple.SubmitDiagInfo.AutoSubmit 必须在**系统域**
#   /Library/Preferences/com.apple.SubmitDiagInfo；写用户域大概率不生效。
#   CustomSystemPreferences 在 activation 里以 root 执行 `defaults write`，
#   等价于 `sudo defaults write`，正好是 CIS/STIG 检查项用的写法。
#
# 注意：`allowAdvertisingAudienceSegmentSharing` 是编造的 key，任何权威源都查不到，
# 不要再加回来。
{
  system.defaults = {
    CustomUserPreferences."com.apple.AdLib" = {
      # 关闭 Apple 个性化广告
      allowApplePersonalizedAdvertising = false;
      # 关闭广告标识符（IDFA）
      allowIdentifierForAdvertising = false;
    };

    # 系统域写显式路径，避免依赖 root 的域解析行为。
    CustomSystemPreferences."/Library/Preferences/com.apple.SubmitDiagInfo" = {
      # 关闭自动向 Apple 提交诊断 / 使用数据
      AutoSubmit = false;
    };
  };
}
