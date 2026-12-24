package odx

import "core:fmt"
import "core:testing"

@(private = "file")
REPORT_TEXT ::
    "odx-run-report 1\n" +
    "exit\tnormal\n" +
    "peak\t1536\n" +
    "allocs\t6\n" +
    "leak\t/repo/app/main.odin\t14\t7\tmain\t512\n" +
    "leak\t/repo/app/util.odin\t4\t9\thelper leak\t800\n" +
    "badfree\t/repo/app/main.odin\t21\t2\tmain\n" +
    "end\n"

@(private = "file")
new_result :: proc() -> Result {
    return Result {
        findings = make([dynamic]Finding, context.temp_allocator),
        errors = make([dynamic]Error, context.temp_allocator),
        notes = make([dynamic]Note, context.temp_allocator),
    }
}

@(private = "file")
app_package :: proc() -> Package {
    return Package{dir = "app", compile = Compiled{ALL_TARGETS}}
}

@(private = "file")
ANCHOR :: Run_Anchor {
    path = "app/main.odin",
    line = 3,
    col  = 1,
}

@(private = "file")
has_message :: proc(findings: []Finding, message: string) -> bool {
    for f in findings {
        if f.message == message {
            return true
        }
    }
    return false
}

@(test)
the_parser_reads_every_line_of_a_complete_report :: proc(t: ^testing.T) {
    report, ok := parse_run_report(REPORT_TEXT, context.temp_allocator)
    testing.expect(t, ok)
    testing.expect_value(t, report.exit, Run_Exit.Normal)
    testing.expect_value(t, report.peak, 1536)
    testing.expect_value(t, report.allocs, 6)
    testing.expect_value(t, len(report.leaks), 2)
    testing.expect_value(t, len(report.bad_frees), 1)
    if len(report.leaks) == 2 {
        testing.expect_value(
            t,
            report.leaks[1],
            Run_Leak{Run_Site{"/repo/app/util.odin", 4, 9, "helper leak"}, 800},
        )
    }
    if len(report.bad_frees) == 1 {
        testing.expect_value(
            t,
            report.bad_frees[0],
            Run_Site{"/repo/app/main.odin", 21, 2, "main"},
        )
    }
}

@(test)
the_parser_reads_each_exit_kind :: proc(t: ^testing.T) {
    kinds := [Run_Exit]string {
        .Normal = "normal",
        .Exit   = "exit",
        .Panic  = "panic",
        .Signal = "signal",
    }
    for name, kind in kinds {
        text := report_text(name, "end\n")
        report, ok := parse_run_report(text, context.temp_allocator)
        testing.expectf(t, ok, "%s: the report didn't parse", name)
        testing.expect_value(t, report.exit, kind)
    }
}

@(private = "file")
report_text :: proc(kind, tail: string) -> string {
    parts := []string{"odx-run-report 1\nexit\t", kind, "\npeak\t0\nallocs\t0\n", tail}
    total := 0
    for part in parts {
        total += len(part)
    }
    buffer := make([]byte, total, context.temp_allocator)
    at := 0
    for part in parts {
        at += copy(buffer[at:], part)
    }
    return string(buffer)
}

@(test)
the_parser_refuses_a_report_that_is_empty_truncated_or_garbage :: proc(t: ^testing.T) {
    bad := []string {
        "",
        "garbage\n",
        "odx-run-report 2\nexit\tnormal\npeak\t0\nallocs\t0\nend\n",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nallocs\t0\n",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nallocs\t0\nleak\t/a.odin\t1\t1\tmai",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nallocs\t0\nleak\t/a.odin\t1\t1\tmain\n",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nend\n",
        "odx-run-report 1\npeak\t0\nallocs\t0\nend\n",
        "odx-run-report 1\nexit\tlater\npeak\t0\nallocs\t0\nend\n",
        "odx-run-report 1\nexit\tnormal\npeak\tx\nallocs\t0\nend\n",
        "odx-run-report 1\nexit\tnormal\npeak\t-1\nallocs\t0\nend\n",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nallocs\t0\nleak\t/a.odin\t1\t1\tmain\tx\nend\n",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nallocs\t0\nleak\t/a.odin\t1\t1\tmain\nend\n",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nallocs\t0\nbadfree\t/a.odin\t1\tmain\nend\n",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nallocs\t0\nwhat\t1\nend\n",
        "odx-run-report 1\nexit\tnormal\npeak\t0\nallocs\t0\nend\nleak\t/a.odin\t1\t1\tmain\t8\n",
        "odx-run-report 1\nexit\tnormal\nexit\tnormal\npeak\t0\nallocs\t0\nend\n",
        "\x00\xff\xfe\n",
    }
    for text in bad {
        _, ok := parse_run_report(text, context.temp_allocator)
        testing.expectf(t, !ok, "%q parsed", text)
    }
}

@(test)
a_leak_becomes_a_finding_at_its_site_with_bytes_summed_per_site :: proc(t: ^testing.T) {
    text :=
        "odx-run-report 1\nexit\tnormal\npeak\t9\nallocs\t3\n" +
        "leak\t/repo/app/main.odin\t5\t2\tmain\t8\n" +
        "leak\t/repo/app/main.odin\t5\t2\tmain\t16\n" +
        "leak\t/repo/app/main.odin\t9\t2\tmain\t1\n" +
        "end\n"
    report, _ := parse_run_report(text, context.temp_allocator)
    result := new_result()
    pkg := app_package()
    add_run_findings(&result, nil, &pkg, report, "/repo", ANCHOR, context.temp_allocator)
    sort_and_dedupe_findings(&result.findings)

    testing.expect_value(t, len(result.findings), 2)
    if len(result.findings) == 2 {
        first := result.findings[0]
        testing.expect_value(t, first.path, "app/main.odin")
        testing.expect_value(t, first.line, 5)
        testing.expect_value(t, first.col, 2)
        testing.expect_value(t, first.rule, Rule.Memory_Leak)
        testing.expect_value(t, first.message, "24 bytes leaked by `main` when the program ended")
        testing.expect_value(
            t,
            result.findings[1].message,
            "1 byte leaked by `main` when the program ended",
        )
    }
}

@(test)
a_site_outside_the_repo_anchors_at_main_and_keeps_the_site_in_the_message :: proc(t: ^testing.T) {
    text :=
        "odx-run-report 1\nexit\tnormal\npeak\t9\nallocs\t3\n" +
        "leak\t/odin/core/strings/builder.odin\t163\t9\t_builder_stream_proc\t64\n" +
        "badfree\t/elsewhere/x.odin\t2\t3\tfree_it\n" +
        "end\n"
    report, _ := parse_run_report(text, context.temp_allocator)
    result := new_result()
    pkg := app_package()
    add_run_findings(&result, nil, &pkg, report, "/repo", ANCHOR, context.temp_allocator)
    sort_and_dedupe_findings(&result.findings)

    testing.expect_value(t, len(result.findings), 2)
    for f in result.findings {
        testing.expect_value(t, f.path, "app/main.odin")
        testing.expect_value(t, f.line, 3)
        testing.expect_value(t, f.col, 1)
    }
    testing.expect(
        t,
        has_message(result.findings[:], "bad free in `free_it` (at /elsewhere/x.odin:2:3)"),
    )
    testing.expect(
        t,
        has_message(
            result.findings[:],
            "64 bytes leaked by `_builder_stream_proc` when the program ended " +
            "(allocated at /odin/core/strings/builder.odin:163:9)",
        ),
    )
}

@(test)
a_panic_or_signal_exit_reports_bad_frees_but_not_live_allocations :: proc(t: ^testing.T) {
    for kind in ([]string{"panic", "signal"}) {
        text := report_text(
            kind,
            "leak\t/repo/app/main.odin\t5\t2\tmain\t8\n" +
            "badfree\t/repo/app/main.odin\t6\t2\tmain\n" +
            "end\n",
        )
        report, ok := parse_run_report(text, context.temp_allocator)
        testing.expect(t, ok)
        result := new_result()
        pkg := app_package()
        add_run_findings(&result, nil, &pkg, report, "/repo", ANCHOR, context.temp_allocator)

        testing.expectf(t, len(result.findings) == 1, "%s: got %v", kind, result.findings)
        if len(result.findings) == 1 {
            testing.expect_value(t, result.findings[0].rule, Rule.Bad_Free)
            testing.expect_value(t, result.findings[0].message, "bad free in `main`")
        }
    }
}

@(test)
an_exit_through_os_exit_still_reports_live_allocations_as_leaks :: proc(t: ^testing.T) {
    text := report_text("exit", "leak\t/repo/app/main.odin\t5\t2\tmain\t8\nend\n")
    report, _ := parse_run_report(text, context.temp_allocator)
    result := new_result()
    pkg := app_package()
    add_run_findings(&result, nil, &pkg, report, "/repo", ANCHOR, context.temp_allocator)
    testing.expect_value(t, len(result.findings), 1)
}

@(test)
a_pending_package_holds_the_findings_back :: proc(t: ^testing.T) {
    report, _ := parse_run_report(REPORT_TEXT, context.temp_allocator)
    result := new_result()
    pkg := app_package()
    pkg.status = .Pending
    add_run_findings(&result, nil, &pkg, report, "/repo", ANCHOR, context.temp_allocator)
    testing.expect_value(t, len(result.findings), 3)
    for f in result.findings {
        testing.expect(t, f.held_back)
    }
}

@(test)
a_site_takes_the_status_and_ignores_of_its_own_package :: proc(t: ^testing.T) {
    text :=
        "odx-run-report 1\nexit\tnormal\npeak\t9\nallocs\t1\n" +
        "leak\t/repo/lib/l.odin\t3\t5\tmake_box\t4\n" +
        "end\n"
    report, _ := parse_run_report(text, context.temp_allocator)
    covers := []Line_Run{{3, 3}}
    cases := []struct {
        app:     Package_Status,
        lib:     Package_Status,
        ignored: bool,
    }{{.Pending, .Strict, false}, {.Strict, .Pending, false}, {.Strict, .Strict, true}}
    for c in cases {
        result := new_result()
        packages := []Package{app_package(), {dir = "lib", status = c.lib}}
        packages[0].status = c.app
        packages[1].files = make([dynamic]Source_File, context.temp_allocator)
        _, _ = append(&packages[1].files, Source_File{path = "lib/l.odin"})
        if c.ignored {
            file := &packages[1].files[0]
            file.ignores = make([dynamic]Ignore, context.temp_allocator)
            _, _ = append(&file.ignores, Ignore{rules = {.Memory_Leak}, covers = covers})
        }
        add_run_findings(
            &result,
            packages,
            &packages[0],
            report,
            "/repo",
            ANCHOR,
            context.temp_allocator,
        )
        if c.ignored {
            testing.expect_value(t, len(result.findings), 0)
            testing.expect_value(t, result.ignored, 1)
        } else if testing.expectf(t, len(result.findings) == 1, "%v", c) {
            testing.expectf(t, result.findings[0].held_back == (c.lib == .Pending), "%v", c)
        }
    }
}

@(test)
the_notes_name_the_exit_status_the_exit_kind_and_the_peak :: proc(t: ^testing.T) {
    normal, _ := parse_run_report(REPORT_TEXT, context.temp_allocator)
    result := new_result()
    add_run_notes(&result, normal, Exited{3}, context.temp_allocator)
    testing.expect_value(t, len(result.notes), 2)
    if len(result.notes) == 2 {
        testing.expect_value(t, result.notes[0].text, "odx: the program exited 3")
        testing.expect_value(t, result.notes[1].text, "odx: peak 1536 bytes, 6 allocations")
    }

    panicked := normal
    panicked.exit = .Panic
    result = new_result()
    add_run_notes(&result, panicked, Signaled{4}, context.temp_allocator)
    testing.expect_value(t, len(result.notes), 2)
    if len(result.notes) == 2 {
        testing.expect_value(
            t,
            result.notes[0].text,
            "odx: the program ended by a panic, so live allocations are not reported as leaks",
        )
    }

    signaled := normal
    signaled.exit = .Signal
    result = new_result()
    add_run_notes(&result, signaled, Exited{0}, context.temp_allocator)
    testing.expect_value(t, len(result.notes), 2)
    if len(result.notes) == 2 {
        testing.expect_value(
            t,
            result.notes[0].text,
            "odx: the program ended by a signal, so live allocations are not reported as leaks",
        )
    }
}

@(test)
a_signal_death_with_nothing_reported_is_an_error :: proc(t: ^testing.T) {
    shown := []Finding{{rule = .Bad_Free}}
    held := []Finding{{rule = .Bad_Free, held_back = true}}
    died := "running 'app' died by signal 6"
    cases := []struct {
        status:    Child_Status,
        sanitized: bool,
        added:     []Finding,
        want:      string,
    } {
        {Signaled{6}, false, nil, died},
        {Signaled{6}, false, held, died},
        {Signaled{6}, false, shown, ""},
        {Signaled{6}, true, nil, ""},
        {Exited{0}, false, nil, ""},
        {Exited{3}, false, nil, ""},
    }
    for c in cases {
        got := read_program_death("app", c.status, c.sanitized, c.added, context.temp_allocator)
        testing.expect_value(t, got, c.want)
    }
}

@(private = "file")
asan_log :: proc(file: string) -> string {
    return fmt.tprintf(
        "=================================================================\n" +
        "==7==ERROR: AddressSanitizer: heap-use-after-free on address 0x1\n" +
        "SUMMARY: AddressSanitizer: heap-use-after-free %s:12 in main::main\n" +
        "==7==ABORTING\n",
        file,
    )
}

@(test)
a_sanitizer_log_becomes_one_finding_at_its_summary_site_or_at_main :: proc(t: ^testing.T) {
    pkg := app_package()
    pkg.files = make([dynamic]Source_File, context.temp_allocator)
    _, _ = append(&pkg.files, Source_File{path = "app/main.odin"})
    cases := []struct {
        log:     string,
        line:    u32,
        message: string,
    } {
        {
            asan_log("main.odin"),
            12,
            "AddressSanitizer: heap-use-after-free in `main::main`; " +
            "the sanitizer stops the program",
        },
        {
            asan_log("fmt.odin"),
            ANCHOR.line,
            "AddressSanitizer: heap-use-after-free in `main::main`; " +
            "the sanitizer stops the program (at fmt.odin:12)",
        },
    }
    for c in cases {
        result := new_result()
        found := add_sanitizer_finding(&result, &pkg, c.log, ANCHOR, context.temp_allocator)
        testing.expect(t, found)
        testing.expect_value(t, len(result.findings), 1)
        if len(result.findings) == 1 {
            testing.expect_value(t, result.findings[0].rule, Rule.Address_Sanitizer)
            testing.expect_value(t, result.findings[0].path, "app/main.odin")
            testing.expect_value(t, result.findings[0].line, c.line)
            testing.expect_value(t, result.findings[0].message, c.message)
        }
    }
}

@(test)
a_sanitizer_log_without_an_error_is_no_finding :: proc(t: ^testing.T) {
    result := new_result()
    pkg := app_package()
    log := "==7==WARNING: AddressSanitizer failed to allocate\n"
    testing.expect(t, !add_sanitizer_finding(&result, &pkg, log, ANCHOR, context.temp_allocator))
    testing.expect_value(t, len(result.findings), 0)
}
