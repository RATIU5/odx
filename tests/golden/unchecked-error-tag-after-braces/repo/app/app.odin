package app

import "core:mem"

Options :: struct {
    zero: bool,
}

grow :: proc(
    n: i64,
    options := Options{},
    allocator := context.allocator,
) -> (
    res: []i64,
    err: mem.Allocator_Error,
) #optional_allocator_error {
    return make([]i64, n, allocator)
}

shrink :: proc(n: i64, options := Options{}) -> (res: i64, err: mem.Allocator_Error) {
    return n, nil
}

use :: proc() {
    grow(1, allocator = context.temp_allocator)
    shrink(1)
}
