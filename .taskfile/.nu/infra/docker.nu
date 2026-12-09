use ../base/core.nu [fail warn]
use ../base/exec.nu [run-capture run-checked]

# List running container names.
export def docker-ps-names []: nothing -> list<string> {
    let result = (run-checked ['docker' 'ps' '--format' '{{.Names}}'])
    $result.stdout
    | lines
    | each {|line| $line | str trim }
    | where {|line| $line | is-not-empty }
}

# Find a running container by name prefix and optional substring.
export def find-container [prefix: string, --contains: string = '']: nothing -> string {
    let names = (docker-ps-names)
    let matched = ($names | where {|name|
        ($name | str starts-with $prefix)
        and (($contains | is-empty) or ($name | str contains $contains))
    })

    if ($matched | is-empty) {
        let suffix = if ($contains | is-empty) { '' } else { $' and contains ($contains)' }
        fail $'no running container starts with ($prefix)($suffix)'
    }
    if ($matched | length) > 1 {
        warn $'multiple containers match; using ($matched | first): ($matched | str join ", ")'
    }
    $matched | first
}

# Build the common `docker compose` argument prefix.
export def docker-compose-args [stack: record, env_file: string]: nothing -> list<string> {
    let env_args = if ($env_file | is-empty) { [] } else { ['--env-file' $env_file] }
    ['compose'] | append $env_args | append ['--project-directory' $stack.dir '-f' $stack.file]
}

# Run a docker compose subcommand and capture exit code + output.
export def docker-compose-run [stack: record, env_file: string, args: list<string>]: nothing -> record {
    let base = (docker-compose-args $stack $env_file)
    run-capture (['docker'] | append $base | append $args)
}
