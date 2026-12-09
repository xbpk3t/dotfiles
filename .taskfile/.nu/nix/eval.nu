use ../base/core.nu [fail]
use ../base/exec.nu [run-checked]

# Evaluate a Nix expression or flake attribute and parse JSON.
export def nix-eval-json [
    expr: string
    --expression
    --cwd: path
]: nothing -> any {
    let args = ['nix' 'eval' '--impure' '--json'] | append (if $expression { ['--expr' $expr] } else { [$expr] })
    let display = if $expression {
        $'nix eval --impure --json --expr ($expr)'
    } else {
        $'nix eval --impure --json ($expr)'
    }
    let result = (run-checked $args --cwd $cwd --display $display)
    try {
        $result.stdout | from json
    } catch {|err|
        fail $'invalid JSON from nix eval ($expr): ($err.msg)'
    }
}

# Evaluate a Nix expression or flake attribute as a raw string.
export def nix-eval-raw [
    expr: string
    --expression
    --cwd: path
]: nothing -> string {
    let args = ['nix' 'eval' '--impure' '--raw'] | append (if $expression { ['--expr' $expr] } else { [$expr] })
    let display = if $expression {
        $'nix eval --impure --raw --expr ($expr)'
    } else {
        $'nix eval --impure --raw ($expr)'
    }
    (run-checked $args --cwd $cwd --display $display).stdout | str trim
}

# Run a Nix command, forwarding arguments.
export def nix-run [args: list<string>, --cwd: path]: nothing -> record {
    run-checked (['nix' 'run'] | append $args) --cwd $cwd
}

# Evaluate a NixOS toplevel drvPath for a flake attribute.
export def nix-flake-attr [flake: string, attr: string, --cwd: path]: nothing -> string {
    nix-eval-raw $'($flake)#nixosConfigurations.($attr).config.system.build.toplevel.drvPath' --cwd $cwd
}
