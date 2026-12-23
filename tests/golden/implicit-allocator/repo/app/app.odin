package app

import "core:mem"
import "core:strings"

take :: proc(x: i64, allocator := context.allocator) -> i64 {
    return x
}

plain :: proc(x: i64) -> i64 {
    return x
}

omitted :: proc(s: string) -> i64 {
    c := strings.clone(s)
    m := make([]i64, 3)
    n := new(i64)
    p, _ := mem.alloc(8)
    return take(1) + i64(len(c) + len(m)) + plain(1) + size_of(n) + size_of(p)
}

supplied :: proc(s: string, a: mem.Allocator) -> i64 {
    c := strings.clone(s, context.allocator)
    defer delete(c, context.allocator)
    m := make([]i64, 3, a)
    defer delete(m, a)
    n := new(i64, a)
    k := make([]i64, 3, allocator = a)
    defer delete(k, a)
    return take(1, a) + take(1, allocator = a) + i64(len(c) + len(m) + len(k)) + size_of(n)
}

growing :: proc(arr: ^[dynamic]i64) {
    append(arr, 1)
    reserve(arr, 8)
    clear(arr)
}
