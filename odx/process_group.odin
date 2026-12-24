package odx

import "base:runtime"
import "core:c/libc"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:sys/posix"
import "core:time"

STOP_GRACE :: 2 * time.Second

@(private = "file")
GUARD_POLL_MS :: 250

@(private = "file")
SUSPEND_POLLS_MAX :: 25
#assert(SUSPEND_POLLS_MAX > 0)

@(private = "file")
lifeline_reader: posix.FD

@(private = "file")
JOB_SIGNALS := [?]posix.Signal{.SIGTSTP, .SIGTTIN, .SIGTTOU, .SIGCONT}

@(private = "file")
suspend_asked: bool

@(private = "file")
terminal_asked: bool

@(private = "file")
terminal_shared: bool

@(private = "file")
resumed: bool

open_standard_streams :: proc() {
    for fd in posix.FD(0) ..= posix.STDERR_FILENO {
        if posix.fcntl(fd, .GETFD) == -1 {
            ensure(posix.open("/dev/null", {}) == fd, "odx can't open /dev/null")
        }
    }
}

open_lifeline :: proc() {
    ends: [2]posix.FD
    ensure(posix.pipe(&ends) == .OK, "odx can't open a pipe")
    ensure(posix.fcntl(ends[1], .SETFD, i32(posix.FD_CLOEXEC)) != -1, "odx can't set up a pipe")
    lifeline_reader = ends[0]
}

@(require_results)
group_command :: proc(
    odx_path: string,
    command: []string,
    allocator: runtime.Allocator,
) -> []string {
    assert(lifeline_reader > 0)
    args := make([]string, len(command) + 3, allocator)
    args[0], args[1] = odx_path, GROUP_COMMAND
    args[2] = fmt.aprintf("%d", i32(lifeline_reader), allocator = allocator)
    copy(args[3:], command)
    return args
}

run_group :: proc(lifeline: u32) -> i32 {
    command := os.args[3:]
    parent_group := posix.getpgrp()
    if posix.setpgid(0, 0) != .OK || !start_guard(posix.FD(lifeline)) {
        _, _ = os.write_string(os.stderr, "odx: can't start a process group for the command\n")
        return 126
    }
    if starts_in_front(posix.STDIN_FILENO, parent_group) {
        give_terminal(posix.STDIN_FILENO, posix.getpgrp())
    }
    argv := make([]cstring, len(command) + 1, context.temp_allocator)
    for arg, i in command {
        argv[i] = strings.clone_to_cstring(arg, context.temp_allocator)
    }
    posix.execvp(argv[0], raw_data(argv))
    message := fmt.tprintf("odx: can't run '%s': %s\n", command[0], posix.strerror(posix.errno()))
    _, _ = os.write_string(os.stderr, message)
    return 127
}

@(private = "file", require_results)
start_guard :: proc(lifeline: posix.FD) -> bool {
    if posix.fcntl(lifeline, .SETFD, i32(posix.FD_CLOEXEC)) == -1 {
        return false
    }
    blocked, former: posix.sigset_t
    posix.sigfillset(&blocked)
    posix.pthread_sigmask(.BLOCK, &blocked, &former)
    defer posix.pthread_sigmask(.SETMASK, &former, nil)
    leader := posix.getpid()
    starter := posix.fork()
    if starter == 0 {
        guard := posix.fork()
        if guard == 0 {
            guard_group(leader, lifeline)
        }
        posix._exit(1 if guard < 0 else 0)
    }
    status: i32
    return(
        starter > 0 &&
        posix.waitpid(starter, &status, {}) == starter &&
        posix.WIFEXITED(status) &&
        posix.WEXITSTATUS(status) == 0 \
    )
}

@(private = "file")
guard_group :: proc(leader: posix.pid_t, lifeline: posix.FD) -> ! {
    for fd in posix.FD(0) ..= posix.STDERR_FILENO {
        posix.close(fd)
    }
    odx_gone := false
    for !odx_gone && posix.kill(leader, .NONE) == .OK {
        waited := posix.pollfd {
            fd     = lifeline,
            events = {.IN},
        }
        odx_gone = posix.poll(&waited, 1, GUARD_POLL_MS) > 0
    }
    if posix.kill(leader, .NONE) == .OK {
        posix.killpg(leader, .SIGKILL)
    }
    posix._exit(0)
}

@(private = "file")
starts_in_front :: proc(terminal: posix.FD, own_group: posix.pid_t) -> bool {
    return bool(posix.isatty(posix.STDIN_FILENO)) && posix.tcgetpgrp(terminal) == own_group
}

@(private = "file")
give_terminal :: proc(terminal: posix.FD, group: posix.pid_t) {
    ttou := i32(posix.Signal.SIGTTOU)
    previous := libc.signal(ttou, cast(proc "c" (_: i32))libc.SIG_IGN)
    _ = posix.tcsetpgrp(terminal, group)
    libc.signal(ttou, previous)
}

@(private = "file")
on_job_signal :: proc "c" (signal: posix.Signal) {
    #partial switch signal {
    case .SIGTSTP:
        sync.atomic_store(&suspend_asked, true)
    case .SIGTTIN, .SIGTTOU:
        sync.atomic_store(&terminal_asked, true)
    case .SIGCONT:
        sync.atomic_store(&resumed, true)
    }
}

@(require_results)
run_attached :: proc(desc: os.Process_Desc, allocator: runtime.Allocator) -> (end: Child_End) {
    terminal := posix.open("/dev/tty", {.RDWR, .NOCTTY, .CLOEXEC})
    defer if terminal >= 0 {
        posix.close(terminal)
    }
    former_actions: [len(JOB_SIGNALS)]posix.sigaction_t
    for signal, i in JOB_SIGNALS {
        former_actions[i] = catch_signal(signal, on_job_signal)
    }
    defer for signal, i in JOB_SIGNALS {
        posix.sigaction(signal, &former_actions[i], nil)
    }

    process, start_err := os.process_start(desc)
    if start_err != nil {
        end.error = fmt.aprintf(
            "couldn't start: %s",
            os.error_string(start_err),
            allocator = allocator,
        )
        return
    }
    group, own_group := posix.pid_t(process.pid), posix.getpgrp()
    wait_errno: posix.Errno
    grace := STOP_GRACE
    sleep := END_POLL
    passed_on := false
    for ended := false; !ended && wait_errno == nil; {
        if stop := read_stop_state(); stop.requests > 0 {
            if !passed_on {
                passed_on = posix.killpg(group, posix.Signal(stop.signal)) == .OK
                posix.killpg(group, .SIGCONT)
            }
            if stop.requests > 1 || grace <= 0 {
                kill_child(group, true)
                end.status, _, wait_errno = child_ending(group, true)
                break
            }
            grace -= sleep
        }
        follow_job_control(terminal, group, own_group)
        time.sleep(sleep)
        sleep = min(2 * sleep, KILL_POLL)
        end.status, ended, wait_errno = child_ending(group, false)
    }
    if status, signaled := end.status.(Signaled); signaled && is_stop_signal(status.signal) {
        note_stop(status.signal)
    }
    if stop_requested() {
        posix.killpg(group, .SIGKILL)
    }
    if terminal >= 0 && posix.tcgetpgrp(terminal) == group {
        give_terminal(terminal, own_group)
    }
    _, _ = os.process_wait(process)
    if wait_errno != nil {
        end.error = fmt.aprintf(
            "couldn't be waited for: %s",
            posix.strerror(wait_errno),
            allocator = allocator,
        )
    }
    return
}

@(private = "file")
follow_job_control :: proc(terminal: posix.FD, group, own_group: posix.pid_t) {
    if sync.atomic_exchange(&suspend_asked, false) {
        posix.killpg(group, .SIGTSTP)
    }
    holder := posix.tcgetpgrp(terminal) if terminal >= 0 else -1
    if sync.atomic_exchange(&terminal_asked, false) && holder != own_group {
        if holder == group {
            terminal_shared = true
            give_terminal(terminal, own_group)
            posix.killpg(own_group, .SIGCONT)
        } else {
            suspend_own_group(own_group, .SIGTTIN)
        }
        return
    }
    if sync.atomic_exchange(&resumed, false) {
        if !terminal_shared && starts_in_front(terminal, own_group) {
            give_terminal(terminal, group)
        }
        posix.killpg(group, .SIGCONT)
    }
    signal := read_job_stop(group)
    #partial switch signal {
    case .SIGTTIN, .SIGTTOU:
        if holder == own_group || holder == group {
            give_terminal(terminal, group)
            posix.killpg(group, .SIGCONT)
        } else {
            suspend_own_group(own_group, signal)
        }
    case .SIGTSTP:
        if holder == group {
            give_terminal(terminal, own_group)
        }
        suspend_own_group(own_group, signal)
    }
}

@(private = "file", require_results)
read_job_stop :: proc(pid: posix.pid_t) -> posix.Signal {
    info: posix.siginfo_t
    if posix.waitid(.P_PID, posix.id_t(pid), &info, {.STOPPED, .NOHANG}) == -1 ||
       info.si_signo == nil ||
       info.si_code.chld != .STOPPED {
        return .NONE
    }
    return posix.Signal(info.si_status)
}

@(private = "file")
suspend_own_group :: proc(own_group: posix.pid_t, signal: posix.Signal) {
    default, former: posix.sigaction_t
    posix.sigaction(signal, nil, &former)
    if rawptr(former.sa_handler) != rawptr(posix.SIG_IGN) {
        posix.sigaction(signal, &default, nil)
    }
    posix.killpg(own_group, signal)
    for poll := 0; poll < SUSPEND_POLLS_MAX && !sync.atomic_load(&resumed); poll += 1 {
        time.sleep(KILL_POLL)
    }
    posix.sigaction(signal, &former, nil)
    sync.atomic_store(&resumed, true)
}
