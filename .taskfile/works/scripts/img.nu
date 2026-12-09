#!/usr/bin/env nu

use ../../.nu/mod.nu [assert-dir fail glob-files print-plan run-checked shjoin]

const DEFAULT_WEBP_QUALITY = 85

# 校验 root 目录，并拒绝直接操作根目录。
def normalize-root [root: string]: nothing -> string {
    let root_abs = (assert-dir $root --label '--root')

    if $root_abs == '/' {
        fail 'refusing to operate on /; pass a narrower --root'
    }

    $root_abs
}

# 校验 WebP quality。
def validate-quality [quality: int]: nothing -> int {
    if $quality < 0 or $quality > 100 {
        fail $'quality must be between 0 and 100, got ($quality)'
    }
    $quality
}

# 收集文件列表。
def collect-files [root_abs: path, ...patterns: string]: nothing -> list<string> {
    glob-files $root_abs ...$patterns
}

def build-output-path [file_path: string, target_ext: string]: nothing -> string {
    let parsed = ($file_path | path parse)
    # 输出文件名只基于 stem；同目录同名不同扩展名会竞争同一个输出，保持“已存在则 skip”。
    $parsed.parent | path join $'($parsed.stem).($target_ext)'
}

# 仅在目标文件存在时删除 source，避免命令成功但未产出文件时误删原文件。
def remove-source-if-needed [source_path: path, output_path: path, --keep-source]: nothing -> nothing {
    if (not $keep_source) and ($output_path | path exists) {
        try {
            rm $source_path
        } catch {|err|
            fail $'failed to remove source ($source_path): ($err.msg)'
        }
    }
}

def convert-jpg-to-png-file [file_path: string, keep_source: bool, dry_run: bool]: nothing -> nothing {
    let output_path = (build-output-path $file_path 'png')

    if ($output_path | path exists) {
        print $'skip: ($output_path)'
    } else {
        let cleanup = if $keep_source { [] } else { [ (shjoin ['rm' $file_path]) ] }
        if $dry_run {
            print-plan 'convert-jpg-to-png' {
                source: $file_path
                output: $output_path
            } --commands [(shjoin ['magick' $file_path $output_path])] --cleanup $cleanup
        } else {
            run-checked ['magick' $file_path $output_path]
            remove-source-if-needed $file_path $output_path --keep-source=$keep_source
            print $'ok: ($file_path) -> ($output_path)'
        }
    }
}

def convert-to-webp-file [
    file_path: string
    keep_source: bool
    dry_run: bool
    --quality (-q): int = $DEFAULT_WEBP_QUALITY
]: nothing -> nothing {
    let output_path = (build-output-path $file_path 'webp')

    if ($output_path | path exists) {
        print $'skip: ($output_path)'
    } else {
        let command = ['cwebp' '-q' ($quality | into string) $file_path '-o' $output_path]
        let cleanup = if $keep_source { [] } else { [ (shjoin ['rm' $file_path]) ] }
        if $dry_run {
            print-plan 'convert-to-webp' {
                source: $file_path
                output: $output_path
                quality: $quality
            } --commands [(shjoin $command)] --cleanup $cleanup
        } else {
            run-checked $command
            remove-source-if-needed $file_path $output_path --keep-source=$keep_source
            print $'ok: ($file_path) -> ($output_path)'
        }
    }
}

# 把目录树下的 jpg/jpeg 统一转成 png。
def "main jpg2png" [
    --root (-r): string = '.'
    --keep-source (-k)
    --dry-run
]: nothing -> nothing {
    let root_abs = (normalize-root $root)
    let files = (collect-files $root_abs '*.jpg' '*.JPG' '*.jpeg' '*.JPEG')

    if ($files | is-empty) {
        print $'No jpg/jpeg files found under ($root_abs)'
    } else {
        $files | each {|file_path|
            convert-jpg-to-png-file $file_path $keep_source $dry_run
        } | ignore
    }
}

# 把目录树下的 jpg/jpeg/png 统一转成 webp。
def "main webp" [
    --root (-r): string = '.'
    --quality (-q): int = $DEFAULT_WEBP_QUALITY
    --keep-source (-k)
    --dry-run
]: nothing -> nothing {
    let root_abs = (normalize-root $root)
    let checked_quality = (validate-quality $quality)
    let files = (
        collect-files $root_abs '*.jpg' '*.JPG' '*.jpeg' '*.JPEG' '*.png' '*.PNG'
    )

    if ($files | is-empty) {
        print $'No jpg/jpeg/png files found under ($root_abs)'
    } else {
        $files | each {|file_path|
            convert-to-webp-file $file_path $keep_source $dry_run --quality=$checked_quality
        } | ignore
    }
}

def main []: nothing -> nothing {
    print 'Usage: img.nu <jpg2png|webp> [--root <dir>] [--quality <0-100>] [--keep-source] [--dry-run]'
}
