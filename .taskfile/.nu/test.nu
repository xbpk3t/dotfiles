#!/usr/bin/env nu

# Run all Go-style `*-test.nu` files next to the library modules.
def main []: nothing -> nothing {
    let root = ($env.FILE_PWD | path expand)
    let tests = (glob ($root | path join '**' '*-test.nu') | sort)

    if ($tests | is-empty) {
        print 'no test files found'
        return
    }

    mut failed = []
    for test in $tests {
        print $'== ($test)'
        let result = (^nu $test | complete)
        if $result.exit_code != 0 {
            print -e ($result.stdout | str trim)
            print -e ($result.stderr | str trim)
            $failed ++= [$test]
        }
    }

    if ($failed | is-not-empty) {
        error make {msg: $'test files failed: ($failed | str join ", ")'}
    }
    print $'($tests | length) test files passed'
}
