#!/usr/bin/env nu

use ../../.nu/mod.nu [
    assert-under
    fail
    find-repo-root
    load-deploy-routes
    nix-eval-raw
    print-command
    require-command
    run-checked
    run-capture
    shquote
    split-csv
    split-space
    ssh-capture
    ssh-opts
]

# Fleet deploy entrypoint for the three platform tracks.
#
#   nu deploy.nu routes --track <nixos-darwin|sm|hm>   # node names for Taskfile/gum
#   nu deploy.nu sm   [--node ...] [--nodes ...]       # deploy-rs + sm post-processing
#   nu deploy.nu hm   [--nodes ...] [--interactive]    # Ansible HM build/activate
#   nu deploy.nu hm --playbook hosts/_base/hm/ansible/first-contact.yml --nodes <node>
#
# Node facts come from flake .#deployRoutes (lib/fleet derives driver/kind).
# Taskfiles are thin wrappers; keep all deploy shell logic here.

const RELOAD_SCRIPT = 'set -e; sudo -n systemctl reload ssh 2>/dev/null || sudo -n systemctl reload sshd 2>/dev/null || true; sudo -n systemctl restart systemd-journald; sudo -n systemctl restart systemd-logind; echo "drop-ins reloaded"'

# Resolve repo root and fleet deploy routes once for CLI entrypoints.
def get-deploy-context []: nothing -> record {
    let repo_root = (find-repo-root)
    {
        repo_root: $repo_root
        routes: (load-deploy-routes $repo_root)
    }
}

# Node names for one platform track.
def route-names [routes: record, track: string]: nothing -> list<string> {
    let nodes = match $track {
        'nixos-darwin' => (
            $routes
            | transpose name route
            | where {|row| ($row.route.driver == 'deploy-rs') and ($row.route.kind != 'sm')}
        )
        'sm' => (
            $routes
            | transpose name route
            | where {|row| ($row.route.kind == 'sm') and ($row.route.driver == 'deploy-rs')}
        )
        'hm' => (
            $routes
            | transpose name route
            | where {|row| $row.route.driver == 'ansible-hm'}
        )
        _ => (fail $'unknown deploy track: ($track)')
    }

    $nodes | get name | sort
}

# Fetch one node's route or fail with a clear error.
def route-for [routes: record, node: string]: nothing -> record {
    let route = ($routes | get --optional $node)
    if $route == null {
        fail $'no deploy route for node: ($node)'
    }
    $route
}

# Split a comma-separated node list. Used by Taskfile NODES=... overrides.
def split-nodes [raw: string]: nothing -> list<string> {
    split-csv $raw
}

# Interactive multi-select via gum. `available` must be a non-empty list.
def select-nodes [available: list<string>, header: string]: nothing -> list<string> {
    let selected = (
        $available
        | str join (char newline)
        | ^gum choose --no-limit --header $header
    )
    $selected
    | lines
    | each {|node| $node | str trim }
    | where {|node| $node | is-not-empty}
}

def shell-path [user: string]: nothing -> string {
    let home_dir = if $user == root { '/root' } else { $'/home/($user)' }
    $'($home_dir)/.nix-profile/bin/zsh'
}

# Build the remote shell script with shell-quoted placeholders.
def build-switch-script [user: string, shell_path: string]: nothing -> string {
    let quoted_user = (shquote $user)
    let quoted_shell = (shquote $shell_path)
    r#'current=$(getent passwd __USER__ | cut -d: -f7); if [ "$current" != __SHELL_PATH__ ]; then sudo -n usermod -s __SHELL_PATH__ __USER__; echo "shell -> zsh"; else echo "shell already zsh"; fi'#
    | str replace --all __USER__ $quoted_user
    | str replace --all __SHELL_PATH__ $quoted_shell
}

def sm-deploy-args [node: string]: nothing -> list<string> {
    [
        'run'
        '--impure'
        '.#deploy-rs'
        '--'
        '--skip-checks'
        $'.#($node)'
        '--'
        '--impure'
    ]
}

def build-inventory [routes: record]: nothing -> list<string> {
    $routes
    | transpose name route
    | where {|row| $row.route.driver == 'ansible-hm'}
    | each {|row|
        let port = if $row.route.port == null { '' } else { $' ansible_port=($row.route.port)' }
        $'($row.name) ansible_host=($row.route.host) ansible_user=($row.route.sshUser)($port)'
    }
}

def inventory-content [...lines: string]: nothing -> string {
    (['[hm]'] | append $lines | str join (char newline)) + (char newline)
}

def remove-temp [generated: bool, path: path]: nothing -> nothing {
    if $generated {
        try {
            rm --force $path
        } catch {|err|
            print -e $'warning: failed to remove temp inventory ($path): ($err.msg)'
        }
    }
}

# SSH args shared by pre-check and sm post-processing, matching deploy-rs.
# Keepalive 防止 TCP 半开/远端卡住时 ConnectTimeout 之后仍然永久挂起。
def ssh-route-args [route: record]: nothing -> list<string> {
    ['-o' 'ServerAliveInterval=15' '-o' 'ServerAliveCountMax=3'] ++ (ssh-opts $route)
}

# Resolve a repo-relative path and refuse anything that escapes the repo root.
# `main hm --playbook` 用它把用户给的路径钉在仓库内。
def resolve-repo-output [root: path, value: path]: nothing -> path {
    let candidate = if ($value | str starts-with '/') or ($value | str starts-with '~') {
        $value | path expand
    } else {
        $root | path join $value | path expand
    }
    assert-under $root $candidate
}

# SSH 目标的两段都来自 flake 或 CLI，进 ssh 命令前先钉死字符集，
# 避免 `--node-host` 之类的输入被当成 ssh 选项（如 -oProxyCommand=...）。
def validate-ssh-user [user: string]: nothing -> string {
    if not ($user =~ '^[a-z_][a-z0-9_-]*$') {
        fail $'invalid ssh user: ($user)'
    }
    $user
}

def validate-ssh-host [host: string]: nothing -> string {
    if not ($host =~ '^[A-Za-z0-9._:@\[\]-]+$') {
        fail $'invalid ssh host: ($host)'
    }
    $host
}

# sm track invariant: deploy-rs 之后必须修登录 shell + reload drop-in，并写下
# marker 让下一次 auto 只在“部署 + 后处理都成功”时跳过。
# main sm 和 deploy-one 共用这一份实现，避免两条路径漂移。
def sm-postprocess [route: record, host: string, user: string]: nothing -> record {
    let checked_host = (validate-ssh-host $host)
    let checked_user = (validate-ssh-user $user)
    let target = $'($checked_user)@($checked_host)'
    let route_args = (ssh-route-args $route)

    let switch_script = (build-switch-script $checked_user (shell-path $checked_user))
    let ssh_opts = (['-o' 'ConnectTimeout=15'] ++ $route_args)
    let shell_result = (ssh-capture $target $switch_script --opts $ssh_opts)
    if $shell_result.exit_code != 0 {
        let output = if ($shell_result.stderr | is-empty) { $shell_result.stdout } else { $shell_result.stderr }
        return {ok: false, stage: 'shell', exit_code: $shell_result.exit_code, tail: ($output | lines | last 20 | str join (char newline))}
    }

    let reload_result = (ssh-capture $target $RELOAD_SCRIPT --opts $ssh_opts)
    if $reload_result.exit_code != 0 {
        let output = if ($reload_result.stderr | is-empty) { $reload_result.stdout } else { $reload_result.stderr }
        return {ok: false, stage: 'reload', exit_code: $reload_result.exit_code, tail: ($output | lines | last 20 | str join (char newline))}
    }

    # Marker == 远端实际激活的 system closure；下次 auto 用它判断后处理是否完成。
    let marker_script = 'sys=$(readlink -f /nix/var/nix/profiles/system 2>/dev/null || true); mkdir -p ~/.local/state/deploy && printf "%s" "$sys" > ~/.local/state/deploy/sm-postprocessed'
    let marker_result = (ssh-capture $target $marker_script --opts $ssh_opts)
    if $marker_result.exit_code != 0 {
        let output = if ($marker_result.stderr | is-empty) { $marker_result.stdout } else { $marker_result.stderr }
        return {ok: false, stage: 'marker', exit_code: $marker_result.exit_code, tail: ($output | lines | last 20 | str join (char newline))}
    }

    {ok: true, stage: 'done', exit_code: 0, tail: ''}
}

# Print node names, one per line, for gum / Taskfile vars.
def "main routes" [--track: string = 'nixos-darwin']: nothing -> string {
    let ctx = (get-deploy-context)
    route-names $ctx.routes $track | str join (char newline)
}

# Deploy one or more sm nodes, including the sm post-processing.
def "main sm" [
    --node: string = ''
    --nodes: string = ''
    --node-host: string = ''
    --node-user: string = ''
    --dry-run
]: nothing -> nothing {
    if ($node | is-not-empty) and ($nodes | is-not-empty) {
        fail 'use either --node or --nodes, not both'
    }

    let ctx = (get-deploy-context)
    let repo_root = $ctx.repo_root
    let routes = $ctx.routes
    let explicit = (
        if ($node | is-not-empty) {
            [$node]
        } else if ($nodes | is-not-empty) {
            split-nodes $nodes
        } else {
            []
        }
    )
    let selected = (
        if ($explicit | is-not-empty) {
            $explicit
        } else {
            select-nodes (route-names $routes sm) '选择 sm-vps 节点（可多选）'
        }
    )

    if ($selected | is-empty) {
        fail 'no sm node selected'
    }
    if (($node_host | is-not-empty) or ($node_user | is-not-empty)) and (($selected | length) != 1) {
        fail '--node-host/--node-user require exactly one sm node'
    }

    # Validate every selected node before running any deploy-rs command.
    for node in $selected {
        let route = (route-for $routes $node)
        if $route.kind != sm {
            fail $'($node) is not an sm node, kind=($route.kind); use deploy-rs directly: nix run .#deploy-rs'
        }
    }

    let targets = (
        $selected | each {|node|
            let route = (route-for $routes $node)
            {
                node: $node
                host: (validate-ssh-host (if ($node_host | is-not-empty) { $node_host } else { $route.host }))
                user: (validate-ssh-user (if ($node_user | is-not-empty) { $node_user } else { $route.sshUser }))
                route: $route
            }
        }
    )

    for target in $targets {
        let args = (sm-deploy-args $target.node)
        let shell = (shell-path $target.user)
        let switch_script = (build-switch-script $target.user $shell)

        print $'==> deploy-rs .#($target.node) [sm + HM]'

        if $dry_run {
            print $'  would run: nix ($args | str join " ")'
            print $'  would run: ssh ($target.user)@($target.host) script=($switch_script)'
            print $'  would run: ssh ($target.user)@($target.host) script=($RELOAD_SCRIPT)'
            print $'  would run: ssh ($target.user)@($target.host) marker write'
            continue
        }

        try {
            run-checked (['nix'] ++ $args) --cwd $repo_root | ignore
        } catch {|err|
            fail $'deploy-rs failed for ($target.node): ($err.msg)'
        }

        let post = (sm-postprocess $target.route $target.host $target.user)
        if not $post.ok {
            fail $'sm ($post.stage) failed for ($target.node): ($post.tail)'
        }
    }
}

# Apply Home Manager on selected hm nodes, or all hm nodes when --nodes is empty.
def "main hm" [
    --nodes: string = ''
    --inventory: string = ''
    --tags: string = ''
    --playbook: string = ''
    --extra-args: string = ''
    --interactive
    --dry-run
]: nothing -> nothing {
    if (which ansible-playbook | is-empty) {
        require-command 'ansible-playbook' --hint 'enable home/base/devops/tf.nix ansible' | ignore
    }

    let ctx = (get-deploy-context)
    let repo_root = $ctx.repo_root
    let routes = $ctx.routes
    let hm_nodes = (route-names $routes hm)
    let explicit = (split-nodes $nodes)
    let selected = (
        if ($explicit | is-not-empty) {
            $explicit
        } else if $interactive {
            select-nodes $hm_nodes '选择 hm 节点（可多选）'
        } else {
            $hm_nodes
        }
    )

    if $interactive and ($explicit | is-empty) and ($selected | is-empty) {
        fail 'no hm node selected'
    }

    let missing = ($selected | where {|node| $node not-in $hm_nodes})
    if ($missing | is-not-empty) {
        fail $'not ansible-hm nodes: ($missing | str join ", ")'
    }

    let generated = ($inventory | is-empty)
    let inv = if $generated {
        let path = (^mktemp | str trim)
        let content = (inventory-content ...(build-inventory $routes))
        try {
            $content | save --force --raw $path
        } catch {|err|
            fail $'failed to write inventory ($path): ($err.msg)'
        }
        print '==> generated inventory:'
        print $content
        $path
    } else {
        if not ($inventory | path exists) {
            fail $'inventory not found: ($inventory)'
        }
        $inventory
    }

    let playbook_rel = if ($playbook | is-empty) {
        'hosts/_base/hm/ansible/bootstrap.yml'
    } else {
        $playbook
    }
    let playbook_path = (resolve-repo-output $repo_root $playbook_rel)
    let limit_args = if ($selected | is-empty) { [] } else { ['--limit' ($selected | str join ',')] }
    let tag_args = if ($tags | is-empty) { [] } else { ['--tags' $tags] }
    let extra_args = (split-space $extra_args)
    let args = [
        '-i'
        $inv
        $playbook_path
        ...$limit_args
        ...$tag_args
        ...$extra_args
    ]

    if $dry_run {
        print-command (['ansible-playbook'] ++ $args)
        remove-temp $generated $inv
        return
    }

    try {
        run-checked (['ansible-playbook'] ++ $args) --cwd $repo_root | ignore
    } catch {|err|
        remove-temp $generated $inv
        fail $'ansible-playbook failed: ($err.msg)'
    }

    remove-temp $generated $inv
}

def main []: nothing -> nothing {
    print -e 'Usage: deploy.nu <routes|sm|hm> [flags]'
    exit 2
}
