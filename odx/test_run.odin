package odx

import "base:runtime"
import "core:c/libc"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:time"

TEST_TIMEOUT :: 120 * time.Second

NO_TESTS_LINE :: "odx: no package has tests"

Test_Run :: struct {
    report:    Test_Run_Report,
    error:     string,
    timed_out: bool,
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
    if run.report.finished || run.report.no_tests || has_sanitizer_event(run.report) {
        return
    }
    switch status in end.status {
    case Signaled:
        run.error = fmt.aprintf("died by signal %d", status.signal, allocator = allocator)
    case Exited:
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

add_test_findings :: proc(
    result: ^Result,
    pkg: ^Package,
    run: Test_Run,
    root: string,
    timeout: time.Duration,
    allocator: runtime.Allocator,
) {
    fallback := first_test_file(pkg^)
    if run.timed_out {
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
        return
    }
    report := run.report
    added := 0
    for event in report.events {
        if finding, ok := test_event_finding(pkg^, event, fallback, allocator); ok {
            add_rule_finding(result, pkg, finding)
            added += 1
        }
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
test_event_finding :: proc(
    pkg: Package,
    event: Test_Event,
    fallback: string,
    allocator: runtime.Allocator,
) -> (
    finding: Finding,
    ok: bool,
) {
    label := test_label(event.test)
    message: string
    rule: Rule
    switch event.kind {
    case .Leak:
        about := "about " if event.bytes >= 1 << 10 else ""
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
    path, line := fallback, u32(1)
    if event.site.file != "" {
        path, line = site_path(pkg, event.site.file, fallback), event.site.line
    }
    return Finding{path = path, line = line, col = 1, rule = rule, message = message}, true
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
        add_test_findings(result, &packages[selected[i]], run, root, timeout, allocator)
    }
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
    out_dir, dir_err := os.make_directory_temp("", "odx-test-*", allocator)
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
    if plan.note != "" {
        _ = os.write_string(os.stderr, plan.note) or_return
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
        out := fmt.aprintf("%s/%d", out_dir, i, allocator = scratch)
        command := test_command(odin, dir, out, config, plan.enabled, scratch)
        pool_config.commands[i] = make([]string, len(command) + 2, scratch)
        pool_config.commands[i][0], pool_config.commands[i][1] = odx_path, GROUP_COMMAND
        copy(pool_config.commands[i][2:], command)
    }
    pool: Pool(Test_Run)
    start_pool(&pool, pool_config, scratch)
    join_pool(&pool)
    defer destroy_pool(&pool)
    assert(len(pool.runs) == len(selected))
    settle_test_runs(packages, selected, pool.runs, root, pool.config.timeout, result, allocator)
    return
}

run_group :: proc() -> i32 {
    command := os.args[2:]
    if posix.setpgid(0, 0) != .OK {
        _, _ = os.write_string(os.stderr, "odx: can't start a process group for the tests\n")
        return 126
    }
    foreground(posix.getpgrp())
    argv := make([]cstring, len(command) + 1, context.temp_allocator)
    for arg, i in command {
        argv[i] = strings.clone_to_cstring(arg, context.temp_allocator)
    }
    posix.execvp(argv[0], raw_data(argv))
    message := fmt.tprintf("odx: can't run '%s': %s\n", command[0], posix.strerror(posix.errno()))
    _, _ = os.write_string(os.stderr, message)
    return 127
}

foreground :: proc(group: posix.pid_t) {
    if !posix.isatty(posix.STDIN_FILENO) {
        return
    }
    ttou := i32(posix.Signal.SIGTTOU)
    previous := libc.signal(ttou, cast(proc "c" (_: i32))libc.SIG_IGN)
    _ = posix.tcsetpgrp(posix.STDIN_FILENO, group)
    libc.signal(ttou, previous)
}
