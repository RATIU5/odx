package app

import "core:strings"

f :: proc(s: string) -> i64 {
    // odx:ignore implicit-allocator the result is freed with the same default
    c := strings.clone(s)
    return i64(len(c))
}
