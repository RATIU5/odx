package odx

import "base:runtime"
import "core:os"
import "core:testing"

@(private = "file")
ok_end :: proc() -> Child_End {
    return Child_End{status = Exited{0}}
}

@(test)
a_build_and_run_that_both_exit_zero_leave_the_sanitizer_on :: proc(t: ^testing.T) {
    testing.expect_value(t, sanitizer_failure(ok_end(), ok_end(), context.temp_allocator), "")
}

@(test)
a_build_that_fails_is_a_link_failure :: proc(t: ^testing.T) {
    failed := Child_End {
        status = Exited{1},
    }
    testing.expect_value(
        t,
        sanitizer_failure(failed, ok_end(), context.temp_allocator),
        "link failed",
    )
    crashed := Child_End {
        status = Signaled{11},
    }
    testing.expect_value(
        t,
        sanitizer_failure(crashed, ok_end(), context.temp_allocator),
        "link failed",
    )
}

@(test)
a_build_that_cannot_start_is_not_found :: proc(t: ^testing.T) {
    lost := Child_End {
        error = "couldn't start: nope",
    }
    testing.expect_value(t, sanitizer_failure(lost, ok_end(), context.temp_allocator), "not found")
    missing := Child_End {
        status = Exited{127},
    }
    testing.expect_value(
        t,
        sanitizer_failure(missing, ok_end(), context.temp_allocator),
        "not found",
    )
}

@(test)
a_build_or_a_run_over_its_limit_hangs :: proc(t: ^testing.T) {
    slow := Child_End {
        timed_out = true,
        status    = Signaled{9},
    }
    testing.expect_value(t, sanitizer_failure(slow, ok_end(), context.temp_allocator), "hangs")
    testing.expect_value(t, sanitizer_failure(ok_end(), slow, context.temp_allocator), "hangs")
}

@(test)
a_run_that_exits_nonzero_or_dies_reports_its_code :: proc(t: ^testing.T) {
    failed := Child_End {
        status = Exited{3},
    }
    testing.expect_value(
        t,
        sanitizer_failure(ok_end(), failed, context.temp_allocator),
        "exited 3",
    )
    aborted := Child_End {
        status = Signaled{6},
    }
    testing.expect_value(
        t,
        sanitizer_failure(ok_end(), aborted, context.temp_allocator),
        "exited 134",
    )
    lost := Child_End {
        error = "couldn't start: nope",
    }
    testing.expect_value(t, sanitizer_failure(ok_end(), lost, context.temp_allocator), "not found")
}

@(test)
the_run_is_not_judged_when_the_build_failed :: proc(t: ^testing.T) {
    failed := Child_End {
        status = Exited{1},
    }
    nonsense := Child_End {
        status = Exited{9},
    }
    testing.expect_value(
        t,
        sanitizer_failure(failed, nonsense, context.temp_allocator),
        "link failed",
    )
}

@(test)
the_override_names_off_on_and_fail_and_anything_else_probes :: proc(t: ^testing.T) {
    testing.expect_value(t, parse_sanitizer_override("off"), Sanitizer_Override.Off)
    testing.expect_value(t, parse_sanitizer_override("on"), Sanitizer_Override.On)
    testing.expect_value(t, parse_sanitizer_override("fail"), Sanitizer_Override.Fail)
    testing.expect_value(t, parse_sanitizer_override(""), Sanitizer_Override.Probe)
    testing.expect_value(t, parse_sanitizer_override("maybe"), Sanitizer_Override.Probe)
}

@(test)
the_fallback_note_names_the_reason_on_one_line :: proc(t: ^testing.T) {
    testing.expect_value(
        t,
        sanitizer_note("hangs", context.temp_allocator),
        "odx: -sanitize:address doesn't work here (hangs), so tests run without it\n",
    )
}

@(test)
the_fallback_note_can_say_what_runs_without_it :: proc(t: ^testing.T) {
    testing.expect_value(
        t,
        sanitizer_note("hangs", context.temp_allocator, "the program runs"),
        "odx: -sanitize:address doesn't work here (hangs), so the program runs without it\n",
    )
}

// "" when the probe built and ran, and otherwise the short reason it didn't. The run is judged
// only when the build passed.
@(require_results)
sanitizer_failure :: proc(build, run: Child_End, allocator: runtime.Allocator) -> string {
    if reason := sanitizer_build_failure(build); reason != "" {
        return reason
    }
    return sanitizer_run_failure(run, allocator)
}

@(test)
a_skipped_sanitizer_is_an_error_only_when_the_config_requires_it :: proc(t: ^testing.T) {
    skipped := Sanitizer_Plan {
        note   = sanitizer_note("link failed", context.temp_allocator),
        reason = "link failed",
    }
    _, error_wanted := skipped_sanitizer_error(skipped, Config{}, context.temp_allocator)
    testing.expect(t, !error_wanted)

    error, found := skipped_sanitizer_error(
        skipped,
        Config{require_sanitizer = true},
        context.temp_allocator,
    )
    testing.expect(t, found)
    testing.expect_value(t, error.code, Error_Code.Sanitizer_Skipped)
    testing.expect_value(
        t,
        error.message,
        "-sanitize:address doesn't work here (link failed) and odx.json sets 'require_sanitizer'",
    )

    _, ran := skipped_sanitizer_error(
        Sanitizer_Plan{enabled = true},
        Config{require_sanitizer = true},
        context.temp_allocator,
    )
    testing.expect(t, !ran)
}

@(test)
an_unwritable_sanitizer_note_is_an_error_not_a_silent_stop :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    closed, open_error := os.open("/dev/null", {.Read})
    testing.expect_value(t, open_error, nil)
    defer _ = os.close(closed)
    result: Result
    plan := Sanitizer_Plan {
        note = "note\n",
    }
    go_on := settle_sanitizer_plan(plan, Config{}, &result, context.temp_allocator, closed)
    testing.expect(t, !go_on)
    testing.expect_value(t, len(result.errors), 1)
    if len(result.errors) == 1 {
        testing.expect_value(t, result.errors[0].code, Error_Code.Sanitizer_Skipped)
    }

    result = {}
    go_on = settle_sanitizer_plan(plan, Config{}, &result, context.temp_allocator, os.stdout)
    testing.expect(t, go_on)
    testing.expect_value(t, len(result.errors), 0)
}
