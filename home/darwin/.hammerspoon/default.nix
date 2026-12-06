# 空模块 shim，唯一作用是让 `mylib.scanPaths` 能 import 这个目录。
#
# home/darwin/default.nix 用 `mylib.scanPaths ./.`，它把每个**子目录**都当 nix 模块
# import；没有 default.nix 就报 `path '.../.hammerspoon/default.nix' does not exist`。
#
# Hammerspoon 只读 init.lua 和 Spoons/，不会读这个文件；它会被 HM 一起复制成
# ~/.hammerspoon/default.nix，无害。**不要删**：删了整个 darwin 配置就求值失败。
{ }
