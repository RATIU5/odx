package odx

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:time"

// The compilers this release supports, as their `odin version` text. COMPILER_MASTER is an Odin
// master build from source and COMPILER_RELEASE is the dev-2026-12a release. Support is dropped
// only in a major release.
COMPILER_MASTER :: "dev-2026-12:f2facfbc6"
COMPILER_RELEASE :: "dev-2026-12-nightly:0cb00f8"
SUPPORTED_COMPILERS :: [?]string{COMPILER_MASTER, COMPILER_RELEASE}

is_supported_compiler :: proc(running: string) -> bool {
    for supported in SUPPORTED_COMPILERS {
        if running == supported {
            return true
        }
    }
    return false
}

// `running` is the running compiler's version text, and `pin` is odx.json's `odin`, absent without
// odx.json. A mismatch is reported alone, because support only matters for the compiler that will
// run.
check_compiler :: proc(
    errors: ^[dynamic]Error,
    running: string,
    pin: Maybe(string),
    allocator: runtime.Allocator,
) {
    if p, pinned := pin.?; pinned && p != running {
        message := fmt.aprintf(
            "%s pins odin %s, but the running compiler is %s",
            CONFIG_FILE,
            p,
            running,
            allocator = allocator,
        )
        _, _ = append(errors, Error{.Compiler_Mismatch, message})
    } else if !is_supported_compiler(running) {
        supported := SUPPORTED_COMPILERS
        message := fmt.aprintf(
            "odin %s is outside the range this release supports: %s",
            running,
            strings.join(supported[:], ", ", context.temp_allocator),
            allocator = allocator,
        )
        _, _ = append(errors, Error{.Compiler_Unsupported, message})
    }
}

parse_odin_version :: proc(stdout: string) -> (version: string, ok: bool) {
    NAME_END :: " version "
    text := strings.trim_right_space(stdout)
    at := strings.last_index(text, NAME_END)
    if at <= 0 || strings.contains_rune(text, '\n') {
        return "", false
    }
    return text[at + len(NAME_END):], true
}

// What `odin root` printed, without a trailing `/`, or a message saying why odx couldn't read it.
// The error only stops a run that has packages to check.
Odin_Root :: struct {
    path:  string,
    error: string,
}

read_odin_root :: proc(odin: string, allocator: runtime.Allocator, dir := "") -> Odin_Root {
    probe := probe_odin(odin, "root", allocator, dir)
    if probe.error != "" {
        return {error = probe.error}
    }
    text := strings.trim_space(probe.stdout)
    if probe.status != (Exited{0}) || text == "" {
        b := strings.builder_make(allocator)
        fmt.sbprintf(&b, "'%s root' failed: %s", odin, status_text(probe.status, allocator))
        write_stderr_tail(&b, probe.stderr)
        return {error = strings.to_string(b)}
    }
    return {path = strings.trim_right(text, "/")}
}

// How long `odin version` and `odin root` may each take.
ODIN_PROBE_TIMEOUT :: 10 * time.Second

// How `odin <subcommand>` ended. `error` says why odx has no answer from it, and is "" otherwise.
Odin_Probe :: struct {
    stdout: string,
    stderr: string,
    status: Child_Status,
    error:  string,
}

// Runs `odin <subcommand>` within `ODIN_PROBE_TIMEOUT`. A probe whose streams odx couldn't read has
// an `error`, so an empty `stdout` is always what the compiler wrote. Allocates with `allocator`.
probe_odin :: proc(
    odin, subcommand: string,
    allocator: runtime.Allocator,
    dir := "",
) -> (
    probe: Odin_Probe,
) {
    limit := debug_timeout("ODX_PROBE_TIMEOUT_MS", ODIN_PROBE_TIMEOUT)
    end, _ := run_captured(
        {command = {odin, subcommand}, working_dir = dir},
        {.Stdout, .Stderr},
        limit,
        nil,
        allocator,
    )
    switch {
    case end.error != "":
        probe.error = fmt.aprintf("'%s %s' %s", odin, subcommand, end.error, allocator = allocator)
    case end.timed_out:
        b := strings.builder_make(allocator)
        fmt.sbprintf(&b, "'%s %s' ", odin, subcommand)
        write_timeout(&b, limit)
        probe.error = strings.to_string(b)
    case:
        probe.stdout, probe.stderr = end.captured[.Stdout], end.captured[.Stderr]
        probe.status = end.status
    }
    return
}
