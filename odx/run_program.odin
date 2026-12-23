package odx

import "base:runtime"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:sys/posix"
import "core:time"

RUN_BUILD_TIMEOUT :: 120 * time.Second
RUN_TIMEOUT :: 60 * time.Second

REPORT_ENV :: "ODX_REPORT"
USER_COLLECTION :: "odxuser"

@(private = "file")
NEEDS_MAIN :: "odx run needs a public `main` in a package directory"

Build_Run :: struct {
    error: string,
}

@(require_results)
select_run_package :: proc(
    packages: []Package,
    dir: string,
    allocator: runtime.Allocator,
) -> (
    index: u32,
    message: string,
) {
    candidates := make([dynamic]u32, context.temp_allocator)
    for pkg, i in packages {
        if main_anchor(pkg).path != "" {
            _, _ = append(&candidates, u32(i))
        }
    }
    if dir != "" {
        for i in candidates {
            if packages[i].dir == dir {
                return i, ""
            }
        }
        return 0, fmt.aprintf("%s; '%s' has none", NEEDS_MAIN, dir, allocator = allocator)
    }
    switch len(candidates) {
    case 0:
        return 0, fmt.aprintf("%s; no package has one", NEEDS_MAIN, allocator = allocator)
    case 1:
        return candidates[0], ""
    }
    dirs := make([dynamic]string, context.temp_allocator)
    for i in candidates {
        _, _ = append(&dirs, packages[i].dir)
    }
    return 0, fmt.aprintf(
        "odx run found several packages with a public `main`: %s; name one with `odx run DIR`",
        strings.join(dirs[:], ", ", context.temp_allocator),
        allocator = allocator,
    )
}

main_anchor :: proc(pkg: Package) -> Run_Anchor {
    if _, compiled := pkg.compile.(Compiled); !compiled || pkg.name != "main" {
        return {}
    }
    for file in pkg.files {
        if !file.parsed || file.targets == {} || file.is_test {
            continue
        }
        for decl in file.ir.decls {
            if decl.name == "main" &&
               decl.kind == .Proc &&
               decl.parent == NO_DECL &&
               decl.privacy == .Public {
                return Run_Anchor{file.path, decl.first_line, decl.col}
            }
        }
    }
    return {}
}

@(require_results)
select_run_target :: proc(
    root, dir: string,
    packages: []Package,
    allocator: runtime.Allocator,
) -> (
    index: u32,
    message: string,
) {
    if dir == "" {
        return select_run_package(packages, "", allocator)
    }
    cwd, cwd_err := os.get_working_directory(allocator)
    rel, inside := repo_relative_dir(root, cwd, dir, allocator)
    switch {
    case cwd_err != nil || !inside:
        return 0, fmt.aprintf(
            "%s; '%s' is outside the repo",
            NEEDS_MAIN,
            dir,
            allocator = allocator,
        )
    case disk_kind(fmt.tprintf("%s/%s", root, rel)) != .Dir:
        return 0, fmt.aprintf(
            "%s; '%s' is not a directory",
            NEEDS_MAIN,
            dir,
            allocator = allocator,
        )
    }
    return select_run_package(packages, rel, allocator)
}

@(require_results)
repo_relative_dir :: proc(
    root, cwd, dir: string,
    allocator: runtime.Allocator,
) -> (
    rel: string,
    inside: bool,
) {
    path := dir if strings.has_prefix(dir, "/") else strings.join({cwd, dir}, "/", allocator)
    cleaned, err := filepath.clean(path, allocator)
    if err != nil {
        return
    }
    if cleaned == root {
        return ".", true
    }
    prefix := fmt.tprintf("%s/", root)
    if strings.has_prefix(cleaned, prefix) {
        return cleaned[len(prefix):], true
    }
    return
}

@(require_results)
wrapper_source :: proc(name: string, allocator: runtime.Allocator) -> string {
    text, _ := strings.replace_all(RUN_WRAPPER, RUN_WRAPPER_NAME_MARK, name, allocator)
    return text
}

@(require_results)
run_build_command :: proc(
    odin, wrapper_dir, out, collection_dir: string,
    config: Config,
    sanitize: bool,
    allocator: runtime.Allocator,
) -> []string {
    context.allocator = allocator
    args := make([dynamic]string, allocator)
    _, _ = append(
        &args,
        odin,
        "build",
        wrapper_dir,
        fmt.aprintf("-out:%s", out, allocator = allocator),
        "-debug",
        "-ignore-unused-defineables",
        fmt.aprintf("-collection:%s=%s", USER_COLLECTION, collection_dir, allocator = allocator),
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

read_build_end :: proc(
    end: Child_End,
    allocator: runtime.Allocator,
) -> (
    run: Build_Run,
    stop: bool,
) {
    b := strings.builder_make(allocator)
    switch {
    case end.error != "":
        return Build_Run{end.error}, false
    case end.timed_out:
        write_timeout(&b, RUN_BUILD_TIMEOUT)
    case:
        switch status in end.status {
        case Signaled:
            fmt.sbprintf(&b, "died by signal %d", status.signal)
        case Exited:
            if status.code != 0 {
                fmt.sbprintf(&b, "exited %d", status.code)
                text := strings.concatenate(
                    {end.captured[.Stdout], end.captured[.Stderr]},
                    allocator,
                )
                write_output_head(&b, text)
            }
        }
    }
    return Build_Run{strings.to_string(b)}, false
}

@(require_results)
with_report_env :: proc(env: []string, path: string, allocator: runtime.Allocator) -> []string {
    kept := make([dynamic]string, allocator)
    prefix := fmt.tprintf("%s=", REPORT_ENV)
    for entry in env {
        if !strings.has_prefix(entry, prefix) {
            _, _ = append(&kept, entry)
        }
    }
    _, _ = append(&kept, fmt.aprintf("%s%s", prefix, path, allocator = allocator))
    return kept[:]
}

@(require_results)
with_sanitizer_env :: proc(
    env: []string,
    log_path: string,
    allocator: runtime.Allocator,
) -> []string {
    kept := make([dynamic]string, allocator)
    options := ""
    for entry in env {
        if strings.has_prefix(entry, "ASAN_OPTIONS=") {
            options = entry[len("ASAN_OPTIONS="):]
        } else {
            _, _ = append(&kept, entry)
        }
    }
    _, _ = append(
        &kept,
        fmt.aprintf(
            "ASAN_OPTIONS=%s:detect_leaks=0:log_path='%s'",
            options,
            log_path,
            allocator = allocator,
        ),
    )
    return kept[:]
}

@(private = "file", require_results)
read_sanitizer_log :: proc(dir: string, allocator: runtime.Allocator) -> string {
    entries, err := os.read_all_directory_by_path(dir, allocator)
    if err != nil {
        return ""
    }
    texts := make([dynamic]string, allocator)
    for entry in entries {
        if data, read_err := os.read_entire_file(entry.fullpath, allocator); read_err == nil {
            _, _ = append(&texts, string(data))
        }
    }
    return strings.concatenate(texts[:], allocator)
}

@(private = "file", require_results)
write_wrapper :: proc(
    temporary_dir, name: string,
    allocator: runtime.Allocator,
) -> (
    wrapper_dir: string,
    err: os.Error,
) {
    wrapper_dir = fmt.aprintf("%s/wrapper", temporary_dir, allocator = allocator)
    os.make_directory(wrapper_dir) or_return
    file := fmt.tprintf("%s/odx_run.odin", wrapper_dir)
    os.write_entire_file(file, wrapper_source(name, context.temp_allocator)) or_return
    return
}

@(private = "file", require_results)
build_program :: proc(
    odx_path: string,
    build: []string,
    root: string,
    allocator: runtime.Allocator,
) -> (
    message: string,
) {
    work: virtual.Arena
    arena_init_or_die(&work)
    defer virtual.arena_destroy(&work)
    scratch := virtual.arena_allocator(&work)
    budget: Child_Budget
    init_child_budget(&budget, 1)
    pool_config := Pool_Config(Build_Run) {
        commands    = make([][]string, 1, scratch),
        working_dir = root,
        captured    = {.Stdout, .Stderr},
        group       = true,
        read        = read_build_end,
        timeout     = RUN_BUILD_TIMEOUT,
        budget      = &budget,
    }
    command := make([]string, len(build) + 2, scratch)
    command[0], command[1] = odx_path, GROUP_COMMAND
    copy(command[2:], build)
    pool_config.commands[0] = command
    pool: Pool(Build_Run)
    start_pool(&pool, pool_config, scratch)
    join_pool(&pool)
    defer destroy_pool(&pool)
    assert(len(pool.runs) > 0)
    return strings.clone(pool.runs[0].error, allocator)
}

@(private = "file")
program_timeout :: proc() -> time.Duration {
    return debug_timeout("ODX_TEST_TIMEOUT_MS", RUN_TIMEOUT)
}

@(private = "file", require_results)
start_program :: proc(
    odx_path, program, report, sanitizer_dir: string,
    args: []string,
    allocator: runtime.Allocator,
) -> Child_End {
    env, env_err := os.environ(allocator)
    if env_err != nil {
        message := fmt.aprintf(
            "couldn't start: %s",
            os.error_string(env_err),
            allocator = allocator,
        )
        return Child_End{error = message}
    }
    command := make([]string, len(args) + 3, allocator)
    command[0], command[1], command[2] = odx_path, GROUP_COMMAND, program
    copy(command[3:], args)
    env = with_report_env(env, report, allocator)
    if sanitizer_dir != "" {
        log_path := fmt.aprintf("%s/log", sanitizer_dir, allocator = allocator)
        env = with_sanitizer_env(env, log_path, allocator)
    }
    desc := os.Process_Desc {
        command = command,
        env     = env,
        stdin   = os.stdin,
        stdout  = os.stdout,
        stderr  = os.stderr,
    }
    own_group := posix.getpgrp()
    end, _ := run_captured(desc, {}, program_timeout(), nil, allocator, group = true)
    foreground(own_group)
    return end
}

@(private = "file")
run_error :: proc(result: ^Result, allocator: runtime.Allocator, format: string, args: ..any) {
    message := fmt.aprintf(format, ..args, allocator = allocator)
    _, _ = append(&result.errors, Error{.Compiler_Output, message})
}

@(private = "file")
settle_program :: proc(
    result: ^Result,
    pkg: ^Package,
    root, report, sanitizer_log: string,
    end: Child_End,
    allocator: runtime.Allocator,
) {
    if end.error != "" {
        run_error(result, allocator, "the program %s", end.error)
        return
    }
    if end.timed_out {
        limit := program_timeout()
        text := fmt.tprintf("%d s", i64(limit / time.Second))
        if limit % time.Second != 0 {
            text = fmt.tprintf("%d ms", i64(limit / time.Millisecond))
        }
        run_error(result, allocator, "the program was killed after %s; no memory report", text)
        return
    }
    sanitized := add_sanitizer_finding(result, pkg, sanitizer_log, main_anchor(pkg^), allocator)
    data, read_err := os.read_entire_file(report, allocator)
    if read_err != nil {
        if !sanitized {
            run_error(
                result,
                allocator,
                "the program ended without a memory report; it may have called `_exit`",
            )
        }
        return
    }
    parsed, ok := parse_run_report(string(data), allocator)
    if !ok {
        run_error(result, allocator, "odx can't read the program's memory report")
        return
    }
    add_run_findings(result, pkg, parsed, root, main_anchor(pkg^), allocator)
    add_run_notes(result, parsed, end.status, allocator)
}

run_program :: proc(
    odin, root: string,
    config: Config,
    pkg: ^Package,
    args: []string,
    result: ^Result,
    allocator: runtime.Allocator,
) -> (
    note_err: os.Error,
) {
    odx_path, exe_err := os.get_executable_path(allocator)
    if exe_err != nil {
        message := os.error_string(exe_err)
        run_error(
            result,
            allocator,
            "odx can't find its own executable to run the program: %s",
            message,
        )
        return
    }
    temporary_dir, temporary_error := os.make_directory_temp("", "odx-run-*", allocator)
    if temporary_error != nil {
        message := os.error_string(temporary_error)
        run_error(result, allocator, "odx can't make a directory for the program: %s", message)
        return
    }
    defer _ = os.remove_all(temporary_dir)
    user_dir := root
    if pkg.dir != "." {
        user_dir = fmt.aprintf("%s/%s", root, pkg.dir, allocator = allocator)
    }
    wrapper_dir, wrapper_err := write_wrapper(temporary_dir, os.base(user_dir), allocator)
    if wrapper_err != nil {
        message := os.error_string(wrapper_err)
        run_error(result, allocator, "odx can't write the program's wrapper: %s", message)
        return
    }
    plan := plan_sanitizer(odin, odx_path, temporary_dir, allocator, "the program runs")
    if plan.error != "" {
        run_error(result, allocator, "%s", plan.error)
        return
    }
    if plan.note != "" {
        _ = os.write_string(os.stderr, plan.note) or_return
    }
    sanitizer_dir := ""
    if plan.enabled {
        sanitizer_dir = fmt.aprintf("%s/asan", temporary_dir, allocator = allocator)
        if err := os.make_directory(sanitizer_dir); err != nil {
            message := os.error_string(err)
            run_error(result, allocator, "odx can't make a directory for the program: %s", message)
            return
        }
    }
    program := fmt.aprintf("%s/program", temporary_dir, allocator = allocator)
    build := run_build_command(
        odin,
        wrapper_dir,
        program,
        os.dir(user_dir),
        config,
        plan.enabled,
        allocator,
    )
    if message := build_program(odx_path, build, root, allocator); message != "" {
        run_error(result, allocator, "building '%s' %s", pkg.dir, message)
        return
    }
    report := fmt.aprintf("%s/report", temporary_dir, allocator = allocator)
    end := start_program(odx_path, program, report, sanitizer_dir, args, allocator)
    sanitizer_log := ""
    if sanitizer_dir != "" {
        sanitizer_log = read_sanitizer_log(sanitizer_dir, allocator)
        _ = os.write_string(os.stderr, sanitizer_log) or_return
    }
    settle_program(result, pkg, root, report, sanitizer_log, end, allocator)
    return
}
