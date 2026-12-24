package odx

import "base:runtime"
import "core:slice"
import "core:strconv"
import "core:strings"

Test_Site :: struct {
    file:      string,
    line:      u32,
    proc_name: string,
}

Test_Event_Kind :: enum u8 {
    Leak,
    Bad_Free,
    Test_Failure,
    Signal,
    Sanitizer,
    Timeout,
}

Test_Event :: struct {
    kind:    Test_Event_Kind,
    test:    string,
    site:    Test_Site,
    bytes:   u64,
    message: string,
    name:    string,
    fatal:   bool,
    rounded: bool,
}

Test_Failed :: struct {
    name:   string,
    reason: string,
}

Test_Run_Report :: struct {
    text:         string,
    events:       [dynamic]Test_Event,
    failing:      [dynamic]Test_Failed,
    seed:         u64,
    tests_run:    u32,
    tests_passed: u32,
    tests_failed: u32,
    finished:     bool,
    no_tests:     bool,
    has_seed:     bool,
    allocator:    runtime.Allocator,
}

Compile_Error :: struct {
    file:    string,
    line:    u32,
    col:     u32,
    message: string,
}

@(private = "file")
Test_Parser :: struct {
    report:  ^Test_Run_Report,
    block:   string,
    pending: i32,
}

@(private = "file")
SEED_PREFIX :: "The random seed sent to every test is: "

@(private = "file")
SIGNAL_PREFIX :: "Caught signal to stop test #"

@(private = "file")
SANITIZER_PREFIX :: "ERROR: AddressSanitizer: "

@(private = "file")
COMPILE_ERROR_MARK :: ") Error: "

parse_test_run :: proc(output: string, allocator: runtime.Allocator) -> (report: Test_Run_Report) {
    report.allocator = allocator
    report.text = strip_ansi(output, allocator)
    report.events = make([dynamic]Test_Event, allocator)
    report.failing = make([dynamic]Test_Failed, allocator)
    p := Test_Parser {
        report  = &report,
        pending = -1,
    }
    rest := report.text
    for line in strings.split_lines_iterator(&rest) {
        parse_run_line(&p, line)
    }
    sort_leaks(report.events[:])
    tie_failures(report.events[:], report.failing[:])
    return
}

destroy_test_run_report :: proc(report: ^Test_Run_Report) {
    delete(report.text, report.allocator)
    delete(report.events)
    delete(report.failing)
    report^ = {}
}

parse_compile_errors :: proc(text: string, allocator: runtime.Allocator) -> []Compile_Error {
    found := make([dynamic]Compile_Error, allocator)
    rest := text
    for line in strings.split_lines_iterator(&rest) {
        if err, ok := parse_compile_error_line(line); ok {
            _, _ = append(&found, err)
        }
    }
    return found[:]
}

strip_ansi :: proc(text: string, allocator: runtime.Allocator) -> string {
    out := make([dynamic]u8, 0, len(text), allocator)
    i := 0
    for i < len(text) {
        c := text[i]
        i += 1
        if c != 0x1b {
            _, _ = append(&out, c)
            continue
        }
        if i < len(text) && text[i] == '[' {
            i += 1
            for i < len(text) && text[i] >= 0x20 && text[i] <= 0x3f {
                i += 1
            }
            if i < len(text) && text[i] >= 0x40 && text[i] <= 0x7e {
                i += 1
            }
        }
    }
    assert(len(out) <= len(text))
    return string(out[:])
}

@(private = "file")
parse_run_line :: proc(p: ^Test_Parser, line: string) {
    trimmed := strings.trim_left_space(line)
    if strings.has_prefix(trimmed, "+++ ") {
        parse_memory_item(p, trimmed[len("+++ "):])
        return
    }
    p.block = ""
    switch {
    case strings.has_prefix(line, "["):
        parse_log_line(p, line)
    case strings.has_prefix(line, "=="):
        parse_sanitizer_header(p, line)
    case strings.has_prefix(line, "SUMMARY: AddressSanitizer: "):
        parse_sanitizer_summary(p, line[len("SUMMARY: AddressSanitizer: "):])
    case strings.has_prefix(line, "Finished "):
        parse_finished(p.report, line[len("Finished "):])
    case strings.has_prefix(line, " - "):
        parse_failing(p.report, line[len(" - "):])
    case line == "No tests to run.":
        p.report.no_tests = true
    }
}

@(private = "file")
parse_log_line :: proc(p: ^Test_Parser, line: string) {
    level, body, ok := split_log_prefix(line)
    if !ok {
        return
    }
    if test, found := memory_header_test(body); found {
        p.block = test
        return
    }
    switch {
    case strings.has_prefix(body, SEED_PREFIX):
        parse_seed(p.report, body[len(SEED_PREFIX):])
    case level != "ERROR" && level != "FATAL":
    case strings.has_prefix(body, SIGNAL_PREFIX):
        parse_signal(p.report, body[len(SIGNAL_PREFIX):], level == "FATAL")
    case strings.has_prefix(body, "["):
        parse_located_failure(p.report, body, level == "FATAL")
    }
}

@(private = "file")
split_log_prefix :: proc(line: string) -> (level, body: string, ok: bool) {
    end := strings.index_byte(line, ']')
    if end < 0 {
        return
    }
    name := strings.trim_space(line[1:end])
    switch name {
    case "DEBUG", "INFO", "WARN", "ERROR", "FATAL":
    case:
        return
    }
    rest := line[end + 1:]
    if !strings.has_prefix(rest, " --- ") {
        return
    }
    return name, skip_timestamp(rest[len(" --- "):]), true
}

@(private = "file")
skip_timestamp :: proc(body: string) -> string {
    if !strings.has_prefix(body, "[") {
        return body
    }
    end := strings.index_byte(body, ']')
    if end < 2 {
        return body
    }
    for c in body[1:end] {
        if !strings.contains_rune("0123456789-: ", c) {
            return body
        }
    }
    return strings.trim_prefix(body[end + 1:], " ")
}

@(private = "file")
memory_header_test :: proc(body: string) -> (test: string, ok: bool) {
    if !strings.has_prefix(body, "<") {
        return
    }
    at := strings.last_index(body, ") :: ")
    if at < 0 {
        return
    }
    name := strings.trim_space(body[at + len(") :: "):])
    if name == "" || name[0] == '[' {
        return
    }
    return name, true
}

@(private = "file")
parse_seed :: proc(report: ^Test_Run_Report, rest: string) {
    digits := leading_digits(rest)
    if seed, ok := strconv.parse_u64(digits); ok {
        report.seed = seed
        report.has_seed = true
    }
}

@(private = "file")
parse_signal :: proc(report: ^Test_Run_Report, rest: string, fatal: bool) {
    index := leading_digits(rest)
    after := rest[len(index):]
    if index == "" || !strings.has_prefix(after, " ") {
        return
    }
    sep := strings.index(after, " for: ")
    if sep < 1 {
        return
    }
    test := after[1:sep]
    name := strings.trim_suffix(strings.trim_space(after[sep + len(" for: "):]), ".")
    if test == "" || name == "" {
        return
    }
    _, _ = append(
        &report.events,
        Test_Event{kind = .Signal, test = test, name = name, fatal = fatal},
    )
}

@(private = "file")
parse_located_failure :: proc(report: ^Test_Run_Report, body: string, fatal: bool) {
    end := strings.index_byte(body, ']')
    if end < 0 {
        return
    }
    site, ok := parse_site(body[1:end])
    if !ok {
        return
    }
    message := strings.trim_prefix(body[end + 1:], " ")
    if strings.has_prefix(message, "Memory failure in `") {
        return
    }
    kind := Test_Event_Kind.Test_Failure
    if strings.has_prefix(message, "Test timed out after ") {
        kind = .Timeout
    }
    _, _ = append(
        &report.events,
        Test_Event{kind = kind, site = site, message = message, fatal = fatal},
    )
}

@(private = "file")
parse_site :: proc(text: string) -> (site: Test_Site, ok: bool) {
    colon := strings.index_byte(text, ':')
    if colon <= 0 {
        return
    }
    rest := text[colon + 1:]
    digits := leading_digits(rest)
    line, parsed := strconv.parse_int(digits)
    if !parsed || u64(line) > u64(max(u32)) {
        return
    }
    tail := rest[len(digits):]
    proc_name: string
    switch {
    case tail == "":
    case strings.has_prefix(tail, ":"):
        proc_name = strings.trim_suffix(tail[1:], "()")
    case:
        return
    }
    return Test_Site{text[:colon], u32(line), proc_name}, true
}

@(private = "file")
parse_memory_item :: proc(p: ^Test_Parser, item: string) {
    kind: Test_Event_Kind
    bytes: u64
    switch {
    case strings.has_prefix(item, "leak"):
        size, ok := parse_size(strings.trim_left_space(item[len("leak"):]))
        if !ok {
            return
        }
        kind, bytes = .Leak, size
    case strings.has_prefix(item, "bad free"):
        kind = .Bad_Free
    case:
        return
    }
    open := strings.last_index_byte(item, '[')
    close := strings.last_index_byte(item, ']')
    if open < 0 || close < open {
        return
    }
    if site, ok := parse_site(item[open + 1:close]); ok {
        _, _ = append(
            &p.report.events,
            Test_Event{kind = kind, test = p.block, site = site, bytes = bytes},
        )
    }
}

@(private = "file")
parse_size :: proc(text: string) -> (bytes: u64, ok: bool) {
    n := 0
    for n < len(text) && (text[n] == '.' || (text[n] >= '0' && text[n] <= '9')) {
        n += 1
    }
    assert(n <= len(text))
    value, parsed := strconv.parse_f64(text[:n])
    if !parsed {
        return
    }
    unit, _, _ := strings.partition(text[n:], " ")
    scale: f64
    switch unit {
    case "B":
        scale = 1
    case "KiB":
        scale = 1 << 10
    case "MiB":
        scale = 1 << 20
    case "GiB":
        scale = 1 << 30
    case "TiB":
        scale = 1 << 40
    case:
        return
    }
    return u64(value * scale + 0.5), true
}

@(private = "file")
parse_sanitizer_header :: proc(p: ^Test_Parser, line: string) {
    assert(len(line) >= len("=="))
    rest := line[len("=="):]
    rest = rest[len(leading_digits(rest)):]
    if !strings.has_prefix(rest, "==" + SANITIZER_PREFIX) {
        return
    }
    kind, _, _ := strings.partition(rest[len("==" + SANITIZER_PREFIX):], " ")
    if kind == "" {
        return
    }
    _, _ = append(&p.report.events, Test_Event{kind = .Sanitizer, name = kind})
    p.pending = i32(len(p.report.events)) - 1
}

@(private = "file")
parse_sanitizer_summary :: proc(p: ^Test_Parser, rest: string) {
    if p.pending < 0 {
        return
    }
    assert(p.pending < i32(len(p.report.events)))
    kind, _, after := strings.partition(rest, " ")
    loc, _, tail := strings.partition(after, " ")
    colon := strings.last_index_byte(loc, ':')
    if kind != p.report.events[p.pending].name || colon <= 0 || !strings.has_prefix(tail, "in ") {
        return
    }
    line, ok := strconv.parse_int(loc[colon + 1:])
    if !ok || u64(line) > u64(max(u32)) {
        return
    }
    p.report.events[p.pending].site = Test_Site{loc[:colon], u32(line), tail[len("in "):]}
    p.pending = -1
}

@(private = "file")
parse_finished :: proc(report: ^Test_Run_Report, rest: string) {
    count := leading_digits(rest)
    run, ok := strconv.parse_int(count)
    if !ok || u64(run) > u64(max(u32)) {
        return
    }
    after := rest[len(count):]
    switch {
    case strings.has_prefix(after, " test in "):
        after = after[len(" test in "):]
    case strings.has_prefix(after, " tests in "):
        after = after[len(" tests in "):]
    case:
        return
    }
    dot := strings.index(after, ". ")
    if dot <= 0 {
        return
    }
    assert(dot + 2 <= len(after))
    failed, known := failed_count(
        strings.trim_suffix(strings.trim_space(after[dot + 2:]), "."),
        u32(run),
    )
    if !known {
        return
    }
    report.finished = true
    report.tests_run = u32(run)
    report.tests_failed = failed
    report.tests_passed = u32(run) - failed
}

@(private = "file")
failed_count :: proc(verdict: string, run: u32) -> (failed: u32, ok: bool) {
    switch verdict {
    case "The test was successful", "All tests were successful":
        return 0, true
    case "The test failed", "All tests failed":
        return run, true
    }
    digits := leading_digits(verdict)
    tail := verdict[len(digits):]
    if tail != " test failed" && tail != " tests failed" {
        return
    }
    count, parsed := strconv.parse_int(digits)
    return u32(count), parsed && u64(count) <= u64(run)
}

@(private = "file")
parse_failing :: proc(report: ^Test_Run_Report, rest: string) {
    tab := strings.index_byte(rest, '\t')
    if !report.finished || tab < 0 {
        return
    }
    name := strings.trim_space(rest[:tab])
    if name == "" || strings.contains_rune(name, ' ') {
        return
    }
    _, _ = append(&report.failing, Test_Failed{name, rest[tab + 1:]})
}

@(private = "file")
sort_leaks :: proc(events: []Test_Event) {
    start := 0
    for start < len(events) {
        if events[start].kind != .Leak {
            start += 1
            continue
        }
        end := start
        for end < len(events) &&
            events[end].kind == .Leak &&
            events[end].test == events[start].test {
            end += 1
        }
        assert(end > start)
        slice.sort_by(events[start:end], leak_less)
        start = end
    }
}

@(private = "file")
leak_less :: proc(a, b: Test_Event) -> bool {
    switch {
    case a.site.file != b.site.file:
        return a.site.file < b.site.file
    case a.site.line != b.site.line:
        return a.site.line < b.site.line
    case a.site.proc_name != b.site.proc_name:
        return a.site.proc_name < b.site.proc_name
    }
    return a.bytes < b.bytes
}

@(private = "file")
tie_failures :: proc(events: []Test_Event, failing: []Test_Failed) {
    for &event in events {
        if event.test == "" && (event.kind == .Test_Failure || event.kind == .Timeout) {
            event.test = unique_reason_owner(failing, event.message)
        }
    }
}

@(private = "file")
unique_reason_owner :: proc(failing: []Test_Failed, reason: string) -> (name: string) {
    for f in failing {
        if f.reason != reason {
            continue
        }
        if name != "" {
            return ""
        }
        name = f.name
    }
    return
}

@(private = "file")
parse_compile_error_line :: proc(line: string) -> (err: Compile_Error, ok: bool) {
    mark := strings.index(line, COMPILE_ERROR_MARK)
    if mark < 0 || strings.has_prefix(line, "[") {
        return
    }
    open := strings.last_index_byte(line[:mark], '(')
    if open <= 0 {
        return
    }
    assert(open < mark)
    row_text, _, col_text := strings.partition(line[open + 1:mark], ":")
    row, row_ok := strconv.parse_int(row_text)
    col, col_ok := strconv.parse_int(col_text)
    if !row_ok || !col_ok || u64(row) > u64(max(u32)) || u64(col) > u64(max(u32)) {
        return
    }
    message := strings.trim_space(line[mark + len(COMPILE_ERROR_MARK):])
    return Compile_Error{line[:open], u32(row), u32(col), message}, true
}

@(private = "file")
leading_digits :: proc(s: string) -> string {
    n := 0
    for n < len(s) && s[n] >= '0' && s[n] <= '9' {
        n += 1
    }
    return s[:n]
}
