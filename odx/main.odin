package odx

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:terminal"

main :: proc() {
    os.exit(int(run_on_work_stack(run)))
}

// TODO_UPDATE_COMMENT: the compiler refuses deep nesting cleanly, so see NEST_LIMIT in parse.odin
// The stack of the thread that does odx's work. `core:odin/parser`, odx's walk and the printer each
// recurse once per level of nesting in a source file, and none has a limit. With this much, the
// compiler's own stack ends at less than half the depth odx's does, for every shape of nesting
// probed, so a file that ends odx has ended the compiler first. The pages are committed only when
// touched.
WORK_STACK_SIZE :: 1 << 30

// Runs `work` on a new thread with `WORK_STACK_SIZE` of stack and returns its result. It runs
// `work` on the calling thread when no such thread starts. `core:thread` can't do this: it sizes a
// stack from the soft `RLIMIT_STACK`, which can't pass the hard limit, 64 MB on macOS.
run_on_work_stack :: proc(work: proc() -> i32) -> i32 {
    Call :: struct {
        work:   proc() -> i32,
        result: i32,
    }
    call := Call {
        work = work,
    }
    attributes: posix.pthread_attr_t
    if posix.pthread_attr_init(&attributes) != .NONE {
        return work()
    }
    defer posix.pthread_attr_destroy(&attributes)
    thread: posix.pthread_t
    started :=
        posix.pthread_attr_setstacksize(&attributes, WORK_STACK_SIZE) == .NONE &&
        posix.pthread_create(&thread, &attributes, proc "c" (arg: rawptr) -> rawptr {
                context = runtime.default_context()
                call := (^Call)(arg)
                call.result = call.work()
                return nil
            }, &call) == .NONE
    if !started {
        return work()
    }
    posix.pthread_join(thread)
    return call.result
}

run :: proc() -> i32 {
    open_standard_streams()
    result := Result {
        rule_set = RULE_SET,
    }
    note_err: os.Error
    cmd: Check_Command
    switch parsed in parse_args(os.args[1:], context.allocator) {
    case Error:
        _, _ = append(&result.errors, parsed)
    case Init_Command:
        return run_init()
    case Format_Child_Command:
        return run_format(parsed)
    case Group_Child_Command:
        return run_group(parsed.lifeline)
    case Run_Command:
        cmd = parsed.output
        catch_stop_signals()
        open_lifeline()
        note_err = run_repo(parsed, &result)
    case Help_Command:
        return print(HELP)
    case Version_Command:
        return print(version_line(context.allocator))
    case Rules_Command:
        return print(rules_output(parsed.json, context.allocator))
    case Explain_Command:
        return print(explain_output(parsed.rule, parsed.json, context.allocator))
    case Check_Command:
        cmd = parsed
        catch_stop_signals()
        result, note_err = check_repo()
    case Test_Command:
        cmd = Check_Command(parsed)
        catch_stop_signals()
        open_lifeline()
        result, note_err = test_repo()
    }
    release_stop_signals()
    if stop_requested() {
        return stopped_exit_code()
    }
    if note_err != nil {
        return 2
    }
    color := output_color(cmd)
    if write_result(os.to_writer(os.stdout), os.to_writer(os.stderr), result, cmd, color) != nil {
        return 2
    }
    return exit_code(result)
}

@(private = "file")
output_color :: proc(cmd: Check_Command) -> Color {
    human := !cmd.json && !cmd.sarif
    return {
        out = use_color(terminal.is_terminal(os.stdout), terminal.color_enabled, human),
        err = use_color(terminal.is_terminal(os.stderr), terminal.color_enabled, human),
    }
}

@(private = "file")
print :: proc(text: string) -> i32 {
    if _, err := os.write_string(os.stdout, text); err != nil {
        return 2
    }
    return 0
}

// What it allocates with `context.allocator` lives until the process exits, and the result's
// findings borrow from it.
@(private = "file", require_results)
check_repo :: proc() -> (result: Result, note_err: os.Error) {
    result.rule_set = RULE_SET
    repo := locate_repo(&result)
    if len(result.errors) > 0 {
        return
    }
    config, odin := load(repo, &result)
    if len(result.errors) > 0 {
        return
    }
    if !repo.has_config {
        note := fmt.tprintf(
            "odx: no odx.json, so rule set %d, the running compiler and every package strict\n",
            RULE_SET,
        )
        _ = os.write_string(os.stderr, note) or_return
    }
    odin_root := read_odin_root(odin, context.allocator, repo.root)
    packages := discover(repo.root, config, &result, context.allocator)
    if len(result.errors) > 0 {
        return
    }
    check(odin, odin_root, repo.root, config, packages[:], &result)
    if len(result.errors) > 0 {
        return
    }
    note_test_tagged(packages[:], &result)
    note_muted(packages[:], &result)
    stale := stale_pending(
        repo.root,
        config.pending[:],
        packages[:],
        result.findings[:],
        context.allocator,
    )
    defer delete(stale, context.allocator)
    _, _ = append(&result.findings, ..stale)
    sort_and_dedupe_findings(&result.findings)
    assign_finding_keys(result.findings[:], context.allocator)
    return
}

@(private = "file", require_results)
test_repo :: proc() -> (result: Result, note_err: os.Error) {
    result.rule_set = RULE_SET
    repo := locate_repo(&result)
    if len(result.errors) > 0 {
        return
    }
    config, odin := load(repo, &result)
    if len(result.errors) > 0 {
        return
    }
    if !repo.has_config {
        note := fmt.tprintf(
            "odx: no odx.json, so rule set %d, the running compiler and every package strict\n",
            RULE_SET,
        )
        _ = os.write_string(os.stderr, note) or_return
    }
    // odx:ignore resource-defer the test findings borrow these strings until the process exits
    packages := discover(repo.root, config, &result, context.allocator)
    if len(result.errors) > 0 {
        return
    }
    run_tests(odin, repo.root, config, packages[:], &result, context.allocator) or_return
    if len(result.errors) > 0 {
        return
    }
    sort_and_dedupe_findings(&result.findings)
    assign_finding_keys(result.findings[:], context.allocator)
    return
}

@(private = "file", require_results)
run_repo :: proc(cmd: Run_Command, result: ^Result) -> (note_err: os.Error) {
    repo := locate_repo(result)
    if len(result.errors) > 0 {
        return
    }
    config, odin := load(repo, result)
    if len(result.errors) > 0 {
        return
    }
    if !repo.has_config {
        note := fmt.tprintf(
            "odx: no odx.json, so rule set %d, the running compiler and every package strict\n",
            RULE_SET,
        )
        _ = os.write_string(os.stderr, note) or_return
    }
    // odx:ignore resource-defer the run target and its messages borrow these until odx exits
    packages := discover(repo.root, config, result, context.allocator)
    if len(result.errors) > 0 {
        return
    }
    index, message := select_run_target(repo.root, cmd.dir, packages[:], context.allocator)
    if message != "" {
        _, _ = append(&result.errors, Error{.Usage, message})
        return
    }
    args := os.args[u32(len(os.args)) - cmd.arg_count:]
    program_stdout := os.stderr if cmd.output.json || cmd.output.sarif else os.stdout
    run_program(
        odin,
        repo.root,
        config,
        packages[:],
        &packages[index],
        args,
        program_stdout,
        result,
        context.allocator,
    ) or_return
    if len(result.errors) > 0 {
        return
    }
    sort_and_dedupe_findings(&result.findings)
    assign_finding_keys(result.findings[:], context.allocator)
    return
}

check :: proc(
    odin: string,
    odin_root: Odin_Root,
    root: string,
    config: Config,
    packages: []Package,
    result: ^Result,
) {
    if len(packages) > 0 {
        if odin_root.error != "" {
            _, _ = append(&result.errors, Error{.Compiler_Output, odin_root.error})
            return
        }
        check_paths(packages, root, odin_root.path, config.collections[:], context.allocator)
        semantics_dir, semantics_err := os.make_directory_temp(
            "",
            "odx-semantics-*",
            context.allocator,
        )
        if semantics_err == nil {
            semantics_dir, semantics_err = os.get_absolute_path(semantics_dir, context.allocator)
        }
        if semantics_err != nil {
            message := fmt.aprintf(
                "odx can't make a directory for the compiler's semantic data: %s",
                os.error_string(semantics_err),
                allocator = context.allocator,
            )
            _, _ = append(&result.errors, Error{.Compiler_Output, message})
            return
        }
        defer _ = os.remove_all(semantics_dir)
        budget: Child_Budget
        init_child_budget(&budget, worker_count())
        // The checks start first, because a compile error must not wait for a slot that a print
        // holds until its timeout. A check is short, so the prints wait little.
        checks := start_compile(
            odin,
            odin_root.path,
            root,
            config,
            packages,
            &budget,
            semantics_dir,
            context.allocator,
        )
        defer free(checks, context.allocator)
        format := start_format(root, packages, &budget, context.allocator)
        defer free(format, context.allocator)
        finish_compile(checks, packages, result, context.allocator)
        if len(result.errors) > 0 || stop_requested() {
            abandon_format(format)
            return
        }
        finish_format(format, packages, result, context.allocator)
        if len(result.errors) > 0 || stop_requested() {
            return
        }
        add_semantic_findings(packages, result, root, odin_root.path)
        add_file_findings(packages, result)
        apply_ignores(packages, result)
    }
}

// Finds the repo root from the working directory, or adds the error that stops the run. Allocates
// the root with `context.allocator`.
locate_repo :: proc(result: ^Result) -> Repo {
    cwd, cwd_err := os.get_working_directory(context.allocator)
    if cwd_err != nil {
        _, _ = append(
            &result.errors,
            Error {
                .Config_Invalid,
                fmt.aprintf(
                    "could not find the repo root: %v",
                    cwd_err,
                    allocator = context.allocator,
                ),
            },
        )
        return {}
    }
    return find_repo(cwd, context.allocator)
}

// Sets the result's compiler and rule set from `odin version` and the repo's odx.json, or adds the
// errors that stop the run. Without odx.json, the config is empty. `odin` is the compiler's path.
load :: proc(repo: Repo, result: ^Result) -> (config: Config, odin: string) {
    version: string
    error: Maybe(Error)
    odin, version, error = read_odin_version(repo.root)
    if e, failed := error.?; failed {
        _, _ = append(&result.errors, e)
        return
    }
    result.odin = version
    if !repo.has_config {
        check_compiler(&result.errors, version, nil, context.allocator)
        return
    }
    errors: [dynamic]Error
    config, errors = load_config(repo.root, context.allocator)
    if len(errors) > 0 {
        _, _ = append(&result.errors, ..errors[:])
        return
    }
    result.rule_set = config.rule_set
    check_compiler(&result.errors, version, config.odin, context.allocator)
    return
}

// Returns the compiler's path and the text after `odin version `. Both are allocated with
// `context.allocator` and stay alive for the process, so callers free neither.
@(require_results)
read_odin_version :: proc(dir := "") -> (odin: string, version: string, error: Maybe(Error)) {
    found: bool
    odin, found = find_on_path(os.get_env("PATH", context.temp_allocator), "odin")
    if !found {
        return "", "", Error{.Odin_Missing, "'odin' is not on PATH"}
    }
    if !strings.has_prefix(odin, "/") {
        cwd, cwd_err := os.get_working_directory(context.temp_allocator)
        if cwd_err == nil {
            odin = strings.concatenate({cwd, "/", odin}, context.allocator)
        }
    }
    probe := probe_odin(odin, "version", context.allocator, dir)
    if probe.error != "" {
        return "", "", Error{.Compiler_Output, probe.error}
    }
    parsed, ok := parse_odin_version(probe.stdout)
    switch status in probe.status {
    case Signaled:
        message := fmt.aprintf(
            "'%s version' died by signal %d",
            odin,
            status.signal,
            allocator = context.allocator,
        )
        return "", "", Error{.Compiler_Output, message}
    case Exited:
        if status.code != 0 || !ok {
            return "", "", Error {
                .Compiler_Output,
                fmt.aprintf(
                    "'%s version' exited %d with unexpected output",
                    odin,
                    status.code,
                    allocator = context.allocator,
                ),
            }
        }
    }
    return odin, parsed, nil
}

// Searches only the non-empty entries of `dirs`, which is `PATH`'s value, so a file named `name` in
// the working directory never runs. Allocates the returned path with `context.allocator`.
@(require_results)
find_on_path :: proc(dirs, name: string) -> (path: string, found: bool) {
    for dir in strings.split(dirs, ":", context.temp_allocator) {
        if dir == "" {
            continue
        }
        candidate := strings.concatenate({dir, "/", name}, context.allocator)
        // `access` asks whether this user may execute it, as a shell does, and opens nothing.
        c_candidate := strings.clone_to_cstring(candidate, context.temp_allocator)
        if disk_kind(candidate) == .File && posix.access(c_candidate, {.X_OK}) == .OK {
            return candidate, true
        }
        delete(candidate, context.allocator)
    }
    return "", false
}
