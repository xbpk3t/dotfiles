use std/assert
use ./exec.nu [run-capture run-checked run-or-plan]
use ./core.nu [fail]
use ./path.nu [with-temp-dir]

let failed = (run-capture ['sh' '-c' 'printf out; printf err >&2; exit 3'])
assert equal $failed.exit_code 3
assert equal $failed.stdout 'out'
assert equal $failed.stderr 'err'

let ok = (run-checked ['sh' '-c' 'printf ok'])
assert equal $ok.stdout 'ok'

let err = (try {
    run-checked ['sh' '-c' 'printf bad >&2; exit 2']
} catch {|e| $e })
assert ($err.msg | str contains 'command failed')

with-temp-dir {|dir|
    let marker = ($dir | path join 'marker')
    let planned = (run-or-plan true ['sh' '-c' $'printf no > ($marker)'])
    assert $planned.planned
    assert (not ($marker | path exists))

    run-or-plan false ['sh' '-c' $'printf yes > ($marker)'] | ignore
    let written = (try { open --raw $marker } catch {|err| fail $'failed to read marker: ($err.msg)' })
    assert equal $written 'yes'
}
print 'exec-test: ok'
