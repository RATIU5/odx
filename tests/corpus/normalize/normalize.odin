package normalize

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:slice"
import "core:strings"

COMPILER_RULE :: "odin"

Mode :: enum {
    Full,
    Counts,
}

Finding :: struct {
    path:    string,
    line:    i64,
    col:     i64,
    rule:    string,
    message: string,
}

Count :: struct {
    rule:  string,
    dir:   string,
    count: i64,
}

Header :: struct {
    release: string,
    rules:   i64,
    odin:    string,
    targets: []string,
}

@(require_results)
normalize :: proc(
    document: string,
    mode: Mode,
    allocator: runtime.Allocator,
) -> (
    text: string,
    ok: bool,
) {
    parser := json.make_parser(document, .JSON, true, allocator)
    value, err := json.parse_value(&parser)
    if err != nil || parser.curr_token.kind != .EOF {
        return
    }
    root := value.(json.Object) or_return
    summary := root["summary"] or_return
    list := root["findings"] or_return
    header := read_header(summary, allocator) or_return
    findings := read_findings(list, allocator) or_return
    slice.sort_by(findings, finding_less)

    out := strings.builder_make(allocator)
    write_header(&out, header, mode, i64(len(findings)))
    switch mode {
    case .Full:
        write_full(&out, findings)
    case .Counts:
        write_counts(&out, findings, allocator)
    }
    return strings.to_string(out), true
}

@(private = "file", require_results)
read_header :: proc(
    value: json.Value,
    allocator: runtime.Allocator,
) -> (
    header: Header,
    ok: bool,
) {
    summary := value.(json.Object) or_return
    header.release = summary["release"].(json.String) or_return
    header.rules = summary["rules"].(json.Integer) or_return
    header.odin = summary["odin"].(json.String) or_return
    targets := summary["targets"].(json.Array) or_return
    header.targets = make([]string, len(targets), allocator)
    for target, i in targets {
        header.targets[i] = target.(json.String) or_return
    }
    return header, true
}

@(private = "file", require_results)
read_findings :: proc(
    value: json.Value,
    allocator: runtime.Allocator,
) -> (
    findings: []Finding,
    ok: bool,
) {
    list := value.(json.Array) or_return
    all := make([]Finding, len(list), allocator)
    assert(len(all) == len(list))
    kept := 0
    for item in list {
        object := item.(json.Object) or_return
        rule := object["rule"].(json.String) or_return
        if rule == COMPILER_RULE {
            continue
        }
        path := object["path"].(json.String) or_return
        if strings.has_prefix(path, "/") {
            return nil, false
        }
        all[kept] = Finding {
            path    = path,
            line    = object["line"].(json.Integer) or_return,
            col     = object["col"].(json.Integer) or_return,
            rule    = rule,
            message = object["message"].(json.String) or_return,
        }
        kept += 1
    }
    return all[:kept], true
}

@(private = "file")
finding_less :: proc(a, b: Finding) -> bool {
    if a.path != b.path {
        return a.path < b.path
    }
    if a.line != b.line {
        return a.line < b.line
    }
    if a.col != b.col {
        return a.col < b.col
    }
    if a.rule != b.rule {
        return a.rule < b.rule
    }
    return a.message < b.message
}

@(private = "file")
write_header :: proc(out: ^strings.Builder, header: Header, mode: Mode, reported: i64) {
    put(out, `{"odx":`)
    write_json_string(out, header.release)
    fmt.sbprintf(out, `,"rules":%d,"odin":`, header.rules)
    write_json_string(out, header.odin)
    put(out, `,"targets":[`)
    for target, i in header.targets {
        if i > 0 {
            put_byte(out, ',')
        }
        write_json_string(out, target)
    }
    name := "full" if mode == .Full else "counts"
    fmt.sbprintf(out, `],"mode":"%s","reported":%d}}`, name, reported)
    put_byte(out, '\n')
}

@(private = "file")
write_full :: proc(out: ^strings.Builder, findings: []Finding) {
    for finding in findings {
        put(out, `{"path":`)
        write_json_string(out, finding.path)
        fmt.sbprintf(out, `,"line":%d,"col":%d,"rule":`, finding.line, finding.col)
        write_json_string(out, finding.rule)
        put(out, `,"message":`)
        write_json_string(out, finding.message)
        put(out, "}\n")
    }
}

@(private = "file")
write_counts :: proc(out: ^strings.Builder, findings: []Finding, allocator: runtime.Allocator) {
    counts := make([]Count, len(findings), allocator)
    assert(len(counts) == len(findings))
    for finding, i in findings {
        counts[i] = Count{finding.rule, dir_of(finding.path), 1}
    }
    slice.sort_by(counts, count_less)
    merged := 0
    for i in 0 ..< len(counts) {
        if merged > 0 && same_group(counts[merged - 1], counts[i]) {
            counts[merged - 1].count += 1
            continue
        }
        counts[merged] = counts[i]
        merged += 1
    }
    for count in counts[:merged] {
        put(out, `{"rule":`)
        write_json_string(out, count.rule)
        put(out, `,"dir":`)
        write_json_string(out, count.dir)
        fmt.sbprintf(out, `,"count":%d}}`, count.count)
        put(out, "\n")
    }
}

@(private = "file")
count_less :: proc(a, b: Count) -> bool {
    if a.rule != b.rule {
        return a.rule < b.rule
    }
    return a.dir < b.dir
}

@(private = "file")
same_group :: proc(a, b: Count) -> bool {
    return a.rule == b.rule && a.dir == b.dir
}

@(private = "file")
dir_of :: proc(path: string) -> string {
    slash := strings.last_index_byte(path, '/')
    if slash < 0 {
        return "."
    }
    return path[:slash]
}

@(private = "file")
write_json_string :: proc(out: ^strings.Builder, text: string) {
    put_byte(out, '"')
    for i in 0 ..< len(text) {
        c := text[i]
        switch c {
        case '"':
            put(out, `\"`)
        case '\\':
            put(out, `\\`)
        case '\n':
            put(out, `\n`)
        case '\t':
            put(out, `\t`)
        case '\r':
            put(out, `\r`)
        case 0 ..< 0x20:
            fmt.sbprintf(out, `\u%04x`, c)
        case:
            put_byte(out, c)
        }
    }
    put_byte(out, '"')
}

@(private = "file")
put :: proc(out: ^strings.Builder, text: string) {
    _, _ = strings.write_string(out, text)
}

@(private = "file")
put_byte :: proc(out: ^strings.Builder, c: byte) {
    _, _ = strings.write_byte(out, c)
}
