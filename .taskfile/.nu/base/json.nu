use ./core.nu [fail]

# Read and parse a JSON file.
export def read-json [path: path]: nothing -> any {
    try {
        open --raw $path | from json
    } catch {|err|
        fail $'failed to read JSON ($path): ($err.msg)'
    }
}

# Write a value as formatted JSON.
export def write-json [value: any, path: path, --indent: int = 2]: nothing -> nothing {
    try {
        $value | to json --indent $indent | save --force $path
    } catch {|err|
        fail $'failed to write JSON ($path): ($err.msg)'
    }
}
