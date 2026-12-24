package odx

import "base:runtime"
import "core:fmt"
import "core:strings"

Check_Command :: struct {
    json:         bool,
    sarif:        bool,
    pending:      bool,
    // How many finding lines the text output prints, and 0 for all of them.
    findings_max: i64,
    summary_line: bool,
}

Test_Command :: distinct Check_Command

Run_Command :: struct {
    output:    Check_Command,
    // "" when the command names no package directory.
    dir:       string,
    // How many of the last arguments are the program's, which follow `--`.
    arg_count: u32,
}

Init_Command :: struct {}

Format_Child_Command :: struct {
    file: string,
}

Group_Child_Command :: struct {
    lifeline: u32,
}

Help_Command :: struct {}

Version_Command :: struct {}

Rules_Command :: struct {
    json: bool,
}

Explain_Command :: struct {
    rule: Rule,
    json: bool,
}

FORMAT_COMMAND :: "__format"
GROUP_COMMAND :: "__group"
HELP_FLAG :: "--help"
VERSION_FLAG :: "--version"
FINDINGS_MAX_FLAG :: "--max-findings"
SUMMARY_LINE_FLAG :: "--summary-line"

// Exactly one command, or the `usage` error that explains why there is none.
Parsed_Args :: union {
    Check_Command,
    Test_Command,
    Run_Command,
    Init_Command,
    Format_Child_Command,
    Group_Child_Command,
    Help_Command,
    Version_Command,
    Rules_Command,
    Explain_Command,
    Error,
}

// `args` excludes the program name. A returned error's message is allocated with `allocator`.
parse_args :: proc(args: []string, allocator: runtime.Allocator) -> Parsed_Args {
    if len(args) == 0 {
        return usage(allocator, "no command")
    }
    name, rest := args[0], args[1:]
    switch name {
    case "check":
        return parse_check(name, rest, allocator)
    case "test":
        return parse_test(name, rest, allocator)
    case "run":
        return parse_run(name, rest, allocator)
    case "init":
        return parse_bare(name, rest, allocator, Init_Command{})
    case HELP_FLAG:
        return parse_bare(name, rest, allocator, Help_Command{})
    case VERSION_FLAG:
        return parse_bare(name, rest, allocator, Version_Command{})
    case "rules":
        return parse_rules(name, rest, allocator)
    case "explain":
        return parse_explain(name, rest, allocator)
    case FORMAT_COMMAND:
        return parse_format_child(name, rest, allocator)
    case GROUP_COMMAND:
        return parse_group_child(name, rest, allocator)
    }
    return usage(allocator, "unknown command '%s'", name)
}

@(private = "file")
parse_check :: proc(
    name: string,
    rest: []string,
    allocator: runtime.Allocator,
    dir: ^string = nil,
) -> Parsed_Args {
    cmd: Check_Command
    for i := 0; i < len(rest); i += 1 {
        switch rest[i] {
        case "--json":
            cmd.json = true
        case "--sarif":
            cmd.sarif = true
        case "--pending":
            cmd.pending = true
        case SUMMARY_LINE_FLAG:
            cmd.summary_line = true
        case FINDINGS_MAX_FLAG:
            if cmd.findings_max > 0 {
                return usage(allocator, "'%s' given twice for '%s'", FINDINGS_MAX_FLAG, name)
            }
            if i + 1 == len(rest) {
                return usage(allocator, "'%s' for '%s' needs a number", FINDINGS_MAX_FLAG, name)
            }
            i += 1
            assert(i < len(rest))
            n, ok := parse_positive(rest[i])
            if !ok {
                return usage(
                    allocator,
                    "'%s' for '%s' needs a positive number, not '%s'",
                    FINDINGS_MAX_FLAG,
                    name,
                    rest[i],
                )
            }
            cmd.findings_max = n
        case:
            if dir == nil || dir^ != "" || strings.has_prefix(rest[i], "-") {
                return bad_arg(allocator, name, rest[i])
            }
            dir^ = rest[i]
        }
    }
    // A capped JSON document would leave out findings its schema promises.
    if cmd.json && cmd.findings_max > 0 {
        return usage(allocator, "'%s' can't be combined with '--json'", FINDINGS_MAX_FLAG)
    }
    if cmd.json && cmd.summary_line {
        return usage(allocator, "'%s' can't be combined with '--json'", SUMMARY_LINE_FLAG)
    }
    if cmd.sarif && cmd.json {
        return usage(allocator, "'--sarif' can't be combined with '--json'")
    }
    if cmd.sarif && cmd.findings_max > 0 {
        return usage(allocator, "'%s' can't be combined with '--sarif'", FINDINGS_MAX_FLAG)
    }
    if cmd.sarif && cmd.summary_line {
        return usage(allocator, "'%s' can't be combined with '--sarif'", SUMMARY_LINE_FLAG)
    }
    return cmd
}

@(private = "file")
parse_test :: proc(name: string, rest: []string, allocator: runtime.Allocator) -> Parsed_Args {
    parsed := parse_check(name, rest, allocator)
    if cmd, ok := parsed.(Check_Command); ok {
        return Test_Command(cmd)
    }
    return parsed
}

@(private = "file")
parse_run :: proc(name: string, rest: []string, allocator: runtime.Allocator) -> Parsed_Args {
    split := len(rest)
    for arg, i in rest {
        if arg == "--" {
            split = i
            break
        }
    }
    cmd: Run_Command
    parsed := parse_check(name, rest[:split], allocator, &cmd.dir)
    output, ok := parsed.(Check_Command)
    if !ok {
        return parsed
    }
    cmd.output = output
    cmd.arg_count = u32(max(len(rest) - split - 1, 0))
    return cmd
}

@(private = "file")
parse_bare :: proc(
    name: string,
    rest: []string,
    allocator: runtime.Allocator,
    cmd: Parsed_Args,
) -> Parsed_Args {
    if len(rest) > 0 {
        return bad_arg(allocator, name, rest[0])
    }
    return cmd
}

@(private = "file")
parse_rules :: proc(name: string, rest: []string, allocator: runtime.Allocator) -> Parsed_Args {
    cmd: Rules_Command
    for arg in rest {
        if arg != "--json" {
            return bad_arg(allocator, name, arg)
        }
        cmd.json = true
    }
    return cmd
}

@(private = "file")
parse_explain :: proc(name: string, rest: []string, allocator: runtime.Allocator) -> Parsed_Args {
    cmd: Explain_Command
    id := ""
    for arg in rest {
        switch {
        case arg == "--json":
            cmd.json = true
        case id != "" || strings.has_prefix(arg, "-"):
            return bad_arg(allocator, name, arg)
        case:
            id = arg
        }
    }
    if id == "" {
        return usage(allocator, "'%s' needs a rule", name)
    }
    known: bool
    cmd.rule, known = rule_by_id(id)
    if !known {
        return usage(allocator, "unknown rule '%s' for '%s'", id, name)
    }
    return cmd
}

@(private = "file")
parse_format_child :: proc(
    name: string,
    rest: []string,
    allocator: runtime.Allocator,
) -> Parsed_Args {
    if len(rest) != 1 {
        return usage(allocator, "unknown command '%s'", name)
    }
    return Format_Child_Command{rest[0]}
}

@(private = "file")
parse_group_child :: proc(
    name: string,
    rest: []string,
    allocator: runtime.Allocator,
) -> Parsed_Args {
    if len(rest) < 2 {
        return usage(allocator, "unknown command '%s'", name)
    }
    lifeline, ok := parse_positive(rest[0])
    if !ok {
        return usage(allocator, "unknown command '%s'", name)
    }
    return Group_Child_Command{u32(lifeline)}
}

// Decimal digits only: `strconv` also takes a sign, `_` separators and a base prefix, and doesn't
// report overflow.
@(private = "file")
parse_positive :: proc(s: string) -> (n: i64, ok: bool) {
    if s == "" {
        return
    }
    for i in 0 ..< len(s) {
        c := s[i]
        if c < '0' || c > '9' {
            return
        }
        digit := i64(c - '0')
        assert(digit < 10)
        if n > (max(i64) - digit) / 10 {
            return
        }
        n = n * 10 + digit
    }
    return n, n > 0
}

@(private = "file")
bad_arg :: proc(allocator: runtime.Allocator, command, arg: string) -> Error {
    if strings.has_prefix(arg, "-") {
        return usage(allocator, "unknown flag '%s' for '%s'", arg, command)
    }
    return usage(allocator, "unexpected argument '%s' for '%s'", arg, command)
}

@(private = "file")
usage :: proc(allocator: runtime.Allocator, format: string, args: ..any) -> Error {
    b := strings.builder_make(allocator)
    fmt.sbprintf(&b, format, ..args)
    fmt.sbprintf(&b, "; run 'odx %s'", HELP_FLAG)
    return Error{.Usage, strings.to_string(b)}
}
