#!/usr/bin/env nu

use ../../.nu/mod.nu [assert-dir fail find-repo-root print-plan require-command run-capture]

# 新 host 骨架生成器（CHANGES-TODO T15）。
#
#   task nix:prov:new-host FAMILY=<family> MACHINE=<machine> [BASE=<_base 名称>] [DRY_RUN=true]
#   或：nu .taskfile/nix/scripts/new-host.nu <family> <machine> [--base <_base 名称>] [--dry-run]
#
# 只做四件事：
#   1. 校验 family / machine 匹配 [a-z0-9]+(-[a-z0-9]+)*（它们会拼成 hostname）
#   2. 从 hosts/_base/<base>/ 复制骨架，生成 meta.nix / default.nix / home.nix
#   3. 立刻跑 `nix eval` 验证 toplevel.drvPath；失败就删掉刚建的目录
#   4. 打印下一步两条命令
#
# 刻意不做的事：
#   - 不生成 deploy 块：能不能远程部署、auto 与否是运维决策，不是模板能猜的
#   - 不猜 tailscale.ip：要等设备真的 join 之后 `tailscale ip -4` 才有值
#   - 不写 hardware 四件套：facter/磁盘/GPU 都是到货后实测的事实
#
# 目录契约（lib/fleet/nodes.nix 会在 eval 时强制）：
#   hosts/<family>/<machine>/   节点在 leaf；节点名 = "<family>-<machine>"
#   hosts/_base/<name>/         共享层，永远不是节点
#
# 为什么要检查 base：desktop 与 vps 两套 base 各带一套磁盘布局，
# 同时 import 会在 fileSystems."/".fsType 上冲突（见 hosts/nixos-ws/vps）。
# 所以 --base 必须是一个真实存在的 hosts/_base/<name>/。

const NAME_PATTERN = '^[a-z0-9]+(-[a-z0-9]+)*$'

def validate-segment [label: string, value: string]: nothing -> nothing {
    if ($value | is-empty) {
        fail $'($label) 不能为空'
    }
    if not ($value =~ $NAME_PATTERN) {
        fail $'($label) 必须匹配 [a-z0-9]+(-[a-z0-9]+)*，实际是 "($value)"'
    }
}

def validate-base [root: path, base: string]: nothing -> path {
    let base_root = $root | path join 'hosts' '_base'
    assert-dir $base_root --label 'hosts/_base' | ignore
    # 本脚本只生成 NixOS host（kind = "nixos"）：base 必须有 default.nix +
    # home.nix；sm-vps 是 systemManager，hm/nixos-wsl 缺模板文件，都不能选。
    let entries = (try {
        ls $base_root
    } catch {|err|
        fail $'failed to list hosts/_base: ($err.msg)'
    })
    let available = (
        $entries
        | where type == dir
        | get name
        | each {|p| $p | path basename }
        | where {|b|
            let dir = $base_root | path join $b
            [
                ($b != 'sm-vps')
                (($dir | path join 'default.nix') | path exists)
                (($dir | path join 'home.nix') | path exists)
            ] | all {|ok| $ok }
        }
        | sort
    )
    let path = $base_root | path join $base
    if not ($path | path exists) {
        fail $'base 不存在: hosts/_base/($base)。可选: ($available | str join ", ")'
    }
    if not ($base in $available) {
        fail $'base 不可用: hosts/_base/($base)（需要 default.nix + home.nix，且不能是 systemManager）。可选: ($available | str join ", ")'
    }
    $path
}

# meta.nix 只写「跨机事实」里模板能确定的部分；hostName/name/path 由路径派生，
# 写进去会被 lib/fleet/nodes.nix 的 forbidden 断言拦下。
def render-meta [family: string, machine: string, state_version: string, base: string]: nothing -> string {
    # role 会决定 tailscale auth key / device tag：VPS base → vps，其余 → ws。
    let role = if $base == 'nixos-vps' { 'vps' } else { 'ws' }
    # 机器形态与 tailscale.role 正交：desktop base 是物理机，其余先按 vm 起。
    let form = if $base == 'nixos-desktop' { 'physical' } else { 'vm' }
    $'# ($machine): fleet-visible facts only.
# 节点名由路径 hosts/($family)/($machine) 派生为 "($family)-($machine)"。
#
# TODO: 到货/入网后补齐下面几项：
#   comments.online = true
#   tailscale.ip = "<tailscale ip -4 的输出>"
#   deploy = { remoteBuild = true; };   # 想远程部署才加
#   infra.nezha.agent.uuid：VPS base 默认开 nezha agent，没 uuid 会 eval 失败；
#   用 `uuidgen` 生成一次后固定（dashboard 靠它去重）。若这台机器不跑 nezha，
#   在 default.nix 里 mkForce 关掉 modules.infra.nezha.agent.enable。
{
  kind = "nixos";
  system = "x86_64-linux";
  stateVersion = "($state_version)";

  comments = {
    lifecycle = "staging";
    online = false;
    owner = "luck";
    hosting = {
      form = "($form)";
      # provider = "<tencent-cloud|racknerd|volcengine|...>";  # vm/pa 才需要
    };
    # billing = { endDate = "YYYY-MM-DD"; autoRenew = false; };  # 仅付费机
  };

  tailscale = {
    role = "($role)";
  };

  ssh = {
    # 未入网前先用 MagicDNS 名占位，满足 fleet 可寻址断言。
    host = "($family)-($machine)";
  };
}
'
}

def render-default [base: string]: nothing -> string {
    $'{ lib, ... }:
{
  imports = [
    ../../_base/($base)
    # sops secrets：user-group.nix 等模块要读 ME_PASS_HASH 等 secret，
    # 缺这一行 eval 会直接报 attribute 缺失。
    ../../../secrets/default.nix
  ];

  # TODO: 机器级差异写在这里（引导器、网卡形态、GPU、电源策略）。
  # 类型层已经在 _base/($base) 里给了 mkDefault 基线，这里只写覆盖。

  # VPS base 默认开 nezha agent，但它要求每台机器一个固定 uuid。
  # 模板默认关掉：新机器先能 eval 通过，要监控时再生成 uuid 并打开。
  #   modules.infra.nezha.agent = {
  #     enable = true;
  #     uuid = "<uuidgen 的输出>";
  #   };
  modules.infra.nezha.agent.enable = lib.mkForce false;
}
'
}

def render-home [base: string]: nothing -> string {
    $'{ ... }:
{
  imports = [
    ../../_base/($base)/home.nix
  ];

  # TODO: 节点级 home 差异写在这里。类型层的开关见 _base/($base)/home.nix。
}
'
}

# 先校验 base 再 mkdir：base 缺文件时不能在目标路径留下半成品目录。
# （实际文件由 render-* 生成；这里只确保模板来源存在并建目录。）
def create-target [root: path, base: string, target: path]: nothing -> nothing {
    let base_dir = $root | path join 'hosts' '_base' $base
    for f in ['default.nix' 'home.nix'] {
        let src = $base_dir | path join $f
        if not ($src | path exists) {
            fail $'base 缺少模板文件: ($src)'
        }
    }
    try {
        mkdir $target
    } catch {|err|
        fail $'failed to create target directory ($target): ($err.msg)'
    }
    null
}

def eval-check [root: path, node: string]: nothing -> bool {
    let expr = $'.#nixosConfigurations.($node).config.system.build.toplevel.drvPath'
    let result = (run-capture ['nix' 'eval' '--impure' '--raw' $expr] --cwd $root)
    if $result.exit_code != 0 {
        print --stderr '✗ eval 失败，正在删除刚建的目录：'
        print --stderr ($result.stderr | str trim)
        return false
    }
    print $'✓ eval 通过：($result.stdout | str trim)'
    true
}

# git 是外部依赖。它不在 PATH 里时，脚本要给出清楚错误而不是半途炸开：
# flake eval 只看得见 git 索引里的文件，没有 git 就无法验证新 host。
def require-git []: nothing -> string {
    require-command 'git'
}

def main [
    family: string
    machine: string
    --base: string = 'nixos-vps'   # 骨架来源：hosts/_base/<base>/
    --dry-run                       # 只打印计划，不落盘
] {
    validate-segment 'family' $family
    validate-segment 'machine' $machine

    # 先查依赖，再动文件系统：缺 git 时不应该建出任何目录。
    let git = require-git

    let root = (find-repo-root)
    let base_dir = (validate-base $root $base)
    let node = $'($family)-($machine)'
    let target = $root | path join 'hosts' $family $machine
    # git 要相对仓库根的路径：绝对路径在 git rm 里行为不一致。
    let rel = $'hosts/($family)/($machine)'

    if ($target | path exists) {
        fail $'目录已存在: ($target)'
    }

    let family_dir = $root | path join 'hosts' $family
    let family_preexisting = ($family_dir | path exists)
    if ($family_dir | path exists) {
        # 家族目录必须同 kind；混 kind 会被 lib/fleet/nodes.nix 断言拦下。
        let existing = (
            try { ls $family_dir } catch {|_| [] }
            | where type == dir
            | get name
            | where {|p| (($p | path join 'meta.nix') | path exists) }
        )
        if ($existing | is-not-empty) {
            print --stderr $'注意：hosts/($family) 已有节点 ($existing | length) 个，新节点必须同 kind（nixos）。'
        }
    }

    print $'■ 计划：'
    print $'  base   : hosts/_base/($base)  (($base_dir))'
    print $'  target : ($target)'
    print $'  node   : ($node)'
    print $'  文件   : meta.nix default.nix home.nix'

    if $dry_run {
        print-plan 'new-host' {
            base: $'hosts/_base/($base)'
            target: $target
            node: $node
            files: 'meta.nix default.nix home.nix'
        } --commands [
            $'git add -- ($rel)'
            $'nix eval --impure --raw .#nixosConfigurations.($node).config.system.build.toplevel.drvPath'
        ] --cleanup [
            $'rm -rf ($target)'
            $'git rm --cached -r --quiet --ignore-unmatch -- ($rel)'
        ]
        print ''
        print '⚠ --dry-run：未落盘'
        return
    }

    # 从这一刻起，任何失败都必须回滚（目录 + git 索引）。
    # 用 try/catch 包住，避免 git 缺失 / eval 报错时留下半成品目录。
    try {
        create-target $root $base $target
        let state_version = '26.05'
        render-meta $family $machine $state_version $base | save --force ($target | path join 'meta.nix')
        render-default $base | save --force ($target | path join 'default.nix')
        render-home $base | save --force ($target | path join 'home.nix')

        # flake eval 只看得见 git 索引里的文件；新目录必须先 add 才能被求值。
        let add = (run-capture [$git 'add' '--' $rel] --cwd $root)
        if $add.exit_code != 0 {
            fail $'git add 失败：($add.stderr | str trim)'
        }

        if not (eval-check $root $node) {
            fail 'eval 未通过'
        }
    } catch {|err|
        # 先删工作区目录，再从索引里移除（顺序反了 git rm --cached 会抱怨文件不存在）。
        if ($target | path exists) { rm --recursive $target }
        # 本次才新建的 family 目录也要删：空 family 会触发 nodes.nix 的
        # "family has no machines" 断言，让整个 flake eval 失败。
        if (not $family_preexisting) and ($family_dir | path exists) and ((ls $family_dir | is-empty)) {
            rm --recursive $family_dir
        }
        let undo = (run-capture [$git 'rm' '--cached' '-r' '--quiet' '--ignore-unmatch' '--' $rel] --cwd $root)
        if $undo.exit_code != 0 {
            print --stderr $'⚠ 清理 git 索引失败，请手动执行：git rm --cached -r ($rel)'
        }
        fail $'已回滚（目录与 git 索引都已清理）：($err.msg)'
    }

    print ''
    print '下一步：'
    print $'  1. 按实际机器补 hardware.nix（facter 报告 / 磁盘 / GPU）'
    print $'  2. task nix:prov FLAKE=.#($node) HOST=root@<ip> PHASES=disko,install'
}
