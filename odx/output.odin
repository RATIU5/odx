package odx

import "base:runtime"
import "core:fmt"
import "core:io"
import "core:slice"
import "core:strings"

JSON_VERSION :: 1

Style :: enum {
    Bold,
    Dim,
    Red,
    Green,
    Yellow,
}

Color :: struct {
    out: bool,
    err: bool,
}

use_color :: proc(is_terminal, color_enabled, human_text: bool) -> bool {
    return is_terminal && color_enabled && human_text
}

write_styled :: proc(b: ^strings.Builder, enabled: bool, style: Style, text: string) {
    if !enabled {
        _, _ = strings.write_string(b, text)
        return
    }
    code: string
    switch style {
    case .Bold:
        code = "1"
    case .Dim:
        code = "2"
    case .Red:
        code = "31"
    case .Green:
        code = "32"
    case .Yellow:
        code = "33"
    }
    body := strings.trim_suffix(text, "\n")
    fmt.sbprintf(b, "\e[%sm%s\e[0m%s", code, body, text[len(body):])
}

SARIF_SCHEMA ::
    "https://docs.oasis-open.org/sarif/sarif/v2.1.0/errata01/os/schemas/" +
    "sarif-schema-2.1.0.json"

MUTED_LINE :: "odx: %s: compile errors hide this package's other findings"

// `odin check` leaves a file tagged `#+test` out, and only `odin test` compiles it, which odx can't
// run (ADR 0005).
TEST_TAGGED_LINE :: "odx: %s: the compiler doesn't check %d files tagged #+test"

RETRIES_LINE :: "odx: the compiler died by a signal %d times, and odx ran it again each time\n"

HELP :: `odx checks Odin code against one standard.

Usage:
  odx check [--json] [--sarif] [--pending] [--max-findings N] [--summary-line]
  odx test [--json] [--sarif] [--pending] [--max-findings N] [--summary-line]
  odx run [--json] [--sarif] [--pending] [--max-findings N] [--summary-line] [DIR] [-- ARGS...]
  odx init
  odx rules [--json]
  odx explain <rule> [--json]
  odx --help
  odx --version

  odx check           Checks every package under the repo root and prints the findings.
    --json            Prints the same result as one JSON document on stdout.
    --sarif           Prints the result as one SARIF 2.1.0 document on stdout; not with --json.
    --pending         Also prints the held-back findings of pending packages.
    --max-findings N  Prints only the first N finding lines; not with --json.
    --summary-line    Adds a last stdout line "odx-summary key=value ..."; not with --json.
  odx test            Runs each package's tests with odin test; takes the flags of odx check.
                      Leaks, bad frees, failures and timeouts are findings.
  odx run             Builds the package with a public main, runs it with ARGS under a memory
                      tracker and reports its leaks and bad frees; takes the flags of odx check.
                      The program's own exit code is not odx's. DIR names the package if several.
  odx init            Writes odx.json and odinfmt.json for a repo that has no odx.json.
  odx rules           Prints each rule and why it exists; explain <rule> adds its fix.
  odx --version       Prints the release, its rule set and the compiler it supports, in
                      the current format "odx <release>, rule set <n>, odin <compiler>".

--help, --version, rules and explain need no repo, no odx.json and no odin on PATH.
Exit 0 from --version means the odx binary runs, not that odx check will.

Exit codes:
  0  No findings.
  1  At least one finding.
  2  An error: odx can't give a trustworthy result. A signal N that stops odx gives 128+N.

Error codes, printed on stderr as "odx: error: <code>: <message>":
  usage                 The command line is wrong.
  compiler-mismatch     The odin on PATH isn't the one odx.json pins.
  compiler-unsupported  This odx release doesn't support the odin on PATH.
  config-invalid        odx.json is invalid, or odx can't find the repo root.
  odin-missing          odin isn't on PATH.
  compiler-output       The compiler crashed, timed out or wrote output odx can't read.
  init-exists           odx init wrote nothing, because a file it writes already exists.
  init-write            odx init couldn't write its files.
  dir-unreadable        odx can't list a directory it scans.
  format-timeout        Checking one file's format took too long.
  format-failed         odx can't run the formatter or read a file to check its format.
  sanitizer-skipped     odx test can't use -sanitize:address and odx.json sets require_sanitizer.
`

Finding :: struct {
    path:      string,
    line:      u32,
    col:       u32,
    rule:      Rule,
    message:   string,
    // A stderr line that is printed when the finding is, and "" for none. Compare and dedupe ignore
    // it.
    note:      string,
    held_back: bool,
    // The dir of the package the finding counts toward for `pending-stale`, or "" when none.
    // Borrows `Package.dir`. Compare and dedupe ignore it, so `stale_pending` reads it before
    // dedupe.
    owner_dir: string,
    decl:      Maybe(string),
    key:       string,
}

Error :: struct {
    code:    Error_Code,
    message: string,
}

// A stderr line of a run that has a result. `held_back` says it is about a pending package, so it
// prints only with `--pending`.
Note :: struct {
    text:      string,
    held_back: bool,
}

Result :: struct {
    findings:         [dynamic]Finding,
    errors:           [dynamic]Error,
    ignored:          u32,
    pending:          u32,
    skipped:          u32,
    // TODO-UPDATE-COMMENT: `odx test` appends not-tested notes after these.
    // ---
    // In print order: the skipped packages, those with `#+test` files, then those with dropped
    // findings.
    notes:            [dynamic]Note,
    // How many times a signal ended the compiler and odx ran it again.
    compiler_retries: u32,
    rule_set:         u32,
    odin:             string,
}

// What the release supports, which is not what the working directory's repo pins. Allocates the
// line with `allocator`.
version_line :: proc(allocator: runtime.Allocator) -> string {
    supported := SUPPORTED_COMPILERS
    return fmt.aprintf(
        "odx %s, rule set %d, odin %s\n",
        RELEASE,
        RULE_SET,
        strings.join(supported[:], ", ", context.temp_allocator),
        allocator = allocator,
    )
}

// What `odx rules` prints: a line per rule in enum order with whether an ignore can cover it and
// why it exists, or all of each rule as JSON. Allocates the text with `allocator`.
rules_output :: proc(json: bool, allocator: runtime.Allocator) -> string {
    b := strings.builder_make(allocator)
    if json {
        render_rules_json(&b, ~bit_set[Rule]{})
        return strings.to_string(b)
    }
    width := 0
    for info in RULES {
        width = max(width, len(info.id))
    }
    for info in RULES {
        state := "ignorable" if info.ignore == .With_Reason else "not ignorable"
        fmt.sbprintf(&b, "%-*s  %-13s  %s\n", width, info.id, state, info.why)
    }
    return strings.to_string(b)
}

// What `odx explain <rule>` prints. Allocates the text with `allocator`.
explain_output :: proc(rule: Rule, json: bool, allocator: runtime.Allocator) -> string {
    b := strings.builder_make(allocator)
    if json {
        render_rules_json(&b, {rule})
        return strings.to_string(b)
    }
    info := RULES[rule]
    fmt.sbprintf(&b, "rule:       %s\n", info.id)
    fmt.sbprintf(&b, "ignorable:  %s\n", "yes" if info.ignore == .With_Reason else "no")
    fmt.sbprintf(&b, "why:        %s\n", info.why)
    fmt.sbprintf(&b, "fix:        %s\n", info.fix)
    return strings.to_string(b)
}

@(private = "file")
render_rules_json :: proc(out: ^strings.Builder, rules: bit_set[Rule]) {
    fmt.sbprintf(out, `{{"version":%d,"rules":[`, JSON_VERSION)
    separator := ""
    for rule in rules {
        _, _ = strings.write_string(out, separator)
        separator = ","
        info := RULES[rule]
        _, _ = strings.write_string(out, `{"id":`)
        render_json_string(out, info.id)
        fmt.sbprintf(out, `,"ignorable":%v,"why":`, info.ignore == .With_Reason)
        render_json_string(out, info.why)
        _, _ = strings.write_string(out, `,"fix":`)
        render_json_string(out, info.fix)
        _, _ = strings.write_byte(out, '}')
    }
    _, _ = strings.write_string(out, "]}\n")
}

// Rules order by ID, not enum position, because the ID is the contract.
finding_cmp :: proc(a, b: Finding) -> slice.Ordering {
    if a.held_back != b.held_back {
        return a.held_back ? .Greater : .Less
    }
    if c := strings.compare(a.path, b.path); c != 0 {
        return slice.Ordering(c)
    }
    if a.line != b.line {
        return slice.cmp(a.line, b.line)
    }
    if a.col != b.col {
        return slice.cmp(a.col, b.col)
    }
    if c := strings.compare(RULES[a.rule].id, RULES[b.rule].id); c != 0 {
        return slice.Ordering(c)
    }
    return slice.Ordering(strings.compare(a.message, b.message))
}

sort_and_dedupe_findings :: proc(findings: ^[dynamic]Finding) {
    slice.sort_by_cmp(findings[:], finding_cmp)
    same :: proc(a, b: Finding) -> bool {
        return finding_cmp(a, b) == .Equal
    }
    resize(findings, len(slice.unique_proc(findings[:], same)))
    drop_held_back_copies_of_shown(findings)
}

// Needs `findings` sorted by `finding_cmp`, which puts every shown finding before every held-back
// one, so the shown ones form a prefix.
@(private = "file")
count_shown_findings :: proc(findings: []Finding) -> u32 {
    count: u32
    for count < u32(len(findings)) && !findings[count].held_back {
        count += 1
    }
    return count
}

// Needs `findings` sorted and deduped by `finding_cmp`, so the shown ones form a sorted prefix to
// binary search.
@(private = "file")
drop_held_back_copies_of_shown :: proc(findings: ^[dynamic]Finding) {
    shown_count := count_shown_findings(findings[:])
    shown := findings[:shown_count]
    kept := len(shown)
    for f in findings[shown_count:] {
        unheld := f
        unheld.held_back = false
        if _, found := slice.binary_search_by(shown, unheld, finding_cmp); !found {
            findings[kept] = f
            kept += 1
        }
    }
    resize(findings, kept)
}

assign_finding_keys :: proc(findings: []Finding, allocator: runtime.Allocator) {
    seen := make(map[string]u32, context.temp_allocator)
    for &f in findings {
        scope: string
        if decl, from_walk := f.decl.?; from_walk {
            scope = decl
        } else {
            scope = fmt.tprintf("#%016x", message_hash(f.message))
        }
        prefix := fmt.tprintf("%s:%s:%s", RULES[f.rule].id, f.path, scope)
        index := seen[prefix]
        seen[prefix] = index + 1
        f.key = fmt.aprintf("%s:%d", prefix, index, allocator = allocator)
    }
}

@(private = "file")
message_hash :: proc(message: string) -> u64 {
    hash: u64 = 0xcbf29ce484222325
    started, pending_space := false, false
    for i in 0 ..< len(message) {
        b := message[i]
        switch b {
        case '0' ..= '9':
        case ' ', '\t', '\n', '\r':
            pending_space = started
        case:
            if pending_space {
                hash = (hash ~ u64(' ')) * 0x100000001b3
                pending_space = false
            }
            started = true
            hash = (hash ~ u64(b)) * 0x100000001b3
        }
    }
    return hash
}

exit_code :: proc(result: Result) -> i32 {
    if len(result.errors) > 0 {
        return 2
    }
    return count_shown_findings(result.findings[:]) > 0 ? 1 : 0
}

// TODO-UPDATE-COMMENT: each stream is written in two parts when held-back findings are shown
// ---
// Any error means no result, so findings and counts are not written.
// fmt's writer procs drop io errors, so each stream is built in memory and written once.
@(require_results)
write_result :: proc(
    out, err: io.Writer,
    result: Result,
    cmd: Check_Command,
    color: Color = {},
) -> io.Error {
    o := strings.builder_make(context.allocator)
    defer strings.builder_destroy(&o)
    e := strings.builder_make(context.allocator)
    defer strings.builder_destroy(&e)
    held_out, held_err := render_result(&o, &e, result, cmd, color)
    io.write_string(err, strings.to_string(e)[:held_err]) or_return
    io.write_string(out, strings.to_string(o)[:held_out]) or_return
    io.write_string(err, strings.to_string(e)[held_err:]) or_return
    io.write_string(out, strings.to_string(o)[held_out:]) or_return
    return nil
}

@(private = "file")
render_result :: proc(
    out, err: ^strings.Builder,
    result: Result,
    cmd: Check_Command,
    color: Color,
) -> (
    held_out, held_err: u32,
) {
    for e in result.errors {
        write_styled(
            err,
            color.err,
            .Red,
            fmt.tprintf("odx: error: %s: %s", ERROR_CODES[e.code], e.message),
        )
        _, _ = strings.write_byte(err, '\n')
    }
    failed := len(result.errors) > 0
    total := cmd.pending ? u32(len(result.findings)) : count_shown_findings(result.findings[:])
    lines := result.findings[:total]
    if cmd.findings_max > 0 && cmd.findings_max < i64(total) {
        lines = lines[:cmd.findings_max]
    }
    if !failed {
        render_notes(err, result, cmd, u32(len(lines)), total, color.err)
    }
    // A run that ends in an error still says how often the compiler crashed.
    if result.compiler_retries > 0 {
        write_styled(err, color.err, .Dim, fmt.tprintf(RETRIES_LINE, result.compiler_retries))
    }
    return render_findings(out, err, result, cmd, lines, failed, color)
}

@(private = "file")
render_notes :: proc(
    err: ^strings.Builder,
    result: Result,
    cmd: Check_Command,
    printed, total: u32,
    colored: bool,
) {
    for note in result.notes {
        if cmd.pending || !note.held_back {
            write_styled(err, colored, .Dim, note.text)
            _, _ = strings.write_byte(err, '\n')
        }
    }
    if printed < total {
        write_styled(
            err,
            colored,
            .Dim,
            fmt.tprintf("odx: showing %d of %d findings", printed, total),
        )
        _, _ = strings.write_byte(err, '\n')
    }
}

@(private = "file")
render_findings :: proc(
    out, err: ^strings.Builder,
    result: Result,
    cmd: Check_Command,
    lines: []Finding,
    failed: bool,
    color: Color,
) -> (
    held_out, held_err: u32,
) {
    if !failed {
        render_finding_notes(err, lines, false, color.err)
    }
    if cmd.json || cmd.sarif {
        if !failed && cmd.pending {
            render_finding_notes(err, lines, true, color.err)
        }
        if cmd.sarif {
            render_sarif(out, result, cmd, failed)
        } else {
            render_json(out, result, cmd, failed)
        }
        return
    }
    if failed {
        return
    }
    return render_text(out, err, result, cmd, lines, color)
}

@(private = "file")
render_text :: proc(
    out, err: ^strings.Builder,
    result: Result,
    cmd: Check_Command,
    lines: []Finding,
    color: Color,
) -> (
    held_out, held_err: u32,
) {
    count := count_shown_findings(result.findings[:])
    shown := lines[:min(count, u32(len(lines)))]
    held := lines[len(shown):]
    for f in shown {
        render_finding_text(out, f, color.out)
    }
    if len(held) > 0 {
        held_out, held_err = u32(strings.builder_len(out^)), u32(strings.builder_len(err^))
        write_styled(err, color.err, .Dim, "odx: held-back findings:")
        _, _ = strings.write_byte(err, '\n')
        render_finding_notes(err, held, true, color.err)
        for f in held {
            render_finding_text(out, f, color.out)
        }
    }
    write_styled(
        out,
        color.out,
        .Green if count == 0 else .Red,
        fmt.tprintf(
            "odx: %d findings, %d ignored, %d pending, %d skipped (rules %d, odx %s, odin %s)",
            count,
            result.ignored,
            result.pending,
            result.skipped,
            result.rule_set,
            RELEASE,
            result.odin,
        ),
    )
    _, _ = strings.write_byte(out, '\n')
    if cmd.summary_line {
        fmt.sbprintf(
            out,
            "odx-summary findings=%d ignored=%d pending=%d skipped=%d rules=%d " +
            "release=%s odin=%s\n",
            count,
            result.ignored,
            result.pending,
            result.skipped,
            result.rule_set,
            RELEASE,
            result.odin,
        )
    }
    return
}

@(private = "file")
render_finding_notes :: proc(
    err: ^strings.Builder,
    findings: []Finding,
    held_back: bool,
    colored: bool,
) {
    for f in findings {
        if f.held_back == held_back && f.note != "" {
            write_styled(err, colored, .Dim, f.note)
            _, _ = strings.write_byte(err, '\n')
        }
    }
}

render_finding_text :: proc(out: ^strings.Builder, f: Finding, colored := false) {
    write_styled(out, colored, .Bold, fmt.tprintf("%s:%d:%d", f.path, f.line, f.col))
    _, _ = strings.write_string(out, ": ")
    write_styled(out, colored, .Yellow, RULES[f.rule].id)
    fmt.sbprintf(out, ": %s\n", f.message)
}

@(private = "file")
render_json :: proc(out: ^strings.Builder, result: Result, cmd: Check_Command, failed: bool) {
    fmt.sbprintf(out, `{{"version":%d,"findings":[`, JSON_VERSION)
    count := failed ? 0 : count_shown_findings(result.findings[:])
    written := 0
    for f in result.findings {
        if failed || (f.held_back && !cmd.pending) {
            continue
        }
        if written > 0 {
            _, _ = strings.write_byte(out, ',')
        }
        written += 1
        _, _ = strings.write_string(out, `{"path":`)
        render_json_string(out, f.path)
        fmt.sbprintf(
            out,
            `,"line":%d,"col":%d,"rule":"%s","message":`,
            f.line,
            f.col,
            RULES[f.rule].id,
        )
        render_json_string(out, f.message)
        if f.held_back {
            _, _ = strings.write_string(out, `,"held_back":true`)
        }
        _, _ = strings.write_string(out, `,"fix":`)
        render_json_string(out, RULES[f.rule].fix)
        _, _ = strings.write_byte(out, '}')
    }
    _, _ = strings.write_string(out, `],"errors":[`)
    for e, i in result.errors {
        if i > 0 {
            _, _ = strings.write_byte(out, ',')
        }
        fmt.sbprintf(out, `{{"code":"%s","message":`, ERROR_CODES[e.code])
        render_json_string(out, e.message)
        _, _ = strings.write_byte(out, '}')
    }
    ignored, pending, skipped := result.ignored, result.pending, result.skipped
    if failed {
        ignored, pending, skipped = 0, 0, 0
    }
    fmt.sbprintf(
        out,
        `],"summary":{{"findings":%d,"ignored":%d,"pending":%d,"skipped":%d,"rules":%d,` +
        `"release":"%s","odin":`,
        count,
        ignored,
        pending,
        skipped,
        result.rule_set,
        RELEASE,
    )
    render_json_string(out, result.odin)
    _, _ = strings.write_string(out, `,"targets":[`)
    for info, target in TARGETS {
        if target != min(Target) {
            _, _ = strings.write_byte(out, ',')
        }
        render_json_string(out, info.name)
    }
    _, _ = strings.write_string(out, "]}}\n")
}

@(private = "file")
render_sarif_results :: proc(
    out: ^strings.Builder,
    findings: []Finding,
    cmd: Check_Command,
    failed: bool,
) {
    written := 0
    for f in findings {
        if failed || (f.held_back && !cmd.pending) {
            continue
        }
        if written > 0 {
            _, _ = strings.write_byte(out, ',')
        }
        written += 1
        fmt.sbprintf(
            out,
            `{{"ruleId":"%s","ruleIndex":%d,"level":"error","message":{{"text":`,
            RULES[f.rule].id,
            u32(f.rule),
        )
        render_json_string(out, f.message)
        _, _ = strings.write_string(
            out,
            `},"locations":[{"physicalLocation":{"artifactLocation":{"uri":`,
        )
        render_json_string(out, f.path)
        fmt.sbprintf(
            out,
            `}},"region":{{"startLine":%d,"startColumn":%d}}}}}}],"partialFingerprints":` +
            `{{"odxFindingKey/v1":`,
            f.line,
            f.col,
        )
        render_json_string(out, f.key)
        _, _ = strings.write_byte(out, '}')
        if f.held_back {
            _, _ = strings.write_string(out, `,"properties":{"held_back":true}`)
        }
        _, _ = strings.write_byte(out, '}')
    }
}

@(private = "file")
render_sarif :: proc(out: ^strings.Builder, result: Result, cmd: Check_Command, failed: bool) {
    fmt.sbprintf(
        out,
        `{{"$schema":"%s","version":"2.1.0","runs":[{{"tool":{{"driver":` +
        `{{"name":"odx","version":"%s","rules":[`,
        SARIF_SCHEMA,
        RELEASE,
    )
    for info, rule in RULES {
        if rule != min(Rule) {
            _, _ = strings.write_byte(out, ',')
        }
        _, _ = strings.write_string(out, `{"id":`)
        render_json_string(out, info.id)
        _, _ = strings.write_string(out, `,"shortDescription":{"text":`)
        render_json_string(out, info.why)
        _, _ = strings.write_string(out, `},"help":{"text":`)
        render_json_string(out, info.fix)
        _, _ = strings.write_string(out, `}}`)
    }
    _, _ = strings.write_string(out, `]}},"results":[`)
    count := failed ? 0 : count_shown_findings(result.findings[:])
    assert(count <= u32(len(result.findings)))
    render_sarif_results(out, result.findings[:], cmd, failed)
    fmt.sbprintf(
        out,
        `],"invocations":[{{"executionSuccessful":%v,"toolExecutionNotifications":[`,
        !failed,
    )
    for e, i in result.errors {
        if i > 0 {
            _, _ = strings.write_byte(out, ',')
        }
        _, _ = strings.write_string(out, `{"level":"error","message":{"text":`)
        render_json_string(out, e.message)
        fmt.sbprintf(out, `}},"properties":{{"code":"%s"}}}}`, ERROR_CODES[e.code])
    }
    ignored, pending, skipped := result.ignored, result.pending, result.skipped
    if failed {
        ignored, pending, skipped = 0, 0, 0
    }
    fmt.sbprintf(
        out,
        `]}}],"properties":{{"findings":%d,"ignored":%d,"pending":%d,"skipped":%d,"rules":%d,` +
        `"odin":`,
        count,
        ignored,
        pending,
        skipped,
        result.rule_set,
    )
    render_json_string(out, result.odin)
    _, _ = strings.write_string(out, "}}]}\n")
}

render_json_string :: proc(out: ^strings.Builder, s: string) {
    _, _ = strings.write_byte(out, '"')
    for i in 0 ..< len(s) {
        b := s[i]
        switch b {
        case '"':
            _, _ = strings.write_string(out, `\"`)
        case '\\':
            _, _ = strings.write_string(out, `\\`)
        case '\n':
            _, _ = strings.write_string(out, `\n`)
        case '\r':
            _, _ = strings.write_string(out, `\r`)
        case '\t':
            _, _ = strings.write_string(out, `\t`)
        case 0 ..< 0x20:
            fmt.sbprintf(out, `\u%04x`, b)
        case:
            _, _ = strings.write_byte(out, b)
        }
    }
    _, _ = strings.write_byte(out, '"')
}
