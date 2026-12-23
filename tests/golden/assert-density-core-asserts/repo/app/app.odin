package app

import "core:fmt"
import "core:log"
import "core:os"

formatted :: proc(xs: []i64, i, j: i64) -> i64 {
    fmt.assertf(i + j < i64(len(xs)), "bad %d %d", i, j)
    return xs[i] + xs[j] + xs[i + j] * 2 - xs[0] - 1
}

contextless :: proc "contextless" (xs: []i64, i, j: i64) -> i64 {
    assert_contextless(i + j < i64(len(xs)))
    return xs[i] + xs[j] + xs[i + j] * 2 - xs[0] - 1
}

logged :: proc(xs: []i64, i, j: i64) -> i64 {
    log.assert(i + j < i64(len(xs)))
    return xs[i] + xs[j] + xs[i + j] * 2 - xs[0] - 1
}

constants_only :: proc() {
    flags := os.O_RDWR | os.O_CREATE | os.O_TRUNC
    buf: [4 * 1024]u8
    size := (1 << 20) + (1 << 10)
    _, _, _ = flags, len(buf), size
}

unchecked :: proc(xs: []i64, i, j: i64) -> i64 {
    return xs[i] + xs[j] + xs[i + j] * 2 - xs[0] - 1
}
