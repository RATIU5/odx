package ledger

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:strings"

KEY_MESSAGE_BYTES :: 60
LEDGER_COLUMNS :: 9
MANIFEST_COLUMNS :: 5
ROLE_HELD_OUT :: "held-out"
HEADER_PREFIX :: `{"odx"`

#assert(KEY_MESSAGE_BYTES > 0)
#assert(LEDGER_COLUMNS == 9)
#assert(MANIFEST_COLUMNS == 5)

Project :: struct {
    name: string,
    role: string,
}

Finding :: struct {
    project: string,
    role:    string,
    rule:    string,
    key:     string,
    path:    string,
    message: string,
    line:    i64,
}

Row :: struct {
    rule:     string,
    project:  string,
    role:     string,
    key:      string,
    verdict:  string,
    reviewer: string,
    compiler: string,
    release:  string,
    date:     string,
}

@(require_results)
read_manifest :: proc(text: string, allocator: runtime.Allocator) -> []Project {
    projects := make([dynamic]Project, allocator)
    rest := text
    for line in strings.split_lines_iterator(&rest) {
        if line == "" || strings.has_prefix(line, "#") {
            continue
        }
        fields := strings.split(line, "\t", context.temp_allocator)
        if len(fields) < MANIFEST_COLUMNS {
            continue
        }
        _, _ = append(&projects, Project{strings.clone(fields[0], allocator), fields[4]})
    }
    return projects[:]
}

@(require_results)
read_ledger :: proc(
    text: string,
    projects: []Project,
    allocator: runtime.Allocator,
) -> (
    rows: []Row,
    ok: bool,
) {
    list := make([dynamic]Row, allocator)
    rest := text
    for line in strings.split_lines_iterator(&rest) {
        if line == "" || strings.has_prefix(line, "#") {
            continue
        }
        fields := strings.split(line, "\t", context.temp_allocator)
        if len(fields) != LEDGER_COLUMNS {
            return nil, false
        }
        row := Row {
            rule     = strings.clone(fields[0], allocator),
            project  = strings.clone(fields[1], allocator),
            role     = strings.clone(fields[2], allocator),
            key      = strings.clone(fields[3], allocator),
            verdict  = strings.clone(fields[4], allocator),
            reviewer = strings.clone(fields[5], allocator),
            compiler = strings.clone(fields[6], allocator),
            release  = strings.clone(fields[7], allocator),
            date     = strings.clone(fields[8], allocator),
        }
        if !valid_row(row, projects) {
            return nil, false
        }
        _, _ = append(&list, row)
    }
    assert(len(list) <= len(text))
    return list[:], true
}

@(private = "file")
valid_row :: proc(row: Row, projects: []Project) -> bool {
    if row.verdict != "real" && row.verdict != "false" && row.verdict != "unsure" {
        return false
    }
    for project in projects {
        if project.name == row.project {
            return project.role == row.role
        }
    }
    return false
}

@(require_results)
read_findings :: proc(
    project: Project,
    text: string,
    allocator: runtime.Allocator,
) -> (
    findings: []Finding,
    ok: bool,
) {
    list := make([dynamic]Finding, allocator)
    ordinals := make(map[string]i64, context.temp_allocator)
    rest := text
    for line in strings.split_lines_iterator(&rest) {
        if line == "" || strings.has_prefix(line, HEADER_PREFIX) {
            continue
        }
        finding := read_finding(project, line, allocator) or_return
        base := fmt.tprintf("%s|%s|%s", finding.rule, finding.path, key_message(finding.message))
        ordinals[base] += 1
        finding.key = fmt.aprintf("%s|%d", base, ordinals[base], allocator = allocator)
        _, _ = append(&list, finding)
    }
    return list[:], true
}

@(private = "file", require_results)
read_finding :: proc(
    project: Project,
    line: string,
    allocator: runtime.Allocator,
) -> (
    finding: Finding,
    ok: bool,
) {
    value, err := json.parse_string(line, .JSON, true, allocator)
    if err != nil {
        return
    }
    object := value.(json.Object) or_return
    finding = Finding {
        project = project.name,
        role    = project.role,
        rule    = object["rule"].(json.String) or_return,
        path    = object["path"].(json.String) or_return,
        message = object["message"].(json.String) or_return,
        line    = object["line"].(json.Integer) or_return,
    }
    return finding, true
}

@(require_results)
key_message :: proc(message: string) -> string {
    end := min(len(message), KEY_MESSAGE_BYTES)
    for end > 0 && end < len(message) && (message[end] & 0xC0) == 0x80 {
        end -= 1
    }
    return squash(message[:end])
}

@(require_results)
squash :: proc(text: string) -> string {
    bytes := make([]u8, len(text), context.temp_allocator)
    assert(len(bytes) == len(text))
    for i in 0 ..< len(text) {
        c := text[i]
        bytes[i] = ' ' if c < 0x20 || c == '|' else c
    }
    return string(bytes)
}
