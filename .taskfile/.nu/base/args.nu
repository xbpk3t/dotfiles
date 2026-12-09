# Split a comma-separated value into trimmed, non-empty items.
export def split-csv [raw: string]: nothing -> list<string> {
    $raw
    | split row ','
    | each {|item| $item | str trim }
    | where {|item| $item | is-not-empty }
}

# Split a whitespace-separated value into non-empty items.
export def split-space [raw: string]: nothing -> list<string> {
    $raw
    | split row --regex '\s+'
    | each {|item| $item | str trim }
    | where {|item| $item | is-not-empty }
}

# Interpret common truthy environment variable values.
export def env-bool [name: string]: nothing -> bool {
    let value = ($env | get -o $name | default '' | into string | str lowercase)
    $value in ['1' 'true' 'yes' 'on']
}
