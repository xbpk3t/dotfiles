#!/usr/bin/env nu

# Fleet metadata entrypoints.
#
#   nu meta.nu list
#   nu meta.nu show <node>
#   nu meta.nu json
#   nu meta.nu md
#   nu meta.nu check
#   nu meta.nu peers
#
# 求值使用 flake-locked nixpkgs（flake.inputs.nixpkgs.lib），不依赖 NIX_PATH，
# 避免 <nixpkgs> channel 与 flake.lock 漂移。

def repo-root []: nothing -> path {
    $env.FILE_PWD | path join ../../.. | path expand
}

def eval-fleet []: nothing -> record {
    let root = (repo-root)
    cd $root
    let expr = '
let
  flake = builtins.getFlake (toString ./.);
  lib = flake.inputs.nixpkgs.lib;
  fleet = import ./lib/fleet { inherit lib; };
in {
  # 只挑可 JSON 序列化的视图；lib/fleet 还导出 deployRsNode 等函数。
  nodes = fleet.nodes;
  deployRoutes = fleet.deployRoutes;
  derperNodes = fleet.derperNodes;
  singboxServers = fleet.singboxServers;
  nezha = fleet.nezha;
  tailnetNodes = fleet.tailnetNodes;
  checks = fleet.checks;
}
'
    let result = (^nix eval --impure --json --expr $expr | complete)
    if $result.exit_code != 0 {
        error make { msg: $'failed to evaluate lib/fleet: ($result.stderr | str trim)' }
    }
    $result.stdout | from json
}

def sorted-json []: any -> string {
    to json | ^jq -S .
}

def main [] {
    print "usage: nu meta.nu <list|show <node>|json|md|check|peers>"
}

def "main list" [] {
    eval-fleet | get nodes | columns | sort | each {|n| print $n } | ignore
}

def "main show" [node: string] {
    let fleet = (eval-fleet)
    let names = ($fleet.nodes | columns)
    if not ($node in $names) {
        error make { msg: $'unknown node: ($node) (known: ($names | sort | str join ", "))' }
    }
    $fleet.nodes | get $node | sorted-json
}

def "main json" [] {
    let fleet = (eval-fleet)
    {
        schemaVersion: 1
        nodes: $fleet.nodes
        deployRoutes: $fleet.deployRoutes
        derperNodes: $fleet.derperNodes
        singboxServers: $fleet.singboxServers
        nezha: $fleet.nezha
        tailnetNodes: $fleet.tailnetNodes
        checks: $fleet.checks
    } | sorted-json
}

def "main md" [] {
    let fleet = (eval-fleet)
    let rows = (
        $fleet.nodes
        | transpose name node
        | each {|r|
            let c = ($r.node | get -o comments | default {})
            let h = ($c | get -o hosting | default {})
            let b = ($c | get -o billing | default {})
            let route = ($fleet.deployRoutes | get -o $r.name | default {})
            {
                Host: $r.name
                Form: ($h | get -o form | default "-")
                Lifecycle: ($c | get -o lifecycle | default "active")
                Online: ($c | get -o online | default null)
                Owner: ($c | get -o owner | default "-")
                Provider: ($h | get -o provider | default "-")
                Deploy: ($route | get -o driver | default "-")
                "Billing end": ($b | get -o endDate | default "-")
            }
        }
    )
    $rows | to md
}

def "main check" [] {
    let fleet = (eval-fleet)
    let bad = ($fleet.checks | transpose name ok | where {|r| $r.ok == false })
    if ($bad | is-empty) {
        print "all fleet checks passed"
    } else {
        $bad | to md
        exit 1
    }
}

# 声明节点 vs tailscale 实际 peer。用于发现 undeclared 设备（如手机 nod-am）。
def "main peers" [] {
    let fleet = (eval-fleet)
    let declared = ($fleet.nodes | columns | sort)
    let result = (^tailscale status --json | complete)
    if $result.exit_code != 0 {
        error make { msg: $'tailscale status failed: ($result.stderr | str trim)' }
    }
    let peers = (
        $result.stdout
        | from json
        | get -o Peer
        | default {}
        | values
        | each {|p|
            {
                device: ($p.DNSName | split row '.' | first)
                online: ($p | get -o Online | default false)
                lastSeen: ($p | get -o LastSeen | default null)
            }
        }
        | sort-by device
    )
    let undeclared = ($peers | where {|p| not ($p.device in $declared) })
    {
        declared: $declared
        peers: $peers
        undeclared: $undeclared
    } | sorted-json
}
