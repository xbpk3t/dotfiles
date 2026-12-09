use ./core.nu [fail]

# Resolve a required external command, or fail with an actionable error.
export def require-command [name: string, --hint: string]: nothing -> string {
    let found = (which $name | get -o path | default [])
    if ($found | is-empty) {
        fail $'command not found in PATH: ($name)' --hint $hint
    }
    $found | first
}

# List commands that are not currently on PATH.
export def missing-commands [names: list<string>]: nothing -> list<string> {
    $names | where {|name| (which $name | is-empty) }
}

# Fail if any of the named commands are missing.
export def require-commands [names: list<string>]: nothing -> nothing {
    let missing = (missing-commands $names)
    if ($missing | is-not-empty) {
        fail $'missing required commands: ($missing | str join ", ")'
    }
}
