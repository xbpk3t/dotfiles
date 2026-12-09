use std/assert
use ./core.nu [fail]
use ./path.nu [
    assert-dir
    assert-file
    assert-under
    ensure-dir
    find-repo-root
    glob-files
    with-temp-dir
]

assert ((find-repo-root) | path exists)

with-temp-dir {|dir|
    assert equal (assert-dir $dir) ($dir | path expand)

    let nested = ($dir | path join 'a' 'b')
    ensure-dir $nested
    assert equal (($nested | path type)) 'dir'

    let file = ($dir | path join 'a' 'f.txt')
    try {
        'x' | save $file
    } catch {|err|
        fail $'failed to write test file: ($err.msg)'
    }
    assert equal (assert-file $file) ($file | path expand)

    let inside = (assert-under $dir $file)
    assert equal ($inside | path type) 'file'

    let err = (try {
        assert-under $dir '/tmp/definitely-outside-nu-lib'
    } catch {|e| $e })
    assert ($err.msg | str contains 'escapes base')

    let matches = (glob-files $dir '*.txt')
    assert equal ($matches | length) 1
}
print 'path-test: ok'
