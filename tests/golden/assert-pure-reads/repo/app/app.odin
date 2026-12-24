package app

import "base:intrinsics"
import "core:container/queue"

Flag :: enum {
    A,
    B,
}

reads :: proc(q: ^queue.Queue(i64), flags: bit_set[Flag], z: complex64, message: string) {
    assert(queue.len(q^) > 0, message)
    assert(card(flags) > 0)
    assert(real(z) == 0)
    assert(complex(1, 2) != z)
    assert(typeid_of(Flag) != nil)
    assert(intrinsics.type_is_integer(u64))
    assert(intrinsics.count_ones(u64(1)) == 1)
}

writes :: proc(q: ^queue.Queue(i64), ok: bool, message: string) {
    assert(ok, message)
    assert(queue.pop_front(q) > 0, message)
}
