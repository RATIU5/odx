package odx

import "core:slice"
import "core:testing"
import "core:time"

@(private = "file")
LEAK_OUTPUT ::
    "[INFO ] --- [2026-12-23 10:41:38] The random seed sent to every test is: " +
    "897525978166123. Set with -define:ODIN_TEST_RANDOM_SEED=n.\n" +
    "[ERROR] --- [2026-12-23 10:41:38] [runner.odin:354:run_test_task()] " +
    "Memory failure in `probe.leaky_two` with 2 leaks and 0 bad frees.\n" +
    "[ERROR] --- [2026-12-23 10:41:38] <       72B/       72B> <       72B> (    0/    2) " +
    ":: probe.leaky_two\n" +
    "        +++ leak         8B @ 0xCFF000080 [probe_test.odin:15:leaky_two()]\n" +
    "        +++ leak     2.50KiB @ 0xCFF000038 [other_test.odin:14:leaky_two()]\n" +
    "\nFinished 1 test in 185µs. The test failed.\n" +
    " - probe.leaky_two \tMemory failure in `probe.leaky_two` with 2 leaks and 0 bad frees.\n\n"

@(private = "file")
FAILURE_OUTPUT ::
    "[INFO ] --- [2026-12-23 10:41:38] The random seed sent to every test is: 42.\n" +
    "[ERROR] --- [2026-12-23 10:41:42] [probe_test.odin:12:fails_expect_value()] " +
    "expected 3 to be 4, got 3\n" +
    "[FATAL] --- [2026-12-23 10:41:43] Caught signal to stop test #1 " +
    "probe.nil_deref_runtime for: Segmentation_Fault.\n" +
    "[ERROR] --- [2026-12-23 10:41:43] [runner.odin:354:run_test_task()] " +
    "Memory failure in `probe.double_free` with 0 leaks and 1 bad free.\n" +
    "[ERROR] --- [2026-12-23 10:41:43] <        0B/        8B> <        8B> (    1/    1) " +
    ":: probe.double_free\n" +
    "        +++ bad free        @ 0x4DF000038 [probe_test.odin:9:double_free()]\n" +
    "\nFinished 3 tests in 157µs. All tests failed.\n" +
    " - probe.fails_expect_value \texpected 3 to be 4, got 3\n" +
    " - probe.nil_deref_runtime  \tSignal caught: Segmentation_Fault\n" +
    " - probe.double_free        \tMemory failure in `probe.double_free` with 0 leaks and 1 bad " +
    "free.\n\n"

@(private = "file")
SANITIZER_OUTPUT ::
    "[INFO ] --- [2026-12-23 10:41:38] The random seed sent to every test is: 5.\n" +
    "==13120==ERROR: AddressSanitizer: heap-use-after-free on address 0x604000002018 " +
    "at pc 0x000102fd7498 bp 0x00016d719c30 sp 0x00016d719c28\n" +
    "READ of size 8 at 0x604000002018 thread T1\n" +
    "    #0 0x000102fd7494 in probe::use_after_free probe_test.odin:12\n" +
    "\n" +
    "SUMMARY: AddressSanitizer: heap-use-after-free probe_test.odin:12 in " +
    "probe::use_after_free\n" +
    "==13120==ABORTING\n"

@(private = "file")
CLEAN_OUTPUT ::
    "[INFO ] --- [2026-12-23 10:41:37] The random seed sent to every test is: 7.\n" +
    "\nFinished 1 test in 99µs. The test was successful.\n\n"

@(private = "file")
test_file :: proc(path: string, is_test: bool, procs: ..string) -> Source_File {
    file := Source_File {
        path    = path,
        targets = ALL_TARGETS,
        parsed  = true,
    }
    file.ir.decls = make([dynamic]IR_Decl, context.temp_allocator)
    _, _ = append(
        &file.ir.decls,
        IR_Decl{name = "a_test" if is_test else "helper", is_test = is_test},
    )
    for name in procs {
        _, _ = append(
            &file.ir.decls,
            IR_Decl{name = name, kind = .Proc, first_line = 1, last_line = 99},
        )
    }
    return file
}

@(private = "file")
package_of :: proc(dir: string, files: ..Source_File) -> Package {
    pkg := Package {
        dir     = dir,
        compile = Compiled{ALL_TARGETS},
        files   = make([dynamic]Source_File, context.temp_allocator),
    }
    _, _ = append(&pkg.files, ..files)
    return pkg
}

@(test)
selection_takes_each_compiled_package_with_a_parsed_test_proc :: proc(t: ^testing.T) {
    unparsed := test_file("d/d_test.odin", true)
    unparsed.parsed = false
    elsewhere := test_file("e/e_test.odin", true)
    elsewhere.targets = {}
    skipped := package_of("c", test_file("c/c_test.odin", true))
    skipped.compile = Skipped{}
    pending := package_of("g", test_file("g/g_test.odin", true))
    pending.status = .Pending

    packages := []Package {
        package_of("a", test_file("a/a.odin", false), test_file("a/a_test.odin", true)),
        package_of("b", test_file("b/b.odin", false)),
        skipped,
        package_of("d", unparsed),
        package_of("e", elsewhere),
        package_of("f"),
        pending,
    }
    got := select_test_packages(packages, context.temp_allocator)
    testing.expect_value(t, len(got), 2)
    if len(got) == 2 {
        testing.expect_value(t, got[0], 0)
        testing.expect_value(t, got[1], 6)
    }
}

@(test)
selection_finds_a_test_proc_inside_a_file_level_when :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    source := "package a\n\nwhen ODIN_DEBUG {\n} else {\n    @(test)\n    f :: proc(t: ^T) {}\n}\n"
    tree, parse_error := parse_source(source, context.allocator)
    assert(parse_error == nil)
    file := Source_File {
        path    = "a/a_test.odin",
        targets = ALL_TARGETS,
        parsed  = true,
        ir      = lower_file(tree, context.allocator),
    }
    got := select_test_packages({package_of("a", file)}, context.temp_allocator)
    testing.expect_value(t, len(got), 1)
}

@(test)
the_test_command_runs_odin_test_for_the_host_with_the_memory_flags :: proc(t: ^testing.T) {
    config: Config
    config.collections = make([dynamic]Collection, context.temp_allocator)
    config.defines = make([dynamic]Define, context.temp_allocator)
    _, _ = append(&config.collections, Collection{"shared", "/repo/shared"})
    _, _ = append(&config.defines, Define{"MODE", "fast"})
    got := test_command(
        "/bin/odin",
        "/repo/lib",
        "/tmp/out/0",
        config,
        false,
        context.temp_allocator,
    )
    want := []string {
        "/bin/odin",
        "test",
        "/repo/lib",
        "-out:/tmp/out/0",
        "-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true",
        "-debug",
        "-vet-nil-deref",
        "-vet-uninitialized",
        "-ignore-unused-defineables",
        "-collection:shared=/repo/shared",
        "-define:MODE=fast",
    }
    testing.expect_value(t, len(got), len(want))
    for arg, i in want {
        testing.expectf(t, i < len(got) && got[i] == arg, "argument %d: got %v", i, got)
    }
}

@(test)
the_sanitizer_flag_is_added_next_to_debug_when_the_preflight_passed :: proc(t: ^testing.T) {
    config: Config
    got := test_command(
        "/bin/odin",
        "/repo/lib",
        "/tmp/out/0",
        config,
        true,
        context.temp_allocator,
    )
    testing.expect_value(t, len(got), 10)
    if len(got) == 10 {
        testing.expect_value(t, got[5], "-debug")
        testing.expect_value(t, got[9], "-sanitize:address")
    }
}

@(private = "file")
Expected_Finding :: struct {
    rule:    Rule,
    path:    string,
    line:    u32,
    message: string,
}

@(private = "file")
expect_findings :: proc(t: ^testing.T, got: []Finding, want: []Expected_Finding) {
    if !testing.expect_value(t, len(got), len(want)) {
        return
    }
    for w, i in want {
        f := got[i]
        same_place := f.path == w.path && u32(f.line) == w.line && f.col == 1
        testing.expectf(
            t,
            f.rule == w.rule && same_place && f.message == w.message,
            "finding %d: got %v, want %v",
            i,
            f,
            w,
        )
    }
}

@(private = "file")
new_result :: proc() -> Result {
    return Result {
        findings = make([dynamic]Finding, context.temp_allocator),
        errors = make([dynamic]Error, context.temp_allocator),
        notes = make([dynamic]Note, context.temp_allocator),
    }
}

@(private = "file")
settled_findings :: proc(pkg: ^Package, output: string) -> Result {
    result := new_result()
    run := Test_Run {
        report = parse_test_run(output, context.temp_allocator),
    }
    add_test_findings(
        &result,
        slice.from_ptr(pkg, 1),
        pkg,
        run,
        "/repo",
        0,
        context.temp_allocator,
    )
    sort_and_dedupe_findings(&result.findings)
    return result
}

@(test)
leaks_become_findings_at_the_site_in_the_package_file_of_that_base_name :: proc(t: ^testing.T) {
    pkg := package_of(
        "lib",
        test_file("lib/lib.odin", false),
        test_file("lib/probe_test.odin", true, "leaky_two"),
        test_file("lib/other_test.odin", true, "leaky_two"),
    )
    result := settled_findings(&pkg, LEAK_OUTPUT)

    expect_findings(
        t,
        result.findings[:],
        {
            {
                .Memory_Leak,
                "lib/other_test.odin",
                14,
                "about 2560B leaked in test `probe.leaky_two`",
            },
            {.Memory_Leak, "lib/probe_test.odin", 15, "8B leaked in test `probe.leaky_two`"},
        },
    )
}

@(test)
a_site_file_the_repo_lacks_is_named_in_the_message_at_line_1 :: proc(t: ^testing.T) {
    pkg := package_of(
        "lib",
        test_file("lib/lib.odin", false),
        test_file("lib/a_test.odin", true),
        test_file("lib/b_test.odin", true),
    )
    result := settled_findings(&pkg, LEAK_OUTPUT)

    expect_findings(
        t,
        result.findings[:],
        {
            {
                .Memory_Leak,
                "lib/a_test.odin",
                1,
                "8B leaked in test `probe.leaky_two` (allocated at probe_test.odin:15)",
            },
            {
                .Memory_Leak,
                "lib/a_test.odin",
                1,
                "about 2560B leaked in test `probe.leaky_two` (allocated at other_test.odin:14)",
            },
        },
    )
}

@(test)
leaks_of_one_test_and_site_are_one_finding_with_the_total :: proc(t: ^testing.T) {
    output :=
        "[WARN ] --- <       40B/       40B> <       40B> (    0/    6) :: p.one\n" +
        "        +++ leak         8B @ 0x1 [h.odin:4:make_thing()]\n" +
        "        +++ leak    2.00KiB @ 0x2 [h.odin:5:make_thing()]\n" +
        "        +++ leak        16B @ 0x3 [h.odin:4:make_thing()]\n" +
        "        +++ leak         8B @ 0x4 [h.odin:4:make_thing()]\n" +
        "        +++ leak        16B @ 0x5 [h.odin:5:make_thing()]\n" +
        "[WARN ] --- <        8B/        8B> <        8B> (    0/    1) :: p.two\n" +
        "        +++ leak         8B @ 0x6 [h.odin:4:make_thing()]\n" +
        "\nFinished 2 tests in 98µs. All tests failed.\n"
    packages := []Package {
        package_of("p", test_file("p/p_test.odin", true)),
        package_of("h", test_file("h/h.odin", false, "make_thing")),
    }
    result := outside_findings(packages, output)
    expect_findings(
        t,
        result.findings[:],
        {
            {.Memory_Leak, "h/h.odin", 4, "32B leaked in test `p.one`"},
            {.Memory_Leak, "h/h.odin", 4, "8B leaked in test `p.two`"},
            {.Memory_Leak, "h/h.odin", 5, "about 2064B leaked in test `p.one`"},
        },
    )
}

@(private = "file")
OUTSIDE_OUTPUT ::
    "[WARN ] --- <       16B/       16B> <       16B> (    0/    2) :: p.leaks\n" +
    "        +++ leak         8B @ 0xC3E800038 [h.odin:4:make_thing()]\n" +
    "\nFinished 1 test in 98µs. The test failed.\n"

@(private = "file")
outside_findings :: proc(packages: []Package, output: string) -> Result {
    result := new_result()
    run := Test_Run {
        report = parse_test_run(output, context.temp_allocator),
    }
    add_test_findings(&result, packages, &packages[0], run, "/repo", 0, context.temp_allocator)
    sort_and_dedupe_findings(&result.findings)
    return result
}

@(test)
a_leak_in_another_package_is_located_in_that_package :: proc(t: ^testing.T) {
    packages := []Package {
        package_of("p", test_file("p/p_test.odin", true)),
        package_of("h", test_file("h/h.odin", false, "make_thing")),
    }
    result := outside_findings(packages, OUTSIDE_OUTPUT)
    expect_findings(
        t,
        result.findings[:],
        {{.Memory_Leak, "h/h.odin", 4, "8B leaked in test `p.leaks`"}},
    )
}

@(test)
an_ignore_at_a_leak_in_another_package_covers_it :: proc(t: ^testing.T) {
    helper := test_file("h/h.odin", false, "make_thing")
    helper.ignores = make([dynamic]Ignore, context.temp_allocator)
    covers := []Line_Run{{4, 4}}
    _, _ = append(&helper.ignores, Ignore{rules = {.Memory_Leak}, covers = covers})
    packages := []Package {
        package_of("p", test_file("p/p_test.odin", true)),
        package_of("h", helper),
    }
    result := outside_findings(packages, OUTSIDE_OUTPUT)
    testing.expect_value(t, len(result.findings), 0)
    testing.expect_value(t, result.ignored, 1)
}

@(test)
a_site_two_files_could_hold_is_not_guessed :: proc(t: ^testing.T) {
    packages := []Package {
        package_of(
            "p",
            test_file("p/p_test.odin", true),
            test_file("p/h.odin", false, "make_thing"),
        ),
        package_of("h", test_file("h/h.odin", false, "make_thing")),
    }
    result := outside_findings(packages, OUTSIDE_OUTPUT)
    expect_findings(
        t,
        result.findings[:],
        {
            {
                .Memory_Leak,
                "p/p_test.odin",
                1,
                "8B leaked in test `p.leaks` (allocated at h.odin:4)",
            },
        },
    )
}

@(test)
the_proc_at_the_site_picks_between_files_of_one_base_name :: proc(t: ^testing.T) {
    packages := []Package {
        package_of("p", test_file("p/p_test.odin", true), test_file("p/h.odin", false, "other")),
        package_of("h", test_file("h/h.odin", false, "make_thing")),
    }
    result := outside_findings(packages, OUTSIDE_OUTPUT)
    expect_findings(
        t,
        result.findings[:],
        {{.Memory_Leak, "h/h.odin", 4, "8B leaked in test `p.leaks`"}},
    )
}

@(test)
a_nested_or_anonymous_proc_site_is_found_in_its_file :: proc(t: ^testing.T) {
    output :=
        "        +++ leak         4B @ 0x1 [h.odin:4:p::make_thing$anon-p:h.odin:145()]\n" +
        "\nFinished 1 test in 98µs. The test failed.\n"
    packages := []Package {
        package_of("p", test_file("p/p_test.odin", true)),
        package_of("h", test_file("h/h.odin", false, "make_thing")),
    }
    result := outside_findings(packages, output)
    expect_findings(t, result.findings[:], {{.Memory_Leak, "h/h.odin", 4, "4B leaked in a test"}})
}

@(test)
a_named_nested_proc_site_is_found_in_the_file_that_declares_it :: proc(t: ^testing.T) {
    output :=
        "        +++ leak         2B @ 0x1 [h.odin:4:inner()]\n" +
        "\nFinished 1 test in 98µs. The test failed.\n"
    nested := test_file("h/h.odin", false, "outer")
    nested.ir.items = make([dynamic]IR_Item, context.temp_allocator)
    _, _ = append(&nested.ir.items, IR_Item{kind = .Declared, name = "inner"})
    nested.ir.decls[len(nested.ir.decls) - 1].item_count = 1
    packages := []Package {
        package_of("p", test_file("p/p_test.odin", true)),
        package_of("h", nested),
    }
    result := outside_findings(packages, output)
    expect_findings(t, result.findings[:], {{.Memory_Leak, "h/h.odin", 4, "2B leaked in a test"}})
}

@(test)
failures_bad_frees_and_signals_become_findings :: proc(t: ^testing.T) {
    pkg := package_of(
        "lib",
        test_file("lib/probe_test.odin", true, "double_free", "fails_expect_value"),
    )
    result := settled_findings(&pkg, FAILURE_OUTPUT)

    expect_findings(
        t,
        result.findings[:],
        {
            {
                .Test_Failed,
                "lib/probe_test.odin",
                1,
                "test `probe.nil_deref_runtime` crashed with SIGSEGV",
            },
            {.Bad_Free, "lib/probe_test.odin", 9, "bad free in test `probe.double_free`"},
            {
                .Test_Failed,
                "lib/probe_test.odin",
                12,
                "test `probe.fails_expect_value` failed: expected 3 to be 4, got 3",
            },
        },
    )
}

@(test)
a_sanitizer_abort_becomes_one_finding_at_its_summary_site :: proc(t: ^testing.T) {
    pkg := package_of(
        "lib",
        test_file("lib/lib.odin", false),
        test_file("lib/probe_test.odin", true, "use_after_free"),
    )
    result := settled_findings(&pkg, SANITIZER_OUTPUT)
    expect_findings(
        t,
        result.findings[:],
        {
            {
                .Address_Sanitizer,
                "lib/probe_test.odin",
                12,
                "AddressSanitizer: heap-use-after-free in `probe::use_after_free`; " +
                "the sanitizer stops the whole test run, so the other tests did not run",
            },
        },
    )
    testing.expect_value(t, exit_code(result), 1)
}

@(test)
an_ignore_covers_a_test_timeout_and_a_sanitizer_abort :: proc(t: ^testing.T) {
    covers := []Line_Run{{1, max(type_of(Line_Run{}.last))}}
    file := test_file("lib/probe_test.odin", true)
    file.ignores = make([dynamic]Ignore, context.temp_allocator)
    _, _ = append(
        &file.ignores,
        Ignore{rules = {.Test_Timeout, .Address_Sanitizer}, covers = covers},
    )
    pkg := package_of("lib", file)
    timed_out := new_result()
    run := Test_Run {
        timed_out = true,
    }
    add_test_findings(
        &timed_out,
        slice.from_ptr(&pkg, 1),
        &pkg,
        run,
        "/repo",
        0,
        context.temp_allocator,
    )
    aborted := settled_findings(&pkg, SANITIZER_OUTPUT)
    for result in ([]Result{timed_out, aborted}) {
        testing.expect_value(t, len(result.findings), 0)
        testing.expect_value(t, result.ignored, 1)
    }
}

@(test)
a_sanitizer_event_without_a_site_is_anchored_at_the_first_test_file :: proc(t: ^testing.T) {
    pkg := package_of("lib", test_file("lib/probe_test.odin", true))
    result := settled_findings(
        &pkg,
        "==1==ERROR: AddressSanitizer: stack-buffer-overflow on address 0x1\n==1==ABORTING\n",
    )
    expect_findings(
        t,
        result.findings[:],
        {
            {
                .Address_Sanitizer,
                "lib/probe_test.odin",
                1,
                "AddressSanitizer: stack-buffer-overflow; the sanitizer stops the whole test " +
                "run, so the other tests did not run",
            },
        },
    )
}

@(test)
a_failing_run_prints_its_seed_and_a_clean_run_prints_nothing :: proc(t: ^testing.T) {
    pkg := package_of("lib", test_file("lib/probe_test.odin", true))
    failing := settled_findings(&pkg, FAILURE_OUTPUT)
    testing.expect_value(t, len(failing.notes), 1)
    if len(failing.notes) == 1 {
        testing.expect_value(
            t,
            failing.notes[0].text,
            "odx: random seed 42; rerun a package with: odin test /repo/lib " +
            "-define:ODIN_TEST_RANDOM_SEED=42 -define:ODIN_TEST_THREADS=1",
        )
        testing.expect_value(t, failing.notes[0].held_back, false)
    }

    clean := settled_findings(&pkg, CLEAN_OUTPUT)
    testing.expect_value(t, len(clean.findings), 0)
    testing.expect_value(t, len(clean.notes), 0)
}

@(test)
the_root_package_reruns_with_the_repo_root_as_its_directory :: proc(t: ^testing.T) {
    pkg := package_of(".", test_file("probe_test.odin", true))
    result := settled_findings(&pkg, FAILURE_OUTPUT)
    testing.expect_value(t, len(result.notes), 1)
    if len(result.notes) == 1 {
        testing.expect_value(
            t,
            result.notes[0].text,
            "odx: random seed 42; rerun a package with: odin test /repo " +
            "-define:ODIN_TEST_RANDOM_SEED=42 -define:ODIN_TEST_THREADS=1",
        )
    }
}

@(test)
a_pending_package_holds_its_test_findings_and_its_seed_back :: proc(t: ^testing.T) {
    pkg := package_of("lib", test_file("lib/probe_test.odin", true))
    pkg.status = .Pending
    result := settled_findings(&pkg, FAILURE_OUTPUT)

    testing.expect_value(t, len(result.findings), 3)
    for f in result.findings {
        testing.expectf(t, f.held_back, "%v isn't held back", f)
    }
    testing.expect_value(t, len(result.notes), 1)
    if len(result.notes) == 1 {
        testing.expect_value(t, result.notes[0].held_back, true)
    }
    testing.expect_value(t, exit_code(result), 0)
}

@(test)
a_failing_test_without_an_event_still_gets_a_finding :: proc(t: ^testing.T) {
    pkg := package_of("lib", test_file("lib/probe_test.odin", true))
    result := settled_findings(
        &pkg,
        "\nFinished 2 tests in 1ms. 1 test failed.\n - probe.odd \tsomething odd\n\n",
    )
    expect_findings(
        t,
        result.findings[:],
        {{.Test_Failed, "lib/probe_test.odin", 1, "test `probe.odd` failed: something odd"}},
    )
}

@(test)
a_package_with_no_tests_to_run_adds_nothing :: proc(t: ^testing.T) {
    pkg := package_of("lib", test_file("lib/probe_test.odin", true))
    result := settled_findings(&pkg, "No tests to run.\n")
    testing.expect_value(t, len(result.findings), 0)
    testing.expect_value(t, len(result.notes), 0)
}

@(test)
a_timed_out_package_gets_one_timeout_finding_at_its_first_test_file :: proc(t: ^testing.T) {
    pkg := package_of(
        "lib",
        test_file("lib/lib.odin", false),
        test_file("lib/probe_test.odin", true),
    )
    result := new_result()
    add_test_findings(
        &result,
        slice.from_ptr(&pkg, 1),
        &pkg,
        Test_Run{timed_out = true},
        "/repo",
        120 * time.Second,
        context.temp_allocator,
    )
    expect_findings(
        t,
        result.findings[:],
        {{.Test_Timeout, "lib/probe_test.odin", 1, "the package's tests timed out after 120 s"}},
    )
    testing.expect_value(t, exit_code(result), 1)
}

@(private = "file")
ended :: proc(status: Child_Status, stdout, stderr: string) -> Child_End {
    return Child_End{status = status, captured = {.Stdout = stdout, .Stderr = stderr}}
}

@(test)
a_run_with_a_finish_line_is_a_report_and_one_without_is_an_error :: proc(t: ^testing.T) {
    clean, _ := read_test_end(ended(Exited{0}, "", CLEAN_OUTPUT), context.temp_allocator)
    testing.expect_value(t, clean.error, "")
    testing.expect_value(t, clean.report.finished, true)
    testing.expect_value(t, clean.report.tests_passed, 1)

    failed, _ := read_test_end(ended(Exited{1}, "", FAILURE_OUTPUT), context.temp_allocator)
    testing.expect_value(t, failed.error, "")
    testing.expect_value(t, failed.report.tests_failed, 3)

    quiet, _ := read_test_end(ended(Exited{0}, "", "No tests to run.\n"), context.temp_allocator)
    testing.expect_value(t, quiet.error, "")
    testing.expect_value(t, quiet.report.no_tests, true)

    vet_error :=
        "/r/lib/a_test.odin(8:7) Error: Dereferencing 'p', which is always nil here \n" +
        "\tx := p^ \n"
    compile, _ := read_test_end(ended(Exited{1}, "", vet_error), context.temp_allocator)
    testing.expect_value(
        t,
        compile.error,
        "exited 1 without a test result; its output:\n" +
        "\t/r/lib/a_test.odin(8:7) Error: Dereferencing 'p', which is always nil here \n" +
        "\t\tx := p^ ",
    )

    aborted, _ := read_test_end(ended(Exited{134}, "", SANITIZER_OUTPUT), context.temp_allocator)
    testing.expect_value(t, aborted.error, "")
    testing.expect_value(t, aborted.report.finished, false)
    testing.expect_value(t, len(aborted.report.events), 1)

    silent_abort, _ := read_test_end(ended(Exited{134}, "", "boom\n"), context.temp_allocator)
    testing.expect_value(
        t,
        silent_abort.error,
        "exited 134 without a test result; its output:\n\tboom",
    )

    crashed, _ := read_test_end(ended(Signaled{11}, "", ""), context.temp_allocator)
    testing.expect_value(t, crashed.error, "died by signal 11")

    timed_out, _ := read_test_end(
        Child_End{timed_out = true, status = Signaled{9}},
        context.temp_allocator,
    )
    testing.expect_value(t, timed_out.error, "")
    testing.expect_value(t, timed_out.timed_out, true)

    lost, _ := read_test_end(Child_End{error = "couldn't start: nope"}, context.temp_allocator)
    testing.expect_value(t, lost.error, "couldn't start: nope")
}

@(test)
a_bad_end_after_a_test_result_is_an_error :: proc(t: ^testing.T) {
    ends := []Child_End {
        ended(Exited{134}, "", CLEAN_OUTPUT),
        ended(Exited{1}, "", CLEAN_OUTPUT),
        ended(Exited{134}, "", FAILURE_OUTPUT),
        ended(Exited{3}, "No tests to run.\n", ""),
        ended(Signaled{9}, "", CLEAN_OUTPUT),
    }
    errors := []string {
        "exited 134 after its test result",
        "exited 1 after its test result",
        "exited 134 after its test result",
        "exited 3 after its test result",
        "died by signal 9",
    }
    for end, i in ends {
        run, _ := read_test_end(end, context.temp_allocator)
        testing.expect_value(t, run.error, errors[i])
    }
}

@(test)
stdout_comes_before_stderr_in_the_text_that_is_parsed :: proc(t: ^testing.T) {
    run, _ := read_test_end(
        ended(Exited{0}, "out\n", "Finished 1 test in 99µs. The test was successful.\n"),
        context.temp_allocator,
    )
    testing.expect_value(t, run.report.finished, true)
    testing.expect_value(
        t,
        run.report.text,
        "out\nFinished 1 test in 99µs. The test was successful.\n",
    )
}

@(test)
settling_adds_only_an_error_when_a_run_has_no_result :: proc(t: ^testing.T) {
    packages := []Package {
        package_of("a", test_file("a/a_test.odin", true)),
        package_of("b", test_file("b/b_test.odin", true)),
    }
    runs := []Test_Run {
        {report = parse_test_run(FAILURE_OUTPUT, context.temp_allocator)},
        {error = "died by signal 11"},
    }
    result := new_result()
    settle_test_runs(packages, {0, 1}, runs, "/repo", 0, &result, context.temp_allocator)

    testing.expect_value(t, len(result.findings), 0)
    testing.expect_value(t, len(result.errors), 1)
    if len(result.errors) == 1 {
        testing.expect_value(
            t,
            result.errors[0],
            Error{.Compiler_Output, "testing 'b' died by signal 11"},
        )
    }
    testing.expect_value(t, exit_code(result), 2)
}

@(test)
a_run_with_no_test_procs_for_the_host_is_not_an_error :: proc(t: ^testing.T) {
    NONE :: "Cannot test package; no procedures with @(test) attribute found.\n"
    warned := "/r/a/a.odin(4:5) Warning: g is deprecated \n" + NONE
    for output in ([]string{NONE, warned}) {
        run, _ := read_test_end(ended(Exited{1}, "", output), context.temp_allocator)
        testing.expect_value(t, run.error, "")
        testing.expect_value(t, run.no_test_procs, true)
    }
    ends := []Child_End {
        ended(Exited{2}, "", NONE),
        ended(Signaled{9}, "", NONE),
        ended(Exited{1}, "", NONE + "a.odin(1:1) Error: broken\n"),
    }
    for end in ends {
        run, _ := read_test_end(end, context.temp_allocator)
        testing.expect(t, run.error != "")
        testing.expect_value(t, run.no_test_procs, false)
    }
}

@(test)
settling_skips_a_run_with_no_test_procs_and_keeps_the_other_results :: proc(t: ^testing.T) {
    packages := []Package {
        package_of("a", test_file("a/a_test.odin", true)),
        package_of("b", test_file("b/b_test.odin", true)),
    }
    runs := []Test_Run {
        {no_test_procs = true},
        {report = parse_test_run(FAILURE_OUTPUT, context.temp_allocator)},
    }
    result := new_result()
    settle_test_runs(packages, {0, 1}, runs, "/repo", 0, &result, context.temp_allocator)

    testing.expect_value(t, len(result.errors), 0)
    testing.expect_value(t, len(result.findings), 3)
    testing.expect_value(t, result.skipped, 0)
    if testing.expect(t, len(result.notes) > 0) {
        testing.expect_value(
            t,
            result.notes[0].text,
            "odx: not tested a: no @(test) procedure compiles on this host",
        )
    }
}

@(test)
exit_codes_are_0_for_no_findings_and_1_for_a_finding :: proc(t: ^testing.T) {
    pkg := package_of("lib", test_file("lib/probe_test.odin", true))
    clean := settled_findings(&pkg, CLEAN_OUTPUT)
    testing.expect_value(t, exit_code(clean), 0)
    failing := settled_findings(&pkg, FAILURE_OUTPUT)
    testing.expect_value(t, exit_code(failing), 1)
}
