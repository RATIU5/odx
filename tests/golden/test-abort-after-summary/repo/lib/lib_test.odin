package lib

import "core:c/libc"
import "core:testing"

abort_at_exit :: proc "c" () {
    libc.abort()
}

@(test)
adds :: proc(t: ^testing.T) {
    _ = libc.atexit(abort_at_exit)
    testing.expect_value(t, add(1, 2), 3)
}
