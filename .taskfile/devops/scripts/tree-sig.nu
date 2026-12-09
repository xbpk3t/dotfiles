#!/usr/bin/env nu

use ../../.nu/mod.nu [assert-dir assert-under fail print-plan split-csv]

const default_exclude_dirs = '.git,.idea,.cache'

# 解析 exclude 目录列表。约定使用逗号分隔。
def parse-exclude-dirs [exclude_dirs_csv: string]: nothing -> list<string> {
    split-csv $exclude_dirs_csv
}

# 构造 glob exclude patterns。同时排除目录本身与其子树。
def build-exclude-patterns [...exclude_dirs: string]: nothing -> list<string> {
    $exclude_dirs
    | each {|dir|
        [
            $'**/($dir)'
            $'**/($dir)/**'
        ]
    }
    | flatten
}

# 列出参与签名的文件。统一返回 absolute path。
def list-tree-files [folder_abs: path, exclude_dirs_csv: string]: nothing -> list<string> {
    let exclude_dirs = (parse-exclude-dirs $exclude_dirs_csv)
    let exclude_patterns = (build-exclude-patterns ...$exclude_dirs)

    glob $'($folder_abs)/**/*' --no-dir --exclude $exclude_patterns
    | sort
}

# 解析 stamp 的最终落盘路径。
# 纯文件名落到 folder 父目录的 .task/；显式路径默认必须留在 folder 父目录内，
# 需要写到别处时显式加 --allow-outside。
def resolve-stamp-path [
    folder_abs: path
    stamp: path
    --allow-outside
]: nothing -> string {
    let looks_like_path = (
        ($stamp | str starts-with '/')
        or ($stamp | str starts-with '~')
        or ($stamp | str contains '/')
    )

    if $looks_like_path {
        let resolved = ($stamp | path expand)
        if not $allow_outside {
            let base = ($folder_abs | path dirname)
            let relative = (try {
                $resolved | path relative-to $base
            } catch {
                null
            })
            if $relative == null {
                fail $'stamp path escapes folder parent: ($resolved); use --allow-outside to permit it'
            }
        }
        $resolved
    } else {
        let stamp_dir = (($folder_abs | path dirname) | path join '.task')
        $stamp_dir | path join $stamp
    }
}

# 计算目录树 signature。聚合内容包含 file content hash 与 relative path。
def compute-tree-signature [folder_abs: path, exclude_dirs_csv: string]: nothing -> string {
    let sig_lines = (
        list-tree-files $folder_abs $exclude_dirs_csv
        | each {|file_path|
            let relative_path = ($file_path | path relative-to $folder_abs)
            let content_hash = (
                try {
                    open --raw $file_path | hash sha256
                } catch {|err|
                    fail $'failed to read ($file_path): ($err.msg)'
                }
            )
            $'($content_hash)  ($relative_path)'
        }
    )

    $sig_lines
    | append ''
    | str join (char newline)
    | hash sha256
}

def check-tree-signature [
    --folder (-f): string = ''
    --stamp (-s): string = ''
    --exclude-dirs (-e): string = $default_exclude_dirs
    --allow-outside
]: nothing -> bool {
    if ($folder | is-empty) or ($stamp | is-empty) {
        fail '--folder and --stamp are required'
    }

    let folder_abs = (assert-dir $folder --label '--folder')
    let stamp_abs = (resolve-stamp-path $folder_abs $stamp --allow-outside=$allow_outside)
    if not ($stamp_abs | path exists) {
        return false
    }

    let current_signature = (compute-tree-signature $folder_abs $exclude_dirs)
    let expected_signature = (
        try {
            open --raw $stamp_abs | str trim
        } catch {|err|
            fail $'failed to read stamp ($stamp_abs): ($err.msg)'
        }
    )

    $current_signature == $expected_signature
}

def write-tree-signature [
    --folder (-f): string = ''
    --stamp (-s): string = ''
    --exclude-dirs (-e): string = $default_exclude_dirs
    --dry-run
    --allow-outside
]: nothing -> nothing {
    if ($folder | is-empty) or ($stamp | is-empty) {
        fail '--folder and --stamp are required'
    }

    let folder_abs = (assert-dir $folder --label '--folder')
    let stamp_abs = (resolve-stamp-path $folder_abs $stamp --allow-outside=$allow_outside)
    let stamp_dir = ($stamp_abs | path dirname)
    let current_signature = (compute-tree-signature $folder_abs $exclude_dirs)

    if $dry_run {
        print-plan 'write-tree-signature' {
            stamp: ($stamp_abs | into string)
            signature: $current_signature
            write: ($stamp_abs | into string)
        } --commands [$'mkdir -p ($stamp_dir)']
        return
    }

    try {
        mkdir $stamp_dir
        $current_signature | save --force --raw $stamp_abs
    } catch {|err|
        fail $'failed to write stamp ($stamp_abs): ($err.msg)'
    }
}

def "main check" [
    --folder (-f): string = ''
    --stamp (-s): string = ''
    --exclude-dirs (-e): string = $default_exclude_dirs
    --allow-outside
]: nothing -> nothing {
    if not (check-tree-signature --folder $folder --stamp $stamp --exclude-dirs $exclude_dirs --allow-outside=$allow_outside) {
        exit 1
    }
}

def "main write" [
    --folder (-f): string = ''
    --stamp (-s): string = ''
    --exclude-dirs (-e): string = $default_exclude_dirs
    --dry-run
    --allow-outside
]: nothing -> nothing {
    write-tree-signature --folder $folder --stamp $stamp --exclude-dirs $exclude_dirs --dry-run=$dry_run --allow-outside=$allow_outside
}

def main []: nothing -> nothing {
    print -e 'Usage: tree-sig.nu <check|write> --folder <dir> --stamp <name>'
    exit 2
}
