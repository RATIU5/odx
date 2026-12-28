package app

import "core:os"
import "core:sys/posix"
import "core:text/edit"

foreign import libc "system:c"

foreign libc {
    labs :: proc(n: int) -> int ---
}

stop :: proc(fd: posix.FD, n: i64) {
    mem: [8]u8
    _ = labs(int(n))
    _ = posix.read(fd, raw_data(mem[:]), uint(n))
    spare := make([]u8, int(n), context.allocator)
    defer delete(spare, context.allocator)
    own(int(n))
}

quit :: proc(n: i64) {
    os.exit(int(n))
}

own :: proc(n: int) {}

Box :: struct {
    edit: edit.State,
}

select :: proc(b: ^Box, head, anchor: i64) {
    b.edit.selection = {int(head), int(anchor)}
    b.edit.selection[0] = int(head)
    b.edit.selection = [2]int{int(head), int(anchor)}
}
