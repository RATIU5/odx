package ledger

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"

main :: proc() {
    os.exit(int(run()))
}

@(private = "file", require_results)
run :: proc() -> i32 {
    args := os.args
    assert(len(args) >= 1)
    if len(args) < 5 || (args[1] != "sample" && args[1] != "precision") {
        fmt.eprintln("usage: ledger sample <manifest> <findings dir> <ledger>")
        fmt.eprintln("           <role> <rule|-> <limit> <seed>")
        fmt.eprintln("       ledger precision <manifest> <findings dir> <ledger> <rubric dir>")
        return 2
    }
    _, findings, rows, ok := load_all(args[2], args[3], args[4])
    if !ok {
        return 2
    }
    if args[1] == "sample" {
        return sample(args[5:], findings, rows)
    }
    return precision(args[5:], findings, rows)
}

@(private = "file", require_results)
load_all :: proc(
    manifest, dir, ledger: string,
) -> (
    projects: []Project,
    findings: []Finding,
    rows: []Row,
    ok: bool,
) {
    text, err := os.read_entire_file(manifest, context.allocator)
    if err != nil {
        fmt.eprintfln("ledger: %s: %v", manifest, err)
        return
    }
    projects = read_manifest(string(text), context.allocator)
    all := make([dynamic]Finding, context.allocator)
    for project in projects {
        path := fmt.tprintf("%s/%s.full.jsonl", dir, project.name)
        body, body_err := os.read_entire_file(path, context.allocator)
        if body_err != nil {
            continue
        }
        found, found_ok := read_findings(project, string(body), context.allocator)
        defer delete(found, context.allocator)
        if !found_ok {
            fmt.eprintfln("ledger: %s is not a normalized snapshot", path)
            return
        }
        _, _ = append(&all, ..found)
    }
    ledger_text, ledger_err := os.read_entire_file(ledger, context.allocator)
    if ledger_err != nil {
        fmt.eprintfln("ledger: %s: %v", ledger, ledger_err)
        return
    }
    rows, ok = read_ledger(string(ledger_text), projects, context.allocator)
    if !ok {
        fmt.eprintfln("ledger: %s has a row that is malformed or has the wrong role", ledger)
    }
    return projects, all[:], rows, ok
}

@(private = "file", require_results)
sample :: proc(args: []string, findings: []Finding, rows: []Row) -> i32 {
    if len(args) != 4 {
        fmt.eprintln("ledger sample: expected <role> <rule|-> <limit> <seed>")
        return 2
    }
    assert(len(args) == 4)
    limit, limit_ok := parse_limit(args[2])
    if !limit_ok {
        fmt.eprintfln("ledger sample: %s is not a limit", args[2])
        return 2
    }
    rule := "" if args[1] == "-" else args[1]
    drawn := draw(findings, rows, args[0], rule, limit, args[3], context.allocator)
    defer delete(drawn, context.allocator)
    for finding in drawn {
        fmt.printfln(
            "%s\t%s\t%s\t%s:%d\t%s",
            finding.project,
            finding.rule,
            finding.key,
            finding.path,
            finding.line,
            squash(finding.message),
        )
    }
    return 0
}

@(private = "file", require_results)
parse_limit :: proc(text: string) -> (limit: i32, ok: bool) {
    if text == "" || len(text) > 6 {
        return
    }
    for i in 0 ..< len(text) {
        if text[i] < '0' || text[i] > '9' {
            return
        }
        limit = limit * 10 + i32(text[i] - '0')
    }
    assert(limit >= 0)
    return limit, true
}

@(private = "file", require_results)
precision :: proc(args: []string, findings: []Finding, rows: []Row) -> i32 {
    if len(args) != 1 {
        fmt.eprintln("ledger precision: expected <rubric dir>")
        return 2
    }
    names := make(map[string]bool, context.allocator)
    entries, err := os.read_directory_by_path(args[0], -1, context.allocator)
    if err != nil {
        fmt.eprintfln("ledger precision: %s: %v", args[0], err)
        return 2
    }
    defer os.file_info_slice_delete(entries, context.allocator)
    for entry in entries {
        names[strings.trim_suffix(entry.name, ".md")] = true
    }
    for finding in findings {
        names[finding.rule] = true
    }
    for row in rows {
        names[row.rule] = true
    }
    rules, keys_err := slice.map_keys(names, context.allocator)
    if keys_err != nil {
        return 2
    }
    defer delete(rules, context.allocator)
    fmt.print(precision_table(findings, rows, rules, context.allocator))
    return 0
}
