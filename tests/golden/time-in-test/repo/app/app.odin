package app

import "core:sync"
import "core:time"

@(test)
sleeps :: proc() {
    time.sleep(time.Second)
}

@(test)
reads_the_clock :: proc() {
    start := time.now()
    _ = start
}

@(test)
many_calls :: proc() {
    time.sleep(time.Second)
    _ = time.now()
    time.sleep(time.Second)
    _ = time.tick_now()
}

@(test)
nested :: proc() {
    wait := proc() {
        time.sleep(time.Second)
    }
    wait()
}

@(test)
timed_wait :: proc(c: ^sync.Cond, m: ^sync.Mutex) {
    _ = sync.cond_wait_with_timeout(c, m, time.Second)
}

not_a_test :: proc() {
    time.sleep(time.Second)
}

@(test)
zero_sleep :: proc() {
    time.sleep(0)
}

@(test)
pure_helpers :: proc() {
    _ = time.duration_seconds(time.Second)
    _ = time.diff({}, {})
}
