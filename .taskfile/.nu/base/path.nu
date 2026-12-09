use ./core.nu [fail]

def walk-up-for-git [start: path]: nothing -> path {
    mut dir = ($start | path expand)
    loop {
        if (($dir | path join '.git') | path exists) {
            return $dir
        }
        let parent = ($dir | path dirname)
        if $parent == $dir {
            error make {msg: $'no .git above ($start)'}
        }
        $dir = $parent
    }
    $dir
}

# Find the repository root by walking up from the caller's script directory.
export def find-repo-root [start?: path]: nothing -> path {
    let explicit = ($start | default null)
    let candidates = if $explicit != null {
        [$explicit]
    } else {
        [
            ($env.FILE_PWD? | default null)
            ($env.PWD | default null)
        ] | compact | uniq
    }

    mut found: any = null
    for candidate in $candidates {
        if $found == null {
            try {
                $found = (walk-up-for-git $candidate)
            } catch { }
        }
    }

    if $found == null {
        fail $'no repository root containing .git found; checked: ($candidates | str join ", ")'
    }
    $found
}

# Resolve a path and require that it is an existing directory.
export def assert-dir [target: path, --label: string = 'path']: nothing -> path {
    let resolved = ($target | path expand)
    if not ($resolved | path exists) {
        fail $'($label) does not exist: ($resolved)'
    }
    if (($resolved | path type) != 'dir') {
        fail $'($label) is not a directory: ($resolved)'
    }
    $resolved
}

# Resolve a path and require that it is an existing file.
export def assert-file [target: path, --label: string = 'path']: nothing -> path {
    let resolved = ($target | path expand)
    if not ($resolved | path exists) {
        fail $'($label) does not exist: ($resolved)'
    }
    if (($resolved | path type) != 'file') {
        fail $'($label) is not a file: ($resolved)'
    }
    $resolved
}

# Resolve a path and require that it stays under a base directory.
export def assert-under [base: path, candidate: path]: nothing -> path {
    let base_abs = ($base | path expand)
    let candidate_abs = ($candidate | path expand)
    let relative = (try {
        $candidate_abs | path relative-to $base_abs
    } catch {
        null
    })
    if $relative == null {
        fail $'path escapes base: ($candidate_abs); base=($base_abs)'
    }
    $candidate_abs
}

# Create a directory and all parents, returning the resolved path.
export def ensure-dir [target: path]: nothing -> path {
    let resolved = ($target | path expand)
    try {
        mkdir $resolved
    } catch {|err|
        fail $'failed to create directory ($resolved): ($err.msg)'
    }
    $resolved
}

# Create a unique temporary directory, run a closure with it, then remove it.
export def with-temp-dir [closure: closure]: nothing -> any {
    let dir = (^mktemp -d | str trim)
    try {
        do $closure $dir
    } finally {
        try { rm -rf $dir } catch { }
    }
}

# Collect files under a root using one or more glob patterns.
export def glob-files [root: path, ...patterns: string]: nothing -> list<string> {
    $patterns
    | each {|pattern| glob ($root | path join '**' $pattern) --no-dir }
    | flatten
    | uniq
    | sort
}
