package app

import "base:runtime"

grow :: proc(
    data: rawptr,
    mode: runtime.Allocator_Mode,
    size, alignment: int,
    old: rawptr,
    old_size: int,
    loc := #caller_location,
) -> (
    []byte,
    runtime.Allocator_Error,
) {
    address := uintptr(old)
    _ = address
    return nil, nil
}

count :: proc(size: int) -> i64 {
    return i64(size)
}
