package app

import "core:mem"

Options :: struct {
    zero: bool,
}

grow :: proc(
    n: int,
    options := Options{},
    allocator := context.allocator,
) -> (
    res: []int,
    err: mem.Allocator_Error,
) #optional_allocator_error {
    return make([]int, n, allocator)
}

shrink :: proc(n: int, options := Options{}) -> (res: int, err: mem.Allocator_Error) {
    return n, nil
}

use :: proc() {
    grow(1, allocator = context.temp_allocator)
    shrink(1)
}
