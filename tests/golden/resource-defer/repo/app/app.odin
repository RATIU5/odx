package app

import "core:mem"
import "core:strings"

Holder :: struct {
    name:  string,
    items: [dynamic]string,
}

leaked :: proc(s: string) {
    c := strings.clone(s, context.allocator)
    _ = len(c)
}

freed :: proc(s: string, allocator: mem.Allocator) {
    c := strings.clone(s, allocator)
    defer delete(c, allocator)
    _ = len(c)
}

returned :: proc(s: string, allocator: mem.Allocator) -> string {
    c := strings.clone(s, allocator)
    return c
}

stored :: proc(h: ^Holder, s: string, allocator: mem.Allocator) {
    c := strings.clone(s, allocator)
    append(&h.items, c)
}

scratch :: proc(s: string) {
    c := strings.clone(s, context.temp_allocator)
    _ = len(c)
}

pointer :: proc() {
    n := new(i64, context.allocator)
    n^ = 1
}
