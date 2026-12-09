# Common error and logging helpers.

# Fail with a structured error that preserves the caller's span.
export def fail [
    msg: string
    --hint: string
]: nothing -> nothing {
    let err = {
        msg: $msg
        label: {
            text: $msg
            span: (metadata $msg).span
        }
    }

    if ($hint | is-empty) {
        error make $err
    } else {
        error make ($err | insert help $hint)
    }
}

# Timestamped informational line to stdout.
export def log-line [msg: string]: nothing -> nothing {
    let ts = (date now | format date '%Y-%m-%d %H:%M:%S')
    print $'[($ts)] ($msg)'
}

# Timestamped warning to stderr.
export def warn [msg: string]: nothing -> nothing {
    let ts = (date now | format date '%Y-%m-%d %H:%M:%S')
    print -e $'[($ts)] WARN: ($msg)'
}
