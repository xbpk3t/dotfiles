# 仓库背景（OCR review 默认上下文）

这是个人 dotfiles：NixOS / nix-darwin / home-manager 的 flake-parts fleet。

## 结构

- `hosts/<family>/<machine>/`：一个节点 = meta.nix（跨机事实）+ default.nix（系统）+ home.nix（用户）。节点名 = `<family>-<machine>`。
- `hosts/_base/<name>/`：共享类型层（nixos-vps / nixos-desktop / nixos-wsl / sm-vps），不是节点。
- `home/{core,base,nixos,darwin}`：HM 用户配置；`modules/{nixos,darwin,sm}`：系统模块。
- `lib/`：helper；`lib/fleet/nodes.nix` 是唯一扫描 hosts/ 的地方。
- den（github:denful/den）负责把 host/home 实体实例化成 flake 输出；`den.homes` 是显式声明的，不会从 `host.users` 自动派生。
- 部署三轨：deploy-rs（nixos/darwin）、deploy-rs + 后处理（sm-vps）、Ansible 本地 build（hm-only PA）。

## 判断约定

- 配置求值一律带 `--impure`；`builtins.pathExists` 在 pure eval 下返回 false，不是报错。
- 注释掉的配置是刻意保留的历史/备选，不要当作生效项，也不要建议删除。
- 同一包被多个模块安装时 HM buildEnv 会去重。
- HM 的 dconf gvariant 数组会 concatenate；`types.json` 会深层合并。
- 本仓 Nix 允许「先 attrset、后属性路径」；`nix-instantiate --parse` 通过即语法合法。
- 只报会导致 eval/build/activation 失败、刷机后无网络/无 IP/无法登录、数据丢失、secret 泄露、或跨文件契约不一致的问题。
- 需要真机才能确认的运行时行为，标注「待真机验证」，不要当作 finding。
