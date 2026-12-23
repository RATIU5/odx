package app

import "core:mem"
import "core:strings"

take :: proc(x: int, allocator := context.allocator) -> int {
    return x
}

plain :: proc(x: int) -> int {
    return x
}

omitted :: proc(s: string) -> int {
    c := strings.clone(s)
    m := make([]int, 3)
    n := new(int)
    p, _ := mem.alloc(8)
    return take(1) + len(c) + len(m) + plain(1) + int(uintptr(n)) + int(uintptr(p))
}

supplied :: proc(s: string, a: mem.Allocator) -> int {
    c := strings.clone(s, context.allocator)
    defer delete(c, context.allocator)
    m := make([]int, 3, a)
    defer delete(m, a)
    n := new(int, a)
    k := make([]int, 3, allocator = a)
    defer delete(k, a)
    return take(1, a) + take(1, allocator = a) + len(c) + len(m) + len(k) + int(uintptr(n))
}

growing :: proc(arr: ^[dynamic]int) {
    append(arr, 1)
    reserve(arr, 8)
    clear(arr)
}
