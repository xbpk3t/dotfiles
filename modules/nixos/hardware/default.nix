# 硬件能力层：需要「机器上真的有这个硬件」才成立的模块。
#
# 与 desktop/ 的区别：desktop 是「有图形会话」才成立，hardware 是「有这块硬件」才成立。
# 两者正交 —— 无头物理机可能有蓝牙，GNOME 也可能跑在没有蓝牙的机器上。
{ mylib, ... }:
{
  imports = mylib.scanPaths ./.;
}
