#!/usr/bin/env nu

# Cloudflare inventory — pull live state from Cloudflare API as a read-only snapshot.
# Usage: nu cloudflare-inventory.nu [date_stamp] [--dry-run]

use ../../.taskfile/.nu/mod.nu [
    assert-under
    fail
    find-repo-root
    print-plan
    read-json
    write-json
]

def cf-token []: nothing -> string {
    let token = ($env.CLOUDFLARE_API_TOKEN? | default '')
    if ($token | is-empty) {
        fail 'CLOUDFLARE_API_TOKEN is required'
    }
    $token
}

# HTTP GET with Cloudflare auth headers
def api-get [path: string]: nothing -> record {
    try {
        http get $"https://api.cloudflare.com/client/v4/($path)" -H {
            Authorization: $"Bearer (cf-token)",
            "Content-Type": "application/json"
        }
    } catch {|err|
        fail $"Cloudflare API ($path) failed: ($err.msg)"
    }
}

# Fetch a single API resource and save it under raw_dir.
def fetch-single [name: string, path: string, raw_dir: string]: nothing -> nothing {
    let response = (api-get $path)
    write-json $response $"($raw_dir)/($name).json"
}

# Fetch a paginated API resource, merge all pages, and save it under raw_dir.
def fetch-paginated [
    name: string
    path: string
    raw_dir: string
    per_page: int = 100
]: nothing -> nothing {
    let separator = if ($path | str contains '?') { '&' } else { '?' }

    let pages = generate {|page_num|
        let url = $"($path)($separator)page=($page_num)&per_page=($per_page)"
        let response = (api-get $url)
        let total_pages = ($response | get --optional result_info.total_pages | default 1 | into int)
        if $page_num >= $total_pages {
            {out: $response}
        } else {
            {out: $response, next: ($page_num + 1)}
        }
    } 1

    let merged = if ($pages | length) == 1 {
        $pages | first
    } else {
        let first = ($pages | first)
        let all_results = ($pages | each {|page| $page | get --optional result | default [] } | flatten)
        let last_info = ($pages | last | get --optional result_info | default ($first | get --optional result_info | default null))
        {
            ...$first,
            result: $all_results,
            result_info: $last_info
        }
    }

    write-json $merged $"($raw_dir)/($name).json"
}

# Build a resource summary entry for the summary JSON.
def build-resource-entry [key: string, scope: string, data: record, name_fn: closure]: nothing -> record {
    let result = ($data | get --optional result)
    let is_list = (($result | describe) =~ 'list')
    let ok = ($data.success? == true)

    {
        key: $key,
        scope: $scope,
        count: (if $ok and $is_list { $result | length } else { 0 }),
        names: (if $ok and $is_list { $result | each $name_fn | sort | uniq } else { [] })
    }
}

# Orchestrate all fetching and summary generation.
def run-inventory [date_stamp: path, --dry-run]: nothing -> nothing {
    if not ($date_stamp =~ '^\d{4}-\d{2}-\d{2}$') {
        fail $'date_stamp must be YYYY-MM-DD, got: ($date_stamp)'
    }

    let repo_root = (find-repo-root)
    let infra_dir = ($repo_root | path join 'infra')
    let out_dir = ($infra_dir | path join '.inventory' $date_stamp 'cloudflare')
    let raw_dir = ($out_dir | path join 'raw')
    assert-under $infra_dir $out_dir | ignore

    let cf_account = ($env.CLOUDFLARE_ACCOUNT_ID? | default '')
    let cf_zone = ($env.CLOUDFLARE_ZONE_ID? | default '')

    if ($cf_account | is-empty) {
        fail 'CLOUDFLARE_ACCOUNT_ID is required'
    }
    if ($cf_zone | is-empty) {
        fail 'CLOUDFLARE_ZONE_ID is required'
    }

    let single_resources = [
        {name: 'token_verify', path: $"accounts/($cf_account)/tokens/verify"}
        {name: 'account', path: $"accounts/($cf_account)"}
        {name: 'zone', path: $"zones/($cf_zone)"}
        {name: 'r2_buckets', path: $"accounts/($cf_account)/r2/buckets"}
        {name: 'workers_scripts', path: $"accounts/($cf_account)/workers/scripts"}
        {name: 'workers_subdomain', path: $"accounts/($cf_account)/workers/subdomain"}
    ]

    let paginated_resources = [
        {name: 'dns_records', path: $"zones/($cf_zone)/dns_records", per_page: 100}
        {name: 'email_routing_rules', path: $"zones/($cf_zone)/email/routing/rules", per_page: 100}
        {name: 'pages_projects', path: $"accounts/($cf_account)/pages/projects", per_page: 10}
        {name: 'd1_databases', path: $"accounts/($cf_account)/d1/database", per_page: 100}
        {name: 'kv_namespaces', path: $"accounts/($cf_account)/storage/kv/namespaces", per_page: 100}
    ]

    if $dry_run {
        let token_state = if (($env.CLOUDFLARE_API_TOKEN? | default '') | is-empty) { 'missing' } else { 'set' }
        let requests = (
            ($single_resources | each {|resource| $'http get https://api.cloudflare.com/client/v4/($resource.path)' })
            ++ ($paginated_resources | each {|resource| $'paginated: http get https://api.cloudflare.com/client/v4/($resource.path)' })
        )
        let writes = [
            $'write ($raw_dir)/*.json'
            $'write ($out_dir)/summary.json'
            $'write ($out_dir)/README.md'
        ]
        print-plan 'cloudflare-inventory' {
            out_dir: $out_dir
            raw_dir: $raw_dir
            account: $cf_account
            zone: $cf_zone
            token: $token_state
        } --commands ($requests ++ $writes)
        return
    }

    try {
        mkdir $raw_dir
    } catch {|err|
        fail $"failed to create ($raw_dir): ($err.msg)"
    }

    print $"Fetching Cloudflare inventory into: ($out_dir)"

    for resource in $single_resources {
        fetch-single $resource.name $resource.path $raw_dir
    }
    for resource in $paginated_resources {
        fetch-paginated $resource.name $resource.path $raw_dir $resource.per_page
    }

    # Read all raw data for summary construction.
    let token = (read-json $"($raw_dir)/token_verify.json")
    let account = (read-json $"($raw_dir)/account.json")
    let zone = (read-json $"($raw_dir)/zone.json")
    let dns = (read-json $"($raw_dir)/dns_records.json")
    let email = (read-json $"($raw_dir)/email_routing_rules.json")
    let pages = (read-json $"($raw_dir)/pages_projects.json")
    let d1 = (read-json $"($raw_dir)/d1_databases.json")
    let kv = (read-json $"($raw_dir)/kv_namespaces.json")
    let r2 = (read-json $"($raw_dir)/r2_buckets.json")
    let workers = (read-json $"($raw_dir)/workers_scripts.json")
    let workers_subdomain = (read-json $"($raw_dir)/workers_subdomain.json")

    let r2_result = ($r2 | get --optional result.buckets)
    let r2_ok = ($r2.success? == true) and (($r2_result | describe) =~ 'list')

    let ws_result = ($workers_subdomain | get --optional result)
    let ws_ok = ($workers_subdomain.success? == true)
    let ws_sub = if $ws_ok { $ws_result | get --optional subdomain | default '' | into string } else { '' }

    let summary = {
        generated_at: (date now | format date '%Y-%m-%dT%H:%M:%SZ'),
        token: {
            id: ($token.result.id),
            status: ($token.result.status)
        },
        account: {
            id: ($account.result.id),
            name: ($account.result.name)
        },
        zone: {
            id: ($zone.result.id),
            name: ($zone.result.name),
            status: ($zone.result.status),
            type: ($zone.result.type)
        },
        resources: [
            (build-resource-entry 'dns_records' 'zone' $dns {|r| $r.name})
            (build-resource-entry 'email_routing_rules' 'zone' $email {|r|
                $r | get --optional name | default ($r | get --optional tag | default ($r | get --optional id | default ''))
            })
            (build-resource-entry 'pages_projects' 'account' $pages {|r| $r.name})
            (build-resource-entry 'd1_databases' 'account' $d1 {|r| $r.name})
            (build-resource-entry 'kv_namespaces' 'account' $kv {|r|
                $r | get --optional title | default ($r | get --optional name | default ($r | get --optional id | default ''))
            })
            {
                key: 'r2_buckets',
                scope: 'account',
                count: (if $r2_ok { $r2_result | length } else { 0 }),
                names: (if $r2_ok { $r2_result | each {|bucket| $bucket.name} | sort } else { [] })
            }
            (build-resource-entry 'workers_scripts' 'account' $workers {|r|
                $r | get --optional id | default ($r | get --optional tag | default ($r | get --optional name | default ''))
            })
            {
                key: 'workers_subdomain',
                scope: 'account',
                count: (if $ws_ok { 1 } else { 0 }),
                names: (if $ws_sub != '' { [$ws_sub] } else { [] })
            }
        ]
    }

    write-json $summary $"($out_dir)/summary.json"

    let resource_lines = ($summary.resources | each {|resource| $"- ($resource.key): ($resource.count)"} | str join "\n")

    let readme = $"# Cloudflare Inventory

- generated_at: ($summary.generated_at)
- account: ($summary.account.name) \(($cf_account)\)
- zone: ($summary.zone.name) \(($cf_zone)\)
- token_status: ($summary.token.status)

## Resource Summary

($resource_lines)

## Notes

- 这是 Cloudflare API 的只读快照，不代表这些资源已经被 Terraform/OpenTofu 纳管。
- 这些 raw JSON 用来做 inventory、ownership decision、import planning。
- 正式纳管前，先确认每一类资源的 state 边界，再决定是否生成 HCL/import blocks。
"

    try {
        $readme | save --force $"($out_dir)/README.md"
    } catch {|err|
        fail $"failed to write ($out_dir)/README.md: ($err.msg)"
    }

    print $"Cloudflare inventory written to: ($out_dir)"
}

# CLI entry point
def main [date_stamp?: string, --dry-run]: nothing -> nothing {
    let stamp = if ($date_stamp | is-empty) {
        date now | format date '%F'
    } else {
        $date_stamp
    }

    run-inventory $stamp --dry-run=$dry_run
}
