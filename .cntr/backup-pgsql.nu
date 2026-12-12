#!/usr/bin/env nu

# Backup/restore a project's PostgreSQL database to/from R2 via streaming pg_dump.
# Auto-derives container, DB name, user, and R2 path from the project name.
#
# Usage:
#   nu backup-pgsql.nu <project>                       # backup (backward compat)
#   nu backup-pgsql.nu <project> --dry-run
#   nu backup-pgsql.nu backup <project> [--flags]      # backup (explicit)
#   nu backup-pgsql.nu restore <project> [--flags]     # restore
#
# Design notes:
# - Subcommand dispatch is parser-level: nushell routes `nu script.nu backup ...`
#   to `def "main backup"` automatically. `def main` only receives calls where
#   the first arg doesn't match any subcommand — that's how backward compat works.
# - External commands use `^` prefix (`^docker`, `^rclone`) to prevent silent
#   breakage if nushell later adds a builtin with the same name.
# - `complete` captures the entire pipeline's exit_code + stdout + stderr as a
#   record, which is more reliable than `$env.LAST_EXIT_CODE`.
# - `error make` over `print -e` + `exit`: callers can inspect with `try`/`catch`.

use ../.taskfile/.nu/mod.nu [
    fail
    find-container
    print-plan
    run-capture
    warn
]

# ── Helpers ───────────────────────────────────────────────────────────

def validate-identifier [label: string, value: string]: nothing -> string {
    if ($value | is-empty) {
        fail $'($label) must not be empty'
    }
    if not ($value =~ '^[A-Za-z0-9][A-Za-z0-9_.-]*$') {
        fail $'($label) has unsupported characters: ($value)'
    }
    $value
}

def read-db-password []: nothing -> string {
    let val = ($env.DEFAULT_SK?)
    if ($val | is-empty) {
        fail 'DEFAULT_SK not set in environment'
    }
    $val
}

# Aggregate all derived project configuration into a single record.
def get-project-config [
    project: string,
    --container: string,
    --db-name: string,
    --db-user: string,
    --bucket: string,
]: nothing -> record {
    if ($project | is-empty) or ($project in ['.' '..']) or (not ($project =~ '^[A-Za-z0-9][A-Za-z0-9_.-]*$')) {
        fail $'invalid project name: "($project)"'
    }

    let env_file = $'.cntr/($project)/.env'
    let container_name = if ($container | is-empty) {
        find-container $project --contains 'postgres'
    } else {
        validate-identifier '--container' $container
    }
    let db_name = if ($db_name | is-empty) { $project } else { validate-identifier '--db-name' $db_name }
    let db_user = if ($db_user | is-empty) { $project } else { validate-identifier '--db-user' $db_user }

    {
        project: $project
        env_file: $env_file
        container: $container_name
        db_name: $db_name
        db_user: $db_user
        bucket: (if ($bucket | is-empty) { $'r2:($project)-bk/' } else { $bucket }),
    }
}

# ── Backup implementation ─────────────────────────────────────────────

def run-backup [
    project: string,
    --container: string,
    --db-name: string,
    --db-user: string,
    --bucket: string,
    --retention: int = 30,
    --compress: string = 'gzip',
    --verbose,
    --dry-run,
]: nothing -> nothing {
    if $compress not-in ['gzip' 'zstd' 'none'] {
        fail $'--compress must be gzip, zstd, or none; got: ($compress)'
    }
    if $retention < 0 {
        fail $'--retention must be >= 0; got: ($retention)'
    }

    let cfg = (get-project-config $project --container=$container --db-name=$db_name --db-user=$db_user --bucket=$bucket)

    let ext = match $compress {
        'zstd' => '.sql.zst'
        'none' => '.sql'
        _ => '.sql.gz'
    }

    let timestamp = (date now | format date '%Y%m%d-%H%M%S')
    let filename = $'($cfg.project)-pgsql-($timestamp)($ext)'
    let target = $'($cfg.bucket)($filename)'

    if $dry_run {
        let env_exists = ($cfg.env_file | path exists)
        let pipe = match $compress {
            'zstd' => $'docker exec -e PGPASSWORD=*** ($cfg.container) pg_dump -U ($cfg.db_user) ($cfg.db_name) | zstd | rclone rcat ($target)'
            'none' => $'docker exec -e PGPASSWORD=*** ($cfg.container) pg_dump -U ($cfg.db_user) ($cfg.db_name) | rclone rcat ($target)'
            _ => $'docker exec -e PGPASSWORD=*** ($cfg.container) pg_dump -U ($cfg.db_user) ($cfg.db_name) | gzip | rclone rcat ($target)'
        }
        let cleanup = if $retention > 0 {
            [$"rclone delete ($cfg.bucket) --min-age ($retention)d --include '*-pgsql-*.sql*'"]
        } else {
            []
        }
        print-plan 'backup' {
            project: $cfg.project
            container: $cfg.container
            db_name: $cfg.db_name
            db_user: $cfg.db_user
            r2_path: $target
            retention: $'($retention) days'
            compress: $compress
            env_file: $cfg.env_file
            env_exists: $env_exists
        } --commands [$pipe] --cleanup $cleanup
        return
    }

    let password = (read-db-password)
    let start = (date now)
    print -n $'backing up ($cfg.project) → ($target)... '

    let pg_dump_args = if $verbose { ['--verbose'] } else { [] }

    try {
        with-env { PGPASSWORD: $password } {
            if $compress == 'zstd' {
                ^docker exec -e PGPASSWORD $cfg.container pg_dump ...$pg_dump_args -U $cfg.db_user -- $cfg.db_name
                | ^zstd
                | ^rclone rcat $target
            } else if $compress == 'none' {
                ^docker exec -e PGPASSWORD $cfg.container pg_dump ...$pg_dump_args -U $cfg.db_user -- $cfg.db_name
                | ^rclone rcat $target
            } else {
                ^docker exec -e PGPASSWORD $cfg.container pg_dump ...$pg_dump_args -U $cfg.db_user -- $cfg.db_name
                | ^gzip
                | ^rclone rcat $target
            }
        }
    } catch {|err|
        print -e 'failed'
        fail $'backup failed: ($err.msg)'
    }

    let duration = ((date now) - $start) | format duration ms
    let size = (try {
        let result = (run-capture ['rclone' 'size' '--json' $target])
        if $result.exit_code != 0 {
            'unknown'
        } else {
            $result.stdout | from json | get bytes | into filesize
        }
    } catch {
        'unknown'
    })

    print ('done (' + ($duration | into string) + ', ' + ($size | into string) + ')')

    if $retention > 0 {
        # --include ensures only backup files are targeted.
        print -n $'cleaning up backups older than ($retention) days... '
        let clean_result = (run-capture [
            'rclone' 'delete' $cfg.bucket
            '--min-age' $'($retention)d'
            '--include' '*-pgsql-*.sql*'
        ])
        if $clean_result.exit_code != 0 {
            print -e 'warning: cleanup failed'
        } else {
            print 'done'
        }
    }

    print $'backup complete: ($filename)'
}

# ── Restore implementation ────────────────────────────────────────────

def run-restore [
    project: string,
    --file: string,
    --container: string,
    --db-name: string,
    --db-user: string,
    --bucket: string,
    --list,
    --verbose,
    --dry-run,
]: nothing -> nothing {
    let cfg = (get-project-config $project --container=$container --db-name=$db_name --db-user=$db_user --bucket=$bucket)

    if $list {
        print $'available backups in ($cfg.bucket):'
        let listed = (run-capture ['rclone' 'lsl' $cfg.bucket])
        if $listed.exit_code != 0 {
            fail $'failed to list backups in ($cfg.bucket): ($listed.stderr | str trim)'
        }
        print ($listed.stdout | str trim)
        return
    }

    let filename = if ($file | is-empty) {
        let listing = (run-capture ['rclone' 'lsjson' $cfg.bucket])
        if $listing.exit_code != 0 {
            fail $'failed to list backups in ($cfg.bucket): ($listing.stderr | str trim)'
        }
        let latest = (
            try {
                $listing.stdout | from json | sort-by ModTime | last
            } catch {|err|
                fail $'failed to parse backup list in ($cfg.bucket): ($err.msg)'
            }
        )
        if $latest == null {
            fail $'no backups found in ($cfg.bucket)'
        }
        print ('using latest backup: ' + $latest.Name + ' (' + ($latest.ModTime | into string) + ')')
        $latest.Name
    } else {
        if ($file | path basename) != $file {
            fail $'--file must be a plain backup file name, got: ($file)'
        }
        $file
    }

    let source = $'($cfg.bucket)($filename)'

    if $dry_run {
        let env_exists = ($cfg.env_file | path exists)
        let pipe = if ($filename | str ends-with '.zst') {
            $'rclone cat ($source) | zstd -d | docker exec -i -e PGPASSWORD=*** ($cfg.container) psql -U ($cfg.db_user) -d ($cfg.db_name)'
        } else if ($filename | str ends-with '.gz') {
            $'rclone cat ($source) | gunzip | docker exec -i -e PGPASSWORD=*** ($cfg.container) psql -U ($cfg.db_user) -d ($cfg.db_name)'
        } else {
            $'rclone cat ($source) | docker exec -i -e PGPASSWORD=*** ($cfg.container) psql -U ($cfg.db_user) -d ($cfg.db_name)'
        }
        print-plan 'restore' {
            project: $cfg.project
            container: $cfg.container
            db_name: $cfg.db_name
            db_user: $cfg.db_user
            source: $source
            env_file: $cfg.env_file
            env_exists: $env_exists
        } --commands [$pipe]
        return
    }

    if ($file | is-empty) {
        let answer = (input $'About to restore latest backup to ($cfg.db_name). Continue? [y/N]: ')
        if ($answer | str lowercase) not-in ['y' 'yes'] {
            print 'aborted'
            return
        }
    }

    let password = (read-db-password)
    let start = (date now)
    print -n $'restoring ($filename) to ($cfg.db_name)... '

    if $verbose {
        print -e $'pipeline: rclone cat ($source) -> decompress -> docker exec ($cfg.container) psql'
    }

    try {
        with-env { PGPASSWORD: $password } {
            if ($filename | str ends-with '.zst') {
                ^rclone cat $source
                | ^zstd -d
                | ^docker exec -i -e PGPASSWORD $cfg.container psql -U $cfg.db_user -d $cfg.db_name
            } else if ($filename | str ends-with '.gz') {
                ^rclone cat $source
                | ^gunzip
                | ^docker exec -i -e PGPASSWORD $cfg.container psql -U $cfg.db_user -d $cfg.db_name
            } else {
                ^rclone cat $source
                | ^docker exec -i -e PGPASSWORD $cfg.container psql -U $cfg.db_user -d $cfg.db_name
            }
        }
    } catch {|err|
        print -e 'failed'
        fail $'restore failed: ($err.msg)'
    }

    let duration = ((date now) - $start) | format duration ms
    print $'done (($duration))'
    print $'restore complete: ($filename) → ($cfg.db_name)'
}

# ── Entry points ──────────────────────────────────────────────────────

# Backward-compat: nu backup-pgsql.nu <project> [--dry-run]
def main [
    project: string,   # Project name (forwarded to backup)
    --dry-run,         # Print what would happen without executing
] {
    run-backup $project --dry-run=$dry_run
}

# Explicit backup: nu backup-pgsql.nu backup <project> [--flags]
def "main backup" [
    project: string,         # Project name (e.g., postgres)
    --container: string,     # Override the auto-detected PostgreSQL container name
    --db-name: string,       # Override database name (default: same as project)
    --db-user: string,       # Override database user (default: same as project)
    --bucket: string,        # Override R2 bucket path (default: r2:<project>-bk/)
    --retention: int = 30,   # Delete backups older than this many days (0 = never)
    --compress: string = 'gzip',  # Compression: gzip, zstd, none
    --verbose,               # Print pg_dump verbose output and timing
    --dry-run,               # Print what would happen without executing
] {
    run-backup $project --container=$container --db-name=$db_name --db-user=$db_user --bucket=$bucket --retention=$retention --compress=$compress --verbose=$verbose --dry-run=$dry_run
}

# Explicit restore: nu backup-pgsql.nu restore <project> [--flags]
def "main restore" [
    project: string,       # Project name (e.g., postgres)
    --file: string,        # Specific backup file to restore (omit for latest)
    --container: string,   # Override the auto-detected PostgreSQL container name
    --db-name: string,     # Override database name (default: same as project)
    --db-user: string,     # Override database user (default: same as project)
    --bucket: string,      # Override R2 bucket path (default: r2:<project>-bk/)
    --list,                # List available backups instead of restoring
    --verbose,             # Print psql output and timing
    --dry-run,             # Print what would happen without executing
] {
    run-restore $project --file=$file --container=$container --db-name=$db_name --db-user=$db_user --bucket=$bucket --list=$list --verbose=$verbose --dry-run=$dry_run
}
