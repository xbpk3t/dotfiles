use ./core.nu [fail]
use ./shell.nu [shjoin]

# Run an external command and capture stdout, stderr and exit code.
export def run-capture [
    argv: list<string>
    --cwd: path
    --extra-env: record = {}
    --stdin: string
]: nothing -> record {
    let result = (try {
        if $cwd != null { cd $cwd }
        if $stdin != null {
            $stdin | with-env $extra_env { run-external ...$argv } | complete
        } else {
            with-env $extra_env { run-external ...$argv } | complete
        }
    } catch {|err|
        fail $'failed to run command: ($err.msg)'
    })

    {
        exit_code: $result.exit_code
        stdout: $result.stdout
        stderr: $result.stderr
    }
}

# Run an external command and fail on a non-zero exit code.
export def run-checked [
    argv: list<string>
    --cwd: path
    --extra-env: record = {}
    --stdin: string
    --display: string
]: nothing -> record {
    let result = (run-capture $argv --cwd $cwd --extra-env $extra_env --stdin $stdin)
    if $result.exit_code != 0 {
        let detail = (
            [
                ($result.stderr | str trim)
                ($result.stdout | str trim)
            ]
            | where {|text| $text | is-not-empty }
            | str join (char newline)
        )
        let shown = if ($display | is-empty) { shjoin $argv } else { $display }
        if ($detail | is-empty) {
            fail $'command failed: ($shown)'
        } else {
            fail ($'command failed: ($shown)' + (char newline) + $detail)
        }
    }
    $result
}

# Print a command line that would be executed in a dry run.
export def print-command [
    argv: list<string>
    --display: string
]: nothing -> nothing {
    let shown = if ($display | is-empty) { shjoin $argv } else { $display }
    print $'would run: ($shown)'
}

# Print a structured dry-run block.
export def print-plan [
    action: string
    fields: record = {}
    --commands: list<string> = []
    --cleanup: list<string> = []
]: nothing -> nothing {
    print '--- dry-run ---'
    print $'  action: ($action)'
    for item in ($fields | transpose key value) {
        print $'  ($item.key): ($item.value)'
    }
    for command in $commands {
        print $'  would run: ($command)'
    }
    for command in $cleanup {
        print $'  would clean: ($command)'
    }
}

# Run one command, or print it when dry_run is true.
export def run-or-plan [
    dry_run: bool
    argv: list<string>
    --cwd: path
    --extra-env: record = {}
    --stdin: string
    --display: string
]: nothing -> record {
    let shown = if ($display | is-empty) { shjoin $argv } else { $display }
    if $dry_run {
        print $'would run: ($shown)'
        return {
            exit_code: 0
            stdout: ''
            stderr: ''
            planned: true
        }
    }
    run-checked $argv --cwd $cwd --extra-env $extra_env --stdin $stdin --display $shown
}
