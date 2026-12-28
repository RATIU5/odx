package odx

import "base:runtime"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:time"

TEST_TIMEOUT :: 120 * time.Second

NO_TESTS_LINE :: "odx: no package has tests"

@(private = "file")
NO_TEST_PROCS_OUTPUT :: "Cannot test package; no procedures with @(test) attribute found."

Test_Run :: struct {
    report:        Test_Run_Report,
    error:         string,
    timed_out:     bool,
    no_test_procs: bool,
}

@(require_results)
select_test_packages :: proc(packages: []Package, allocator: runtime.Allocator) -> []u32 {
    selected := make([dynamic]u32, allocator)
    for pkg, i in packages {
        if _, compiled := pkg.compile.(Compiled); compiled && first_test_file(pkg) != "" {
            _, _ = append(&selected, u32(i))
        }
    }
    return selected[:]
}

@(private = "file")
first_test_file :: proc(pkg: Package) -> string {
    for file in pkg.files {
        if !file.parsed || file.targets == {} {
            continue
        }
        for decl in file.ir.decls {
            if decl.is_test {
                return file.path
            }
        }
    }
    return ""
}

@(require_results)
test_command :: proc(
    odin, dir, out: string,
    config: Config,
    sanitize: bool,
    allocator: runtime.Allocator,
) -> []string {
    context.allocator = allocator
    args := make([dynamic]string, allocator)
    _, _ = append(
        &args,
        odin,
        "test",
        dir,
        fmt.aprintf("-out:%s", out, allocator = allocator),
        "-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true",
        "-debug",
        "-vet-nil-deref",
        "-vet-uninitialized",
        "-ignore-unused-defineables",
    )
    if sanitize {
        _, _ = append(&args, "-sanitize:address")
    }
    for c in config.collections {
        _, _ = append(
            &args,
            fmt.aprintf("-collection:%s=%s", c.name, c.path, allocator = allocator),
        )
    }
    for d in config.defines {
        _, _ = append(&args, fmt.aprintf("-define:%s=%s", d.name, d.value, allocator = allocator))
    }
    return args[:]
}

read_test_end :: proc(
    end: Child_End,
    allocator: runtime.Allocator,
) -> (
    run: Test_Run,
    stop: bool,
) {
    switch {
    case end.error != "":
        run.error = end.error
        return
    case end.timed_out:
        run.timed_out = true
        return
    }
    text := strings.concatenate({end.captured[.Stdout], end.captured[.Stderr]}, allocator)
    run.report = parse_test_run(text, allocator)
    if has_sanitizer_event(run.report) {
        return
    }
    reported := run.report.finished || run.report.no_tests
    switch status in end.status {
    case Signaled:
        run.error = fmt.aprintf("died by signal %d", status.signal, allocator = allocator)
    case Exited:
        if reported && (status.code == 0 || status.code == 1 && run.report.tests_failed > 0) {
            return
        }
        if reported {
            run.error = fmt.aprintf(
                "exited %d after its test result",
                status.code,
                allocator = allocator,
            )
            return
        }
        output := strings.trim_right(run.report.text, "\r\n")
        if status.code == 1 && strings.has_suffix(output, NO_TEST_PROCS_OUTPUT) {
            run.no_test_procs = true
            return
        }
        b := strings.builder_make(allocator)
        fmt.sbprintf(&b, "exited %d without a test result", status.code)
        write_output_head(&b, run.report.text)
        run.error = strings.to_string(b)
    }
    return
}

@(private = "file")
has_sanitizer_event :: proc(report: Test_Run_Report) -> bool {
    for event in report.events {
        if event.kind == .Sanitizer {
            return true
        }
    }
    return false
}

write_output_head :: proc(b: ^strings.Builder, output: string) {
    text := strings.trim_right(output, "\r\n")
    if text == "" {
        _, _ = strings.write_string(b, "; its output was empty")
        return
    }
    lines := strings.split_lines(text, context.temp_allocator)
    shown := min(len(lines), STDERR_LINES_SHOWN)
    if shown < len(lines) {
        fmt.sbprintf(b, "; the first %d of its %d lines:", shown, len(lines))
    } else {
        _, _ = strings.write_string(b, "; its output:")
    }
    for line in lines[:shown] {
        fmt.sbprintf(b, "\n\t%s", line)
    }
}

@(private = "file")
add_test_timeout :: proc(
    result: ^Result,
    pkg: ^Package,
    fallback: string,
    timeout: time.Duration,
    allocator: runtime.Allocator,
) {
    b := strings.builder_make(allocator)
    _, _ = strings.write_string(&b, "the package's tests ")
    write_timeout(&b, timeout)
    add_rule_finding(
        result,
        pkg,
        Finding {
            path = fallback,
            line = 1,
            col = 1,
            rule = .Test_Timeout,
            message = strings.to_string(b),
        },
    )
}

add_test_findings :: proc(
    result: ^Result,
    packages: []Package,
    pkg: ^Package,
    run: Test_Run,
    root: string,
    timeout: time.Duration,
    allocator: runtime.Allocator,
) {
    fallback := first_test_file(pkg^)
    if run.timed_out {
        add_test_timeout(result, pkg, fallback, timeout, allocator)
        return
    }
    report := run.report
    added := 0
    for rest := report.events[:]; len(rest) > 0; {
        event, count := sum_leaks_at_site(rest)
        finding, owner := test_event_finding(packages, root, event, fallback, allocator)
        add_rule_finding(result, pkg if owner == nil else owner, finding)
        added += 1
        rest = rest[count:]
    }
    for failed in report.failing {
        if !has_event_for(report.events[:], failed) {
            message := fmt.aprintf(
                "%s failed: %s",
                test_label(failed.name),
                failed.reason,
                allocator = allocator,
            )
            add_rule_finding(
                result,
                pkg,
                Finding {
                    path = fallback,
                    line = 1,
                    col = 1,
                    rule = .Test_Failed,
                    message = message,
                },
            )
            added += 1
        }
    }
    if added == 0 && report.tests_failed > 0 {
        message := fmt.aprintf(
            "%d of %d tests failed",
            report.tests_failed,
            report.tests_run,
            allocator = allocator,
        )
        add_rule_finding(
            result,
            pkg,
            Finding{path = fallback, line = 1, col = 1, rule = .Test_Failed, message = message},
        )
        added += 1
    }
    if added > 0 && report.has_seed {
        dir :=
            root if pkg.dir == "." else fmt.aprintf("%s/%s", root, pkg.dir, allocator = allocator)
        text := fmt.aprintf(
            "odx: random seed %d; rerun a package with: odin test %s " +
            "-define:ODIN_TEST_RANDOM_SEED=%d -define:ODIN_TEST_THREADS=1",
            report.seed,
            dir,
            report.seed,
            allocator = allocator,
        )
        _, _ = append(&result.notes, Note{text, pkg.status == .Pending})
    }
}

@(private = "file")
sum_leaks_at_site :: proc(events: []Test_Event) -> (sum: Test_Event, count: u32) {
    assert(len(events) > 0)
    sum, count = events[0], 1
    if sum.kind != .Leak {
        return
    }
    for next in events[1:] {
        if next.kind != .Leak || next.test != sum.test || next.site != sum.site {
            break
        }
        sum.bytes += next.bytes
        count += 1
    }
    sum.rounded = events[count - 1].bytes >= 1 << 10
    return
}

@(private = "file")
has_event_for :: proc(events: []Test_Event, failed: Test_Failed) -> bool {
    for e in events {
        if e.test == failed.name || (e.test == "" && e.message == failed.reason) {
            return true
        }
    }
    return false
}

@(private = "file")
test_label :: proc(name: string) -> string {
    return fmt.tprintf("test `%s`", name) if name != "" else "a test"
}

@(private = "file")
test_event_message :: proc(
    event: Test_Event,
    allocator: runtime.Allocator,
) -> (
    rule: Rule,
    message: string,
) {
    label := test_label(event.test)
    switch event.kind {
    case .Leak:
        about := "about " if event.rounded else ""
        message = fmt.aprintf(
            "%s%dB leaked in %s",
            about,
            event.bytes,
            label,
            allocator = allocator,
        )
        rule = .Memory_Leak
    case .Bad_Free:
        message = fmt.aprintf("bad free in %s", label, allocator = allocator)
        rule = .Bad_Free
    case .Test_Failure, .Timeout:
        message = fmt.aprintf("%s failed: %s", label, event.message, allocator = allocator)
        rule = .Test_Failed
    case .Signal:
        message = fmt.aprintf(
            "%s crashed with %s",
            label,
            signal_name(event.name),
            allocator = allocator,
        )
        rule = .Test_Failed
    case .Sanitizer:
        message = fmt.aprintf(
            "%s; the sanitizer stops the whole test run, so the other tests did not run",
            sanitizer_what(event, allocator),
            allocator = allocator,
        )
        rule = .Address_Sanitizer
    }
    return
}

@(private = "file")
test_event_finding :: proc(
    packages: []Package,
    root: string,
    event: Test_Event,
    fallback: string,
    allocator: runtime.Allocator,
) -> (
    finding: Finding,
    owner: ^Package,
) {
    rule, message := test_event_message(event, allocator)
    path, line := fallback, u32(1)
    if event.site.file != "" {
        found, found_path := locate_site(packages, root, event.site)
        if found != nil {
            owner, path, line = found, found_path, event.site.line
        } else {
            message = fmt.aprintf(
                "%s (%s %s:%d)",
                message,
                "allocated at" if rule == .Memory_Leak else "at",
                event.site.file,
                event.site.line,
                allocator = allocator,
            )
        }
    }
    return Finding{path = path, line = line, col = 1, rule = rule, message = message}, owner
}

@(private = "file")
locate_site :: proc(
    packages: []Package,
    root: string,
    site: Test_Site,
) -> (
    owner: ^Package,
    path: string,
) {
    full := strings.contains_rune(site.file, '/')
    relative := strings.trim_prefix(site.file, fmt.tprintf("%s/", root))
    matches := 0
    for &pkg in packages {
        for file in pkg.files {
            named := file.path == relative if full else os.base(file.path) == site.file
            if named && file.targets != {} && proc_spans_site(file, site) {
                owner, path = &pkg, file.path
                matches += 1
            }
        }
    }
    if matches != 1 {
        return nil, ""
    }
    return
}

@(private = "file")
proc_spans_site :: proc(file: Source_File, site: Test_Site) -> bool {
    outer, _, _ := strings.partition(site.proc_name, "$")
    name := outer[strings.last_index_byte(outer, ':') + 1:]
    for decl in file.ir.decls {
        if decl.kind != .Proc || site.line < decl.first_line || site.line > decl.last_line {
            continue
        }
        if name == "" || decl.name == name || decl_declares(file.ir, decl, name) {
            return true
        }
    }
    return false
}

@(private = "file")
decl_declares :: proc(ir: IR_File, decl: IR_Decl, name: string) -> bool {
    for item in ir.items[decl.first_item:][:decl.item_count] {
        if item.kind == .Declared && item.name == name {
            return true
        }
    }
    return false
}

sanitizer_what :: proc(event: Test_Event, allocator: runtime.Allocator) -> string {
    in_proc := ""
    if event.site.proc_name != "" {
        in_proc = fmt.aprintf(" in `%s`", event.site.proc_name, allocator = allocator)
    }
    return fmt.aprintf("AddressSanitizer: %s%s", event.name, in_proc, allocator = allocator)
}

site_path :: proc(pkg: Package, site_file, fallback: string) -> string {
    for file in pkg.files {
        if os.base(file.path) == site_file {
            return file.path
        }
    }
    return fallback
}

@(private = "file")
signal_name :: proc(reason: string) -> string {
    switch reason {
    case "Segmentation_Fault":
        return "SIGSEGV"
    case "Arithmetic_Error":
        return "SIGFPE"
    case "Illegal_Instruction":
        return "SIGILL"
    case "Unhandled_Trap":
        return "SIGTRAP"
    }
    return reason
}

settle_test_runs :: proc(
    packages: []Package,
    selected: []u32,
    runs: []Test_Run,
    root: string,
    timeout: time.Duration,
    result: ^Result,
    allocator: runtime.Allocator,
) {
    for run, i in runs {
        if run.error != "" {
            message := fmt.aprintf(
                "testing '%s' %s",
                packages[selected[i]].dir,
                run.error,
                allocator = allocator,
            )
            _, _ = append(&result.errors, Error{.Compiler_Output, message})
            return
        }
    }
    for run, i in runs {
        pkg := &packages[selected[i]]
        if run.no_test_procs {
            text := fmt.aprintf(
                "odx: not tested %s: no @(test) procedure compiles on this host",
                pkg.dir,
                allocator = allocator,
            )
            _, _ = append(&result.notes, Note{text = text})
            continue
        }
        add_test_findings(result, packages, pkg, run, root, timeout, allocator)
    }
}

settle_sanitizer_plan :: proc(
    plan: Sanitizer_Plan,
    config: Config,
    result: ^Result,
    allocator: runtime.Allocator,
    note_to: ^os.File = os.stderr,
) -> (
    go_on: bool,
) {
    if error, found := skipped_sanitizer_error(plan, config, allocator); found {
        _, _ = append(&result.errors, error)
        return false
    }
    if plan.note != "" {
        _, err := os.write_string(note_to, plan.note)
        if err != nil {
            message := fmt.aprintf(
                "cannot write the sanitizer note, so no tests ran: %v",
                err,
                allocator = allocator,
            )
            _, _ = append(&result.errors, Error{.Sanitizer_Skipped, message})
            return false
        }
    }
    return true
}

run_tests :: proc(
    odin, root: string,
    config: Config,
    packages: []Package,
    result: ^Result,
    allocator: runtime.Allocator,
) -> (
    note_err: os.Error,
) {
    selected := select_test_packages(packages, allocator)
    if len(selected) == 0 {
        _, _ = append(&result.notes, Note{text = NO_TESTS_LINE})
        return
    }
    odx_path, exe_err := os.get_executable_path(allocator)
    if exe_err != nil {
        message := fmt.aprintf(
            "odx can't find its own executable to run the tests: %s",
            os.error_string(exe_err),
            allocator = allocator,
        )
        _, _ = append(&result.errors, Error{.Compiler_Output, message})
        return
    }
    out_dir, binary_dir, dir_err := make_build_dir("odx-test-*", allocator)
    if dir_err != nil {
        message := fmt.aprintf(
            "odx can't make a directory for the test binaries: %s",
            os.error_string(dir_err),
            allocator = allocator,
        )
        _, _ = append(&result.errors, Error{.Compiler_Output, message})
        return
    }
    defer _ = os.remove_all(out_dir)

    plan := plan_sanitizer(odin, odx_path, out_dir, allocator)
    if plan.error != "" {
        _, _ = append(&result.errors, Error{.Compiler_Output, plan.error})
        return
    }
    if !settle_sanitizer_plan(plan, config, result, allocator) {
        return
    }

    work: virtual.Arena
    arena_init_or_die(&work)
    defer virtual.arena_destroy(&work)
    scratch := virtual.arena_allocator(&work)
    budget: Child_Budget
    init_child_budget(&budget, worker_count())
    pool_config := Pool_Config(Test_Run) {
        commands    = make([][]string, len(selected), scratch),
        working_dir = root,
        captured    = {.Stdout, .Stderr},
        group       = true,
        read        = read_test_end,
        timeout     = debug_timeout("ODX_TEST_TIMEOUT_MS", TEST_TIMEOUT),
        budget      = &budget,
    }
    for index, i in selected {
        assert(index < u32(len(packages)))
        dir := root
        if packages[index].dir != "." {
            dir = fmt.aprintf("%s/%s", root, packages[index].dir, allocator = scratch)
        }
        out := fmt.aprintf("%s/%d", binary_dir, i, allocator = scratch)
        command := test_command(odin, dir, out, config, plan.enabled, scratch)
        pool_config.commands[i] = group_command(odx_path, command, scratch)
    }
    pool: Pool(Test_Run)
    start_pool(&pool, pool_config, scratch)
    join_pool(&pool)
    defer destroy_pool(&pool)
    assert(len(pool.runs) == len(selected))
    if stop_requested() {
        return
    }
    settle_test_runs(packages, selected, pool.runs, root, pool.config.timeout, result, allocator)
    return
}
