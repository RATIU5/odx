package app

import "core:strings"

f :: proc(s: string) -> int {
    // odx:ignore implicit-allocator the result is freed with the same default
    c := strings.clone(s)
    return len(c)
}
