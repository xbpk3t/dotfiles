use ../base/core.nu [fail]
use ../base/exec.nu [run-capture]

# Build SSH options from a deploy route record.
export def ssh-opts [route: record]: nothing -> list<string> {
    let opts = ($route | get -o sshOpts | default null)
    if $opts != null {
        $opts
    } else {
        let port = ($route | get -o port | default null)
        if $port == null { [] } else { ['-p' ($port | into string)] }
    }
}

# Run a remote command and capture its output.
export def ssh-capture [
    target: string
    script: string
    --opts: list<string> = []
    --batch = true
]: nothing -> record {
    let base = if $batch { ['-o' 'BatchMode=yes'] } else { [] }
    run-capture (['ssh'] | append $base | append $opts | append [$target $script])
}

# Run a remote command with the terminal attached (for password prompts).
export def ssh-exec [
    target: string
    script: string
    --opts: list<string> = []
]: nothing -> nothing {
    try {
        ^ssh ...$opts $target $script
    } catch {|err|
        fail $'ssh failed for ($target): ($err.msg)'
    }
}
