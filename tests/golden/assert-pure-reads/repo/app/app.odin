package app

import "core:container/queue"

Flag :: enum {
    A,
    B,
}

reads :: proc(q: ^queue.Queue(int), flags: bit_set[Flag], z: complex64, message: string) {
    assert(queue.len(q^) > 0, message)
    assert(card(flags) > 0)
    assert(real(z) == 0)
}

writes :: proc(q: ^queue.Queue(int), ok: bool, message: string) {
    assert(ok, message)
    assert(queue.pop_front(q) > 0, message)
}
