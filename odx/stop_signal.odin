package odx

import "core:fmt"
import "core:os"
import "core:sync"
import "core:sys/posix"

@(rodata)
STOP_SIGNALS := [?]posix.Signal{.SIGINT, .SIGTERM, .SIGHUP}

Stop_State :: struct {
    signal:   i32,
    requests: u32,
}

@(private = "file")
first_stop_signal: i32

@(private = "file")
stop_requests: u32

@(private = "file")
former_actions: [len(STOP_SIGNALS)]posix.sigaction_t

@(private = "file")
on_stop_signal :: proc "c" (signal: posix.Signal) {
    note_stop(i32(signal))
}

note_stop :: proc "contextless" (signal: i32) {
    _, _ = sync.atomic_compare_exchange_strong(&first_stop_signal, 0, signal)
    sync.atomic_add(&stop_requests, 1)
}

@(require_results)
stop_requested :: proc() -> bool {
    return sync.atomic_load(&stop_requests) > 0
}

@(require_results)
read_stop_state :: proc() -> Stop_State {
    return {sync.atomic_load(&first_stop_signal), sync.atomic_load(&stop_requests)}
}

is_stop_signal :: proc(signal: i32) -> bool {
    for candidate in STOP_SIGNALS {
        if i32(candidate) == signal {
            return true
        }
    }
    return false
}

catch_signal :: proc(
    signal: posix.Signal,
    handler: proc "c" (signal: posix.Signal),
) -> (
    former: posix.sigaction_t,
) {
    action := posix.sigaction_t {
        sa_flags = {.RESTART},
    }
    action.sa_handler = handler
    posix.sigemptyset(&action.sa_mask)
    posix.sigaction(signal, nil, &former)
    if rawptr(former.sa_handler) != rawptr(posix.SIG_IGN) {
        posix.sigaction(signal, &action, nil)
    }
    return
}

catch_stop_signals :: proc() {
    for signal, i in STOP_SIGNALS {
        former_actions[i] = catch_signal(signal, on_stop_signal)
    }
}

release_stop_signals :: proc() {
    for signal, i in STOP_SIGNALS {
        posix.sigaction(signal, &former_actions[i], nil)
    }
}

@(require_results)
stopped_exit_code :: proc() -> i32 {
    state := read_stop_state()
    assert(is_stop_signal(state.signal))
    text := fmt.tprintf("odx: stopped by %v\n", posix.Signal(state.signal))
    _, _ = os.write_string(os.stderr, text)
    return 128 + state.signal
}
