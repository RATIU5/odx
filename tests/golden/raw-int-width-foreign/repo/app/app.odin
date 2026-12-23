package app

import "core:os"
import "core:sys/posix"

foreign import libc "system:c"

foreign libc {
    labs :: proc(n: int) -> int ---
}

stop :: proc(fd: posix.FD, n: i64) {
    buf: [8]u8
    _ = labs(int(n))
    _ = posix.read(fd, raw_data(buf[:]), uint(n))
    spare := make([]u8, int(n), context.allocator)
    defer delete(spare, context.allocator)
    own(int(n))
}

quit :: proc(n: i64) {
    os.exit(int(n))
}

own :: proc(n: int) {}
