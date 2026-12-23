package app

import "core:fmt"
import "core:log"
import "core:os"

formatted :: proc(xs: []int, i, j: int) -> int {
    fmt.assertf(i + j < len(xs), "bad %d %d", i, j)
    return xs[i] + xs[j] + xs[i + j] * 2 - xs[0] - 1
}

contextless :: proc "contextless" (xs: []int, i, j: int) -> int {
    assert_contextless(i + j < len(xs))
    return xs[i] + xs[j] + xs[i + j] * 2 - xs[0] - 1
}

logged :: proc(xs: []int, i, j: int) -> int {
    log.assert(i + j < len(xs))
    return xs[i] + xs[j] + xs[i + j] * 2 - xs[0] - 1
}

constants_only :: proc() {
    flags := os.O_RDWR | os.O_CREATE | os.O_TRUNC
    buf: [4 * 1024]u8
    size := (1 << 20) + (1 << 10)
    _, _, _ = flags, len(buf), size
}

unchecked :: proc(xs: []int, i, j: int) -> int {
    return xs[i] + xs[j] + xs[i + j] * 2 - xs[0] - 1
}
