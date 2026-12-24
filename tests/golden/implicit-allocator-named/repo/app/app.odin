package app

import "core:text/regex"

load :: proc(n: i64, flags: u32 = 0, heap := context.allocator) -> []i64 {
    return make([]i64, n + i64(flags), heap)
}

uses :: proc(heap := context.allocator) {
    named := load(1, heap = heap)
    pattern, err := regex.create(
        "a+",
        permanent_allocator = heap,
        temporary_allocator = context.temp_allocator,
    )
    omitted := load(1, flags = 1)
    half, half_err := regex.create("a+", permanent_allocator = heap)
    _, _, _, _ = len(named), len(omitted), pattern, half
    _, _ = err, half_err
}
