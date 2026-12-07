{
  mylib,
  ...
}:
{
  # 这里需要注意 mkOutOfStoreSymlink 后面如果配置为相对路径，会被hm认为是nix的一部分，会被作为 /nix/store 软链接到相应的HOME目录下。如果配置为绝对路径，会被指向到 nix store之外的可变目录
  #
  # 源目录在 home/darwin/.hammerspoon/（与 darwin 模块放在一起，不再是仓库根）。
  # 为什么要 .hammerspoon/default.nix：home/darwin/default.nix 用 mylib.scanPaths，
  # 会把本目录当 nix 模块 import，缺 default.nix 就报 path does not exist。
  # 那个文件是空模块 shim，Hammerspoon 不读它，**删了 darwin 配置会直接求值失败**。
  home.file.".hammerspoon" = {
    source = mylib.relativeToRoot "home/darwin/.hammerspoon";
    recursive = true;
    force = true;
  };
}
