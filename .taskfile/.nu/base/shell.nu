use ./core.nu [fail]

# Shell-quote one value for display or shell fragments.
export def shquote [value: string]: nothing -> string {
    let result = (^bash -c 'printf %q "$1"' _ $value | complete)
    if $result.exit_code != 0 {
        fail $'failed to shell-quote value: ($result.stderr | str trim)'
    }
    $result.stdout | str replace --regex '\r?\n$' ''
}

# Join argv into a display-only shell command line.
export def shjoin [argv: list<string>]: nothing -> string {
    $argv | each {|arg| shquote $arg } | str join ' '
}
