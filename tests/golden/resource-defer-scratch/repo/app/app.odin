package app

import "core:mem"

Status :: enum u8 {
    Ok,
}

main :: proc() {
    backing: [64]u8
    stack: mem.Stack
    mem.stack_init(&stack, backing[:])
    on_stack(&stack)
    freed_all()
    endian_result()
    enum_result()
}

on_stack :: proc(stack: ^mem.Stack) {
    heap := mem.stack_allocator(stack)
    a, _ := make([]u8, 4, heap)
    _ = a
}

general :: proc() -> mem.Allocator {
    return context.allocator
}

freed_all :: proc() {
    heap := general()
    defer free_all(heap)
    b, _ := make([]u8, 4, heap)
    _ = b
}

size :: proc(data: []u8) -> u32le {
    return u32le(len(data))
}

status :: proc(data: []u8) -> Status {
    return .Ok
}

endian_result :: proc() {
    c, _ := make([]u8, 4, context.allocator)
    n := size(c)
    _ = n
}

enum_result :: proc() {
    d, _ := make([]u8, 4, context.allocator)
    s := status(d)
    _ = s
}
