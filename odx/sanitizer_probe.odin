package odx

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:time"

SANITIZER_BUILD_TIMEOUT :: 60 * time.Second
SANITIZER_RUN_TIMEOUT :: 10 * time.Second

@(private = "file")
SANITIZER_PROBE_SOURCE :: "package main\n\nmain :: proc() {}\n"

Sanitizer_Override :: enum u8 {
    Probe,
    Off,
    On,
    Fail,
}

// `note` is the one stderr line that says tests run without the sanitizer, or "". `error` says
// why odx couldn't set the preflight up.
Sanitizer_Plan :: struct {
    enabled: bool,
    note:    string,
    reason:  string,
    error:   string,
}

@(require_results)
parse_sanitizer_override :: proc(text: string) -> Sanitizer_Override {
    switch text {
    case "off":
        return .Off
    case "on":
        return .On
    case "fail":
        return .Fail
    }
    return .Probe
}

@(require_results)
sanitizer_note :: proc(
    reason: string,
    allocator: runtime.Allocator,
    subject := "tests run",
) -> string {
    return fmt.aprintf(
        "odx: -sanitize:address doesn't work here (%s), so %s without it\n",
        reason,
        subject,
        allocator = allocator,
    )
}

// "" when the probe built, and otherwise the short reason it didn't.
@(private = "file", require_results)
sanitizer_build_failure :: proc(build: Child_End) -> string {
    switch {
    case build.error != "":
        return "not found"
    case build.timed_out:
        return "hangs"
    }
    if exited, ok := build.status.(Exited); ok && exited.code == 127 {
        return "not found"
    }
    if exited, ok := build.status.(Exited); !ok || exited.code != 0 {
        return "link failed"
    }
    return ""
}

@(private = "file", require_results)
sanitizer_run_failure :: proc(run: Child_End, allocator: runtime.Allocator) -> string {
    switch {
    case run.error != "":
        return "not found"
    case run.timed_out:
        return "hangs"
    }
    switch status in run.status {
    case Exited:
        if status.code != 0 {
            return fmt.aprintf("exited %d", status.code, allocator = allocator)
        }
    case Signaled:
        return fmt.aprintf("exited %d", 128 + status.signal, allocator = allocator)
    }
    return ""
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

// Builds and runs a tiny program with `-sanitize:address`, each under a limit with its whole
// process group killed at it, so an ASan runtime that hangs at startup dies. The files live in
// `dir`, which the caller removes.
@(require_results)
plan_sanitizer :: proc(
    odin, odx_path, dir: string,
    allocator: runtime.Allocator,
    subject := "tests run",
) -> (
    plan: Sanitizer_Plan,
) {
    switch parse_sanitizer_override(debug_env("ODX_TEST_SANITIZER")) {
    case .Off:
        return
    case .On:
        plan.enabled = true
        return
    case .Fail:
        plan.note = sanitizer_note("link failed", allocator, subject)
        plan.reason = "link failed"
        return
    case .Probe:
    }
    source_dir := fmt.aprintf("%s/probe", dir, allocator = allocator)
    if err := os.make_directory(source_dir); err != nil {
        plan.error = fmt.aprintf(
            "odx can't make a directory for the sanitizer check: %s",
            os.error_string(err),
            allocator = allocator,
        )
        return
    }
    source := fmt.aprintf("%s/main.odin", source_dir, allocator = allocator)
    if err := os.write_entire_file(source, SANITIZER_PROBE_SOURCE); err != nil {
        plan.error = fmt.aprintf(
            "odx can't write the sanitizer check: %s",
            os.error_string(err),
            allocator = allocator,
        )
        return
    }
    binary := fmt.aprintf("%s/probe-bin", dir, allocator = allocator)
    build, _ := run_captured(
        {
            command = group_command(
                odx_path,
                {
                    odin,
                    "build",
                    source_dir,
                    fmt.aprintf("-out:%s", binary, allocator = allocator),
                    "-sanitize:address",
                },
                allocator,
            ),
        },
        {},
        SANITIZER_BUILD_TIMEOUT,
        nil,
        allocator,
        group = true,
    )
    reason := sanitizer_build_failure(build)
    if reason == "" {
        run, _ := run_captured(
            {command = group_command(odx_path, {binary}, allocator)},
            {},
            SANITIZER_RUN_TIMEOUT,
            nil,
            allocator,
            group = true,
        )
        reason = sanitizer_run_failure(run, allocator)
    }
    if reason == "" {
        plan.enabled = true
    } else {
        plan.note = sanitizer_note(reason, allocator, subject)
        plan.reason = reason
    }
    return
}

@(require_results)
skipped_sanitizer_error :: proc(
    plan: Sanitizer_Plan,
    config: Config,
    allocator: runtime.Allocator,
) -> (
    error: Error,
    found: bool,
) {
    if !config.require_sanitizer || plan.enabled || plan.reason == "" {
        return
    }
    message := fmt.aprintf(
        "-sanitize:address doesn't work here (%s) and odx.json sets 'require_sanitizer'",
        plan.reason,
        allocator = allocator,
    )
    return Error{.Sanitizer_Skipped, message}, true
}
