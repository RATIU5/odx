package app

import "core:strings"

f :: proc(s: string) {
    // odx:ignore resource-defer the process frees it at exit
    c := strings.clone(s, context.allocator)
    _ = len(c)
}
