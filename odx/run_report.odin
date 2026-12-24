package odx

import "base:runtime"
import "core:fmt"
import "core:slice"
import "core:strconv"
import "core:strings"

RUN_REPORT_HEADER :: "odx-run-report 1"

Run_Exit :: enum u8 {
    Normal,
    Exit,
    Panic,
    Signal,
}

@(rodata)
RUN_EXIT_NAMES := [Run_Exit]string {
    .Normal = "normal",
    .Exit   = "exit",
    .Panic  = "panic",
    .Signal = "signal",
}

Run_Site :: struct {
    file:      string,
    line:      u32,
    col:       u32,
    proc_name: string,
}

Run_Leak :: struct {
    site:  Run_Site,
    bytes: u64,
}

Run_Report :: struct {
    exit:      Run_Exit,
    peak:      u64,
    allocs:    u64,
    leaks:     [dynamic]Run_Leak,
    bad_frees: [dynamic]Run_Site,
}

Run_Anchor :: struct {
    path: string,
    line: u32,
    col:  u32,
}

@(require_results)
parse_run_report :: proc(
    text: string,
    allocator: runtime.Allocator,
) -> (
    report: Run_Report,
    ok: bool,
) {
    report.leaks = make([dynamic]Run_Leak, allocator)
    report.bad_frees = make([dynamic]Run_Site, allocator)
    rest := text
    header, _ := strings.split_lines_iterator(&rest)
    if header != RUN_REPORT_HEADER {
        return
    }
    singles: [3]u32
    for line in strings.split_lines_iterator(&rest) {
        if line == "end" {
            return report, singles == {1, 1, 1} && strings.trim_space(rest) == ""
        }
        fields := strings.split(line, "\t", context.temp_allocator)
        if !read_run_line(&report, fields, &singles) {
            return
        }
    }
    return
}

@(private = "file")
read_run_line :: proc(report: ^Run_Report, fields: []string, singles: ^[3]u32) -> bool {
    assert(len(fields) > 0)
    switch fields[0] {
    case "exit":
        singles[0] += 1
        return len(fields) == 2 && read_exit(fields[1], &report.exit)
    case "peak":
        singles[1] += 1
        return len(fields) == 2 && read_count(fields[1], &report.peak)
    case "allocs":
        singles[2] += 1
        return len(fields) == 2 && read_count(fields[1], &report.allocs)
    case "leak":
        leak: Run_Leak
        if len(fields) != 6 ||
           !read_site(fields[1:5], &leak.site) ||
           !read_count(fields[5], &leak.bytes) {
            return false
        }
        _, _ = append(&report.leaks, leak)
        return true
    case "badfree":
        site: Run_Site
        if len(fields) != 5 || !read_site(fields[1:5], &site) {
            return false
        }
        _, _ = append(&report.bad_frees, site)
        return true
    }
    return false
}

@(private = "file")
read_exit :: proc(text: string, into: ^Run_Exit) -> bool {
    for name, kind in RUN_EXIT_NAMES {
        if name == text {
            into^ = kind
            return true
        }
    }
    return false
}

@(private = "file")
read_count :: proc(text: string, into: ^$T) -> bool {
    n, ok := strconv.parse_int(text, 10)
    into^ = T(n)
    return ok && n >= 0 && u64(n) <= u64(max(T))
}

@(private = "file")
read_site :: proc(fields: []string, site: ^Run_Site) -> bool {
    site.file, site.proc_name = fields[0], fields[3]
    return read_count(fields[1], &site.line) && read_count(fields[2], &site.col)
}

@(private = "file")
run_site_finding :: proc(
    site: Run_Site,
    root: string,
    anchor: Run_Anchor,
    rule: Rule,
    what: string,
    allocator: runtime.Allocator,
) -> Finding {
    finding := Finding {
        rule = rule,
    }
    prefix := fmt.tprintf("%s/", root)
    if strings.has_prefix(site.file, prefix) {
        finding.path = site.file[len(prefix):]
        finding.line, finding.col = site.line, site.col
        finding.message = what
        return finding
    }
    finding.path = anchor.path
    finding.line, finding.col = anchor.line, anchor.col
    finding.message = fmt.aprintf(
        "%s (%s %s:%d:%d)",
        what,
        "at" if rule == .Bad_Free else "allocated at",
        site.file,
        site.line,
        site.col,
        allocator = allocator,
    )
    return finding
}

add_run_findings :: proc(
    result: ^Result,
    packages: []Package,
    pkg: ^Package,
    report: Run_Report,
    root: string,
    anchor: Run_Anchor,
    allocator: runtime.Allocator,
) {
    for site in report.bad_frees {
        what := fmt.aprintf("bad free in `%s`", site.proc_name, allocator = allocator)
        finding := run_site_finding(site, root, anchor, .Bad_Free, what, allocator)
        add_rule_finding(result, site_owner(packages, finding.path, pkg), finding)
    }
    if report.exit == .Panic || report.exit == .Signal {
        return
    }
    leaks := slice.clone(report.leaks[:], context.temp_allocator)
    slice.sort_by(leaks, proc(a, b: Run_Leak) -> bool {return run_site_less(a.site, b.site)})
    for first := 0; first < len(leaks); {
        bytes, end := u64(0), first
        for end < len(leaks) && leaks[end].site == leaks[first].site {
            bytes += leaks[end].bytes
            end += 1
        }
        assert(end > first)
        site := leaks[first].site
        what := fmt.aprintf(
            "%d %s leaked by `%s` when the program ended",
            bytes,
            "byte" if bytes == 1 else "bytes",
            site.proc_name,
            allocator = allocator,
        )
        finding := run_site_finding(site, root, anchor, .Memory_Leak, what, allocator)
        add_rule_finding(result, site_owner(packages, finding.path, pkg), finding)
        first = end
    }
}

@(private = "file")
site_owner :: proc(packages: []Package, path: string, fallback: ^Package) -> ^Package {
    dir := package_dir(path)
    for &p in packages {
        if p.dir == dir {
            return &p
        }
    }
    return fallback
}

@(private = "file")
run_site_less :: proc(a, b: Run_Site) -> bool {
    switch {
    case a.file != b.file:
        return a.file < b.file
    case a.line != b.line:
        return a.line < b.line
    case a.col != b.col:
        return a.col < b.col
    }
    return a.proc_name < b.proc_name
}

add_sanitizer_finding :: proc(
    result: ^Result,
    pkg: ^Package,
    log: string,
    anchor: Run_Anchor,
    allocator: runtime.Allocator,
) -> (
    found: bool,
) {
    report := parse_test_run(log, allocator)
    for event in report.events {
        if event.kind != .Sanitizer {
            continue
        }
        finding := Finding {
            path = anchor.path,
            line = anchor.line,
            col  = anchor.col,
            rule = .Address_Sanitizer,
        }
        outside := ""
        if path := site_path(pkg^, event.site.file, ""); path != "" {
            finding.path, finding.line, finding.col = path, event.site.line, 1
        } else if event.site.file != "" {
            outside = fmt.aprintf(
                " (at %s:%d)",
                event.site.file,
                event.site.line,
                allocator = allocator,
            )
        }
        finding.message = fmt.aprintf(
            "%s; the sanitizer stops the program%s",
            sanitizer_what(event, allocator),
            outside,
            allocator = allocator,
        )
        add_rule_finding(result, pkg, finding)
        found = true
    }
    return
}

@(require_results)
read_program_death :: proc(
    dir: string,
    status: Child_Status,
    sanitized: bool,
    added: []Finding,
    allocator: runtime.Allocator,
) -> string {
    signaled, died := status.(Signaled)
    if !died || sanitized {
        return ""
    }
    for finding in added {
        if !finding.held_back {
            return ""
        }
    }
    return fmt.aprintf(
        "running '%s' died by signal %d",
        dir,
        signaled.signal,
        allocator = allocator,
    )
}

add_run_notes :: proc(
    result: ^Result,
    report: Run_Report,
    status: Child_Status,
    allocator: runtime.Allocator,
) {
    if exited, ok := status.(Exited); ok && exited.code != 0 {
        text := fmt.aprintf("odx: the program exited %d", exited.code, allocator = allocator)
        _, _ = append(&result.notes, Note{text = text})
    }
    if report.exit == .Panic || report.exit == .Signal {
        text := fmt.aprintf(
            "odx: the program ended by a %s, so live allocations are not reported as leaks",
            RUN_EXIT_NAMES[report.exit],
            allocator = allocator,
        )
        _, _ = append(&result.notes, Note{text = text})
    }
    text := fmt.aprintf(
        "odx: peak %d bytes, %d allocations",
        report.peak,
        report.allocs,
        allocator = allocator,
    )
    _, _ = append(&result.notes, Note{text = text})
}
