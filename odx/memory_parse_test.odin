package odx

import "base:runtime"
import "core:strconv"
import "core:strings"
import "core:testing"

@(private = "file")
HEAD_1 ::
    "[INFO ] --- [2026-12-23 10:41:37] Starting test runner with 1 thread. " +
    "Set with -define:ODIN_TEST_THREADS=n.\n" +
    "[INFO ] --- [2026-12-23 10:41:37] The random seed sent to every test is: " +
    "897524980127289. Set with -define:ODIN_TEST_RANDOM_SEED=n.\n" +
    "[INFO ] --- [2026-12-23 10:41:37] Memory tracking is enabled. " +
    "Tests will log their memory usage if there's an issue.\n" +
    "[INFO ] --- [2026-12-23 10:41:37] < Final Mem/ Total Mem> <  Peak Mem> (#Free/Alloc) :: " +
    "[package.test_name]\n"

@(private = "file")
HEAD_2 ::
    "[INFO ] --- [2026-12-23 10:41:38] Starting test runner with 2 threads. " +
    "Set with -define:ODIN_TEST_THREADS=n.\n" +
    "[INFO ] --- [2026-12-23 10:41:38] The random seed sent to every test is: " +
    "897525978166123. Set with -define:ODIN_TEST_RANDOM_SEED=n.\n" +
    "[INFO ] --- [2026-12-23 10:41:38] Memory tracking is enabled. " +
    "Tests will log their memory usage if there's an issue.\n" +
    "[INFO ] --- [2026-12-23 10:41:38] < Final Mem/ Total Mem> <  Peak Mem> (#Free/Alloc) :: " +
    "[package.test_name]\n"

@(private = "file")
CLEAN_RUN :: HEAD_1 + "\nFinished 1 test in 99µs. The test was successful.\n\n"

@(private = "file")
LEAK_RUN ::
    HEAD_2 +
    "[ERROR] --- [2026-12-23 10:41:38] [runner.odin:354:run_test_task()] " +
    "Memory failure in `probe.leaky_two` with 2 leaks and 0 bad frees.\n" +
    "[ERROR] --- [2026-12-23 10:41:38] [runner.odin:354:run_test_task()] " +
    "Memory failure in `probe.leaky` with 1 leak and 0 bad frees.\n" +
    "[ERROR] --- [2026-12-23 10:41:38] <       72B/       72B> <       72B> (    0/    2) " +
    ":: probe.leaky_two\n" +
    "        +++ leak         8B @ 0xCFF000080 [probe_test.odin:15:leaky_two()]\n" +
    "        +++ leak        64B @ 0xCFF000038 [probe_test.odin:14:leaky_two()]\n" +
    "[ERROR] --- [2026-12-23 10:41:38] <       32B/       32B> <       32B> (    0/    1) " +
    ":: probe.leaky\n" +
    "        +++ leak        32B @ 0xCFE800038 [probe_test.odin:7:leaky()]\n" +
    "\nFinished 2 tests in 185µs. All tests failed.\n" +
    " - probe.leaky     \tMemory failure in `probe.leaky` with 1 leak and 0 bad frees.\n" +
    " - probe.leaky_two \tMemory failure in `probe.leaky_two` with 2 leaks and 0 bad frees.\n\n"

@(private = "file")
SHORT_LEAK_RUN ::
    "[INFO ] --- Starting test runner with 2 threads. Set with -define:ODIN_TEST_THREADS=n.\n" +
    "[INFO ] --- The random seed sent to every test is: 12345.\n" +
    "[INFO ] --- Memory tracking is enabled. " +
    "Tests will log their memory usage if there's an issue.\n" +
    "[ERROR] --- [runner.odin:354] Memory failure in `probe.leaky` with 1 leak and 0 bad frees.\n" +
    "[ERROR] --- [runner.odin:354] " +
    "Memory failure in `probe.leaky_two` with 2 leaks and 0 bad frees.\n" +
    "[ERROR] --- <       32B/       32B> <       32B> (    0/    1) :: probe.leaky\n" +
    "        +++ leak        32B @ 0x482800038 [probe_test.odin:7:leaky()]\n" +
    "[ERROR] --- <       72B/       72B> <       72B> (    0/    2) :: probe.leaky_two\n" +
    "        +++ leak        64B @ 0x483000038 [probe_test.odin:14:leaky_two()]\n" +
    "        +++ leak         8B @ 0x483000080 [probe_test.odin:15:leaky_two()]\n" +
    "\nFinished 2 tests in 139µs. All tests failed.\n" +
    " - probe.leaky     \tMemory failure in `probe.leaky` with 1 leak and 0 bad frees.\n" +
    " - probe.leaky_two \tMemory failure in `probe.leaky_two` with 2 leaks and 0 bad frees.\n\n"

@(private = "file")
BAD_FREE_RUN ::
    HEAD_2 +
    "[ERROR] --- [2026-12-23 10:41:39] [runner.odin:354:run_test_task()] " +
    "Memory failure in `probe.bogus_free` with 0 leaks and 1 bad free.\n" +
    "[ERROR] --- [2026-12-23 10:41:39] [runner.odin:354:run_test_task()] " +
    "Memory failure in `probe.double_free` with 0 leaks and 1 bad free.\n" +
    "[ERROR] --- [2026-12-23 10:41:39] <        0B/        8B> <        8B> (    1/    1) " +
    ":: probe.double_free\n" +
    "        +++ bad free        @ 0x4DF000038 [probe_test.odin:9:double_free()]\n" +
    "[ERROR] --- [2026-12-23 10:41:39] <        0B/        0B> <        0B> (    0/    0) " +
    ":: probe.bogus_free\n" +
    "        +++ bad free        @ 0x16FBF27A9 [probe_test.odin:16:bogus_free()]\n" +
    "\nFinished 2 tests in 254µs. All tests failed.\n" +
    " - probe.bogus_free  \tMemory failure in `probe.bogus_free` with 0 leaks and 1 bad free.\n" +
    " - probe.double_free \tMemory failure in `probe.double_free` with 0 leaks and 1 bad free.\n\n"

@(private = "file")
EXPECT_RUN ::
    HEAD_2 +
    "[ERROR] --- [2026-12-23 10:41:42] [probe_test.odin:12:fails_expect_value()] " +
    "expected 3 to be 4, got 3\n" +
    "[ERROR] --- [2026-12-23 10:41:42] [probe_test.odin:7:fails_expect()] one is not two\n" +
    "\nFinished 2 tests in 157µs. All tests failed.\n" +
    " - probe.fails_expect       \tone is not two\n" +
    " - probe.fails_expect_value \texpected 3 to be 4, got 3\n\n"

@(private = "file")
ASSERT_RUN ::
    HEAD_1 +
    "[FATAL] --- [2026-12-23 10:41:43] [probe_test.odin:8:asserts()] " +
    "runtime assertion: n must be four\n" +
    "\nFinished 1 test in 154µs. The test failed.\n" +
    " - probe.asserts \truntime assertion: n must be four\n\n"

@(private = "file")
BOUNDS_RUN ::
    HEAD_1 +
    "[FATAL] --- [2026-12-23 10:46:08] [probe_test.odin:10:()] " +
    "Bounds check failed: 4 is out of range 0..<4\n" +
    "\nFinished 1 test in 135µs. The test failed.\n" +
    " - probe.oob_index \tBounds check failed: 4 is out of range 0..<4\n\n"

@(private = "file")
SIGNAL_RUN ::
    HEAD_1 +
    "[FATAL] --- [2026-12-23 10:46:07] Caught signal to stop test #0 " +
    "probe.nil_deref_runtime for: Segmentation_Fault.\n" +
    "\nFinished 1 test in 317µs. The test failed.\n" +
    " - probe.nil_deref_runtime \tSignal caught: Segmentation_Fault\n\n"

@(private = "file")
ASAN_RUN ::
    "=================================================================\n" +
    HEAD_1 +
    "==13120==ERROR: AddressSanitizer: heap-use-after-free on address 0x604000002018 " +
    "at pc 0x000102fd7498 bp 0x00016d719c30 sp 0x00016d719c28\n" +
    "READ of size 8 at 0x604000002018 thread T1\n" +
    "    #0 0x000102fd7494 in probe::use_after_free probe_test.odin:12\n" +
    "    #1 0x000102f3e2f8 in testing::[runner.odin]::run_test_task runner.odin:321\n" +
    "    #2 0x000102fbdb04 in thread::[thread_pool.odin]::pool_thread_runner " +
    "thread_pool.odin:80\n" +
    "\n" +
    "0x604000002018 is located 8 bytes inside of 47-byte region [0x604000002010,0x60400000203f)\n" +
    "freed by thread T1 here:\n" +
    "    #0 0x000103928f10 in free+0x74 (libclang_rt.asan_osx_dynamic.dylib:arm64+0x54f10)\n" +
    "    #1 0x000102ef5634 in runtime::[heap_allocator_unix.odin]::_heap_free " +
    "heap_allocator_unix.odin:37\n" +
    "\n" +
    "SUMMARY: AddressSanitizer: heap-use-after-free probe_test.odin:12 in " +
    "probe::use_after_free\n" +
    "Shadow bytes around the buggy address:\n" +
    "=>0x604000002000: fa fa fd[fd]fd fd fd fd fa fa fa fa fa fa fa fa\n" +
    "Shadow byte legend (one shadow byte represents 8 application bytes):\n" +
    "  Addressable:           00\n" +
    "==13120==ABORTING\n"

@(private = "file")
TIMEOUT_RUN ::
    HEAD_1 +
    "\x1b[31m[ERROR] --- \x1b[0m[2026-12-23 10:46:42] [probe_test.odin:9:hangs()] " +
    "Test timed out after 2.000038s total runtime (timeout setpoint: 2s).\n" +
    "\nFinished 1 test in 2.000238s. The test failed.\n" +
    " - probe.hangs \tTest timed out after 2.000038s total runtime (timeout setpoint: 2s).\n\n"

@(private = "file")
SOME_PASS_RUN ::
    "[INFO ] --- [2026-12-23 10:47:43] Starting test runner with 3 threads. " +
    "Set with -define:ODIN_TEST_THREADS=n.\n" +
    "[ERROR] --- [2026-12-23 10:47:43] [runner.odin:354:run_test_task()] " +
    "Memory failure in `sub.sub_leak` with 1 leak and 0 bad frees.\n" +
    "[ERROR] --- [2026-12-23 10:47:43] <       16B/       16B> <       16B> (    0/    1) " +
    ":: sub.sub_leak\n" +
    "        +++ leak        16B @ 0x4EF000038 [sub_test.odin:9:sub_leak()]\n" +
    "\nFinished 3 tests in 146µs. 1 test failed.\n" +
    " - sub.sub_leak   \tMemory failure in `sub.sub_leak` with 1 leak and 0 bad frees.\n" +
    "\n" +
    "To run only the failed test, use:\n" +
    "\t-define:ODIN_TEST_NAMES=sub.sub_leak,\n" +
    "\n" +
    "If your terminal supports OSC 52, you may use -define:ODIN_TEST_CLIPBOARD to have this " +
    "copied directly to your clipboard.\n\n"

@(private = "file")
LIB_LEAK_RUN ::
    "to stdout from test\n" +
    HEAD_1 +
    "to stderr from test\n" +
    "[ERROR] --- [2026-12-23 10:47:41] [runner.odin:354:run_test_task()] " +
    "Memory failure in `probe.lib_leak` with 1 leak and 0 bad frees.\n" +
    "[ERROR] --- [2026-12-23 10:47:41] <       11B/       11B> <       11B> (    0/    1) " +
    ":: probe.lib_leak\n" +
    "        +++ leak        11B @ 0x69A800038 [probe_test.odin:10:lib_leak()]\n" +
    "\nFinished 1 test in 211µs. The test failed.\n" +
    " - probe.lib_leak \tMemory failure in `probe.lib_leak` with 1 leak and 0 bad frees.\n\n"

@(private = "file")
NIL_DEREF_ERROR ::
    "/p/nilderef/probe_test.odin(8:7) Error: Dereferencing 'p', which is always nil here \n" +
    "\tx := p^ \n" +
    "\t     ^ \n"

@(private = "file")
UNINIT_ERROR ::
    "/p/uninit/probe_test.odin(8:7) Error: Reading 'x' before anything is stored in it \n" +
    "\ty := x + 1 \n" +
    "\t     ^ \n"

@(private = "file")
parsed :: proc(text: string) -> Test_Run_Report {
    return parse_test_run(text, context.allocator)
}

@(private = "file")
expect_events :: proc(t: ^testing.T, got: []Test_Event, want: []Test_Event) {
    testing.expect_value(t, len(got), len(want))
    for w, i in want {
        if i >= len(got) {
            break
        }
        testing.expectf(t, got[i] == w, "events[%d] = %v, want %v", i, got[i], w)
    }
}

@(private = "file")
events_of :: proc(report: Test_Run_Report, test: string) -> []Test_Event {
    found := make([dynamic]Test_Event, context.temp_allocator)
    for event in report.events {
        if event.test == test {
            _, _ = append(&found, event)
        }
    }
    return found[:]
}

@(test)
clean_run_finishes_with_no_events :: proc(t: ^testing.T) {
    report := parsed(CLEAN_RUN)
    defer destroy_test_run_report(&report)

    testing.expect_value(t, report.finished, true)
    testing.expect_value(t, report.tests_run, 1)
    testing.expect_value(t, report.tests_passed, 1)
    testing.expect_value(t, report.tests_failed, 0)
    testing.expect_value(t, report.has_seed, true)
    testing.expect_value(t, report.seed, 897524980127289)
    testing.expect_value(t, report.no_tests, false)
    testing.expect_value(t, len(report.events), 0)
    testing.expect_value(t, len(report.failing), 0)
}

@(test)
leaks_are_sorted_within_each_test_and_tied_to_it :: proc(t: ^testing.T) {
    report := parsed(LEAK_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Leak,
                test = "probe.leaky_two",
                bytes = 64,
                site = {"probe_test.odin", 14, "leaky_two"},
            },
            {
                kind = .Leak,
                test = "probe.leaky_two",
                bytes = 8,
                site = {"probe_test.odin", 15, "leaky_two"},
            },
            {
                kind = .Leak,
                test = "probe.leaky",
                bytes = 32,
                site = {"probe_test.odin", 7, "leaky"},
            },
        },
    )
    testing.expect_value(t, report.finished, true)
    testing.expect_value(t, report.tests_run, 2)
    testing.expect_value(t, report.tests_passed, 0)
    testing.expect_value(t, report.tests_failed, 2)
    testing.expect_value(t, len(report.failing), 2)
    if len(report.failing) == 2 {
        testing.expect_value(t, report.failing[0].name, "probe.leaky")
        testing.expect_value(
            t,
            report.failing[1].reason,
            "Memory failure in `probe.leaky_two` with 2 leaks and 0 bad frees.",
        )
    }
}

@(test)
leaks_of_one_test_come_out_the_same_whatever_order_the_runner_printed_them :: proc(t: ^testing.T) {
    long := parsed(LEAK_RUN)
    defer destroy_test_run_report(&long)
    short := parsed(SHORT_LEAK_RUN)
    defer destroy_test_run_report(&short)

    expect_events(t, events_of(short, "probe.leaky_two"), events_of(long, "probe.leaky_two"))
    expect_events(t, events_of(short, "probe.leaky"), events_of(long, "probe.leaky"))
    testing.expect_value(t, len(short.events), 3)
}

@(test)
short_logs_and_a_pinned_seed_parse :: proc(t: ^testing.T) {
    report := parsed(SHORT_LEAK_RUN)
    defer destroy_test_run_report(&report)

    testing.expect_value(t, report.has_seed, true)
    testing.expect_value(t, report.seed, 12345)
    testing.expect_value(t, report.finished, true)
    testing.expect_value(t, len(report.failing), 2)
}

@(test)
bad_frees_carry_a_site_and_no_size :: proc(t: ^testing.T) {
    report := parsed(BAD_FREE_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Bad_Free,
                test = "probe.double_free",
                site = {"probe_test.odin", 9, "double_free"},
            },
            {
                kind = .Bad_Free,
                test = "probe.bogus_free",
                site = {"probe_test.odin", 16, "bogus_free"},
            },
        },
    )
    testing.expect_value(t, report.tests_failed, 2)
}

@(test)
failed_expectations_become_failures_tied_by_the_summary_reason :: proc(t: ^testing.T) {
    report := parsed(EXPECT_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Test_Failure,
                test = "probe.fails_expect_value",
                site = {"probe_test.odin", 12, "fails_expect_value"},
                message = "expected 3 to be 4, got 3",
            },
            {
                kind = .Test_Failure,
                test = "probe.fails_expect",
                site = {"probe_test.odin", 7, "fails_expect"},
                message = "one is not two",
            },
        },
    )
    testing.expect_value(t, report.tests_failed, 2)
}

@(test)
a_failed_assertion_is_fatal :: proc(t: ^testing.T) {
    report := parsed(ASSERT_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Test_Failure,
                test = "probe.asserts",
                site = {"probe_test.odin", 8, "asserts"},
                message = "runtime assertion: n must be four",
                fatal = true,
            },
        },
    )
    testing.expect_value(t, report.tests_run, 1)
    testing.expect_value(t, report.tests_failed, 1)
}

@(test)
a_bounds_failure_has_an_empty_proc_name :: proc(t: ^testing.T) {
    report := parsed(BOUNDS_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Test_Failure,
                test = "probe.oob_index",
                site = {"probe_test.odin", 10, ""},
                message = "Bounds check failed: 4 is out of range 0..<4",
                fatal = true,
            },
        },
    )
}

@(test)
a_caught_signal_names_the_test_and_the_signal :: proc(t: ^testing.T) {
    report := parsed(SIGNAL_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Signal,
                test = "probe.nil_deref_runtime",
                name = "Segmentation_Fault",
                fatal = true,
            },
        },
    )
    testing.expect_value(t, report.finished, true)
    testing.expect_value(t, report.tests_failed, 1)
    if len(report.failing) == 1 {
        testing.expect_value(t, report.failing[0].reason, "Signal caught: Segmentation_Fault")
    }
}

@(test)
an_address_sanitizer_abort_has_a_kind_and_a_summary_site_and_no_finish :: proc(t: ^testing.T) {
    report := parsed(ASAN_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Sanitizer,
                name = "heap-use-after-free",
                site = {"probe_test.odin", 12, "probe::use_after_free"},
            },
        },
    )
    testing.expect_value(t, report.finished, false)
    testing.expect_value(t, report.has_seed, true)
}

@(test)
a_timeout_line_is_read_through_its_colors :: proc(t: ^testing.T) {
    report := parsed(TIMEOUT_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Timeout,
                test = "probe.hangs",
                site = {"probe_test.odin", 9, "hangs"},
                message = "Test timed out after 2.000038s total runtime (timeout setpoint: 2s).",
            },
        },
    )
    testing.expect_value(t, report.finished, true)
    testing.expect_value(t, report.tests_failed, 1)
}

@(test)
a_run_with_passing_tests_counts_them_and_skips_the_rerun_hint :: proc(t: ^testing.T) {
    report := parsed(SOME_PASS_RUN)
    defer destroy_test_run_report(&report)

    testing.expect_value(t, report.tests_run, 3)
    testing.expect_value(t, report.tests_passed, 2)
    testing.expect_value(t, report.tests_failed, 1)
    testing.expect_value(t, len(report.failing), 1)
    testing.expect_value(t, report.has_seed, false)
    testing.expect_value(t, len(report.events), 1)
}

@(test)
lines_the_test_code_prints_itself_are_ignored :: proc(t: ^testing.T) {
    report := parsed(LIB_LEAK_RUN)
    defer destroy_test_run_report(&report)

    expect_events(
        t,
        report.events[:],
        {
            {
                kind = .Leak,
                test = "probe.lib_leak",
                bytes = 11,
                site = {"probe_test.odin", 10, "lib_leak"},
            },
        },
    )
    testing.expect_value(t, report.finished, true)
}

@(test)
no_tests_to_run_is_flagged_and_does_not_finish :: proc(t: ^testing.T) {
    report := parsed("No tests to run.\nNo test found for the name: \"nope\"\n")
    defer destroy_test_run_report(&report)

    testing.expect_value(t, report.no_tests, true)
    testing.expect_value(t, report.finished, false)
    testing.expect_value(t, len(report.events), 0)
}

@(test)
a_vet_error_is_a_compile_error_and_not_a_run :: proc(t: ^testing.T) {
    report := parsed(NIL_DEREF_ERROR)
    defer destroy_test_run_report(&report)
    testing.expect_value(t, report.finished, false)
    testing.expect_value(t, len(report.events), 0)

    errors := parse_compile_errors(report.text, context.allocator)
    defer delete(errors, context.allocator)
    testing.expect_value(t, len(errors), 1)
    if len(errors) == 1 {
        testing.expect_value(
            t,
            errors[0],
            Compile_Error {
                file = "/p/nilderef/probe_test.odin",
                line = 8,
                col = 7,
                message = "Dereferencing 'p', which is always nil here",
            },
        )
    }
}

@(test)
an_uninitialized_read_is_a_compile_error :: proc(t: ^testing.T) {
    errors := parse_compile_errors(UNINIT_ERROR, context.allocator)
    defer delete(errors, context.allocator)

    testing.expect_value(t, len(errors), 1)
    if len(errors) == 1 {
        testing.expect_value(t, errors[0].message, "Reading 'x' before anything is stored in it")
        testing.expect_value(t, errors[0].col, 7)
    }
}

@(test)
runner_output_holds_no_compile_errors :: proc(t: ^testing.T) {
    for text in ([]string{LEAK_RUN, EXPECT_RUN, TIMEOUT_RUN, ASAN_RUN}) {
        errors := parse_compile_errors(text, context.allocator)
        defer delete(errors, context.allocator)
        testing.expect_value(t, len(errors), 0)
    }
}

@(test)
ansi_escapes_are_stripped :: proc(t: ^testing.T) {
    cases := [][2]string {
        {"\x1b[31mA\x1b[0mB", "AB"},
        {"\x1b[?25lX\x1b[2K", "X"},
        {"a\x1b[38;5;196mb", "ab"},
        {"plain", "plain"},
        {"", ""},
        {"A\x1b[3", "A"},
        {"A\x1b", "A"},
        {"A\x1bB", "AB"},
    }
    for c in cases {
        got := strip_ansi(c[0], context.allocator)
        defer delete(got, context.allocator)
        testing.expectf(t, got == c[1], "strip_ansi(%q) = %q, want %q", c[0], got, c[1])
    }
}

@(test)
empty_and_garbage_input_gives_an_empty_report :: proc(t: ^testing.T) {
    garbage := []string {
        "",
        "\n\n\n",
        "\x00\xff\xfe\x1b[",
        "[ERROR] --- [\n[\n]\n==\n==1==\n+++ leak\n   +++ bad free @\n   +++ \n",
        "Finished \nFinished 9 tests in \nFinished x tests in 1s. All tests failed.\n",
        "Finished 9 tests in 1s. Nobody knows.\nSUMMARY: AddressSanitizer: \n - \n - x\n",
        "[FATAL] --- Caught signal to stop test #\n[ERROR] --- <\n[ERROR] --- <1> ::\n",
        "The random seed sent to every test is: \nNo tests\n",
        "[ERROR] --- Caught signal to stop test #5 for: x\n",
    }
    for text in garbage {
        report := parsed(text)
        testing.expectf(t, len(report.events) == 0, "%q: events %v", text, report.events)
        testing.expectf(t, len(report.failing) == 0, "%q: failing %v", text, report.failing)
        testing.expectf(t, !report.finished, "%q: finished", text)
        testing.expectf(t, !report.no_tests, "%q: no_tests", text)
        testing.expectf(t, !report.has_seed, "%q: has_seed", text)
        destroy_test_run_report(&report)

        errors := parse_compile_errors(text, context.allocator)
        defer delete(errors, context.allocator)
        testing.expectf(t, len(errors) == 0, "%q: compile errors %v", text, errors)
    }
}

@(test)
truncated_output_parses_without_a_panic :: proc(t: ^testing.T) {
    for whole in ([]string{LEAK_RUN, TIMEOUT_RUN, ASAN_RUN, SOME_PASS_RUN}) {
        full := parsed(whole)
        for cut in 0 ..= len(whole) {
            report := parsed(whole[:cut])
            testing.expectf(t, len(report.events) <= len(full.events), "cut %d: extra events", cut)
            testing.expectf(
                t,
                len(report.failing) <= len(full.failing),
                "cut %d: extra failing",
                cut,
            )
            testing.expectf(
                t,
                !report.finished || strings.contains(whole[:cut], "Finished "),
                "cut %d",
                cut,
            )
            destroy_test_run_report(&report)
        }
        destroy_test_run_report(&full)
    }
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

Compile_Error :: struct {
    file:    string,
    line:    u32,
    col:     u32,
    message: string,
}

COMPILE_ERROR_MARK :: ") Error: "
