#!/usr/bin/env nu

# Fleet/hosts metadata entrypoints.
#
#   nu hosts.nu list
#   nu hosts.nu show <node>
#   nu hosts.nu json
#   nu hosts.nu md
#   nu hosts.nu check
#   nu hosts.nu peers
#
# 求值使用 flake-locked nixpkgs（flake.inputs.nixpkgs.lib），不依赖 NIX_PATH，
# 避免 <nixpkgs> channel 与 flake.lock 漂移。

use ../../.nu/mod.nu [fail find-repo-root load-fleet run-capture run-checked]

def sorted-json []: record -> string {
    let raw = ($in | to json)
    let result = (run-capture ['jq' '-S' '.'] --stdin $raw)
    if $result.exit_code != 0 {
        fail $'jq failed to sort JSON: ($result.stderr | str trim)'
    }
    $result.stdout | str trim
}

def main [] {
    print 'usage: nu hosts.nu <list|show <node>|json|md|check|peers>'
}

def "main list" []: nothing -> nothing {
    let fleet = (load-fleet (find-repo-root))
    $fleet.nodes | columns | sort | each {|name| print $name } | ignore
}

def "main show" [node: string]: nothing -> string {
    let fleet = (load-fleet (find-repo-root))
    let names = ($fleet.nodes | columns)
    if not ($node in $names) {
        fail $'unknown node: ($node) (known: ($names | sort | str join ", "))'
    }
    $fleet.nodes | get -o $node | sorted-json
}

def "main json" []: nothing -> string {
    let fleet = (load-fleet (find-repo-root))
    {
        schemaVersion: 1
        nodes: $fleet.nodes
        deployRoutes: $fleet.deployRoutes
        singboxServers: $fleet.singboxServers
        nezha: $fleet.nezha
        knownDevices: $fleet.knownDevices
        checks: $fleet.checks
    } | sorted-json
}

def "main md" []: nothing -> string {
    let fleet = (load-fleet (find-repo-root))
    let rows = (
        $fleet.nodes
        | transpose name node
        | each {|row|
            let comments = ($row.node | get -o comments | default {})
            let hosting = ($comments | get -o hosting | default {})
            let billing = ($comments | get -o billing | default {})
            let route = ($fleet.deployRoutes | get -o $row.name | default {})
            {
                Host: $row.name
                Form: ($hosting | get -o form | default '-')
                Lifecycle: ($comments | get -o lifecycle | default 'active')
                Online: ($comments | get -o online | default null)
                Owner: ($comments | get -o owner | default '-')
                Provider: ($hosting | get -o provider | default '-')
                Deploy: ($route | get -o driver | default '-')
                "Billing end": ($billing | get -o endDate | default '-')
            }
        }
    )
    $rows | to md
}

def "main check" []: nothing -> nothing {
    let fleet = (load-fleet (find-repo-root))
    let bad = ($fleet.checks | transpose name ok | where {|row| not $row.ok })
    if ($bad | is-empty) {
        print 'all fleet checks passed'
    } else {
        $bad | to md
        exit 1
    }
}

# 声明节点 vs tailscale 实际 peer。
#
# 比较用 tailnet 设备名（meta 的 tailscale.hostname，缺省等于节点名），
# 而不是 fleet 节点名：hm-lightvela 的设备名是 hermes-wb，直接拿节点名
# 比会误报 undeclared。globals.tailnet.knownDevices 里的设备（手机等）
# 不算 undeclared。
def "main peers" []: nothing -> string {
    let fleet = (load-fleet (find-repo-root))
    let declared_devices = (
        $fleet.nodes
        | transpose name node
        | each {|row| ($row.node | get -o tailscale | default {} | get -o hostname | default $row.name) }
        | sort
    )
    let known = ($fleet.knownDevices | each {|device| $device.name } | sort)
    let result = (run-checked ['tailscale' 'status' '--json'])
    let status_json = (try {
        $result.stdout | from json
    } catch {|err|
        fail $'failed to parse tailscale status JSON: ($err.msg)'
    })
    let peers = (
        $status_json
        | get -o Peer
        | default {}
        | values
        | each {|peer|
            {
                device: ($peer.DNSName | split row '.' | first)
                online: ($peer | get -o Online | default false)
                lastSeen: ($peer | get -o LastSeen | default null)
            }
        }
        | sort-by device
    )
    let undeclared = (
        $peers | where {|peer| not (($peer.device in $declared_devices) or ($peer.device in $known)) }
    )
    {
        declared: $declared_devices
        known: $known
        peers: $peers
        undeclared: $undeclared
    } | sorted-json
}
