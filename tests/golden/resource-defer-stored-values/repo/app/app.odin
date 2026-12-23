package app

import "core:strings"

Node :: struct {
    name: string,
}

keyed :: proc(seen: ^map[string]bool, s: string) {
    c := strings.clone(s, context.allocator)
    seen[c] = true
}

chosen :: proc(n: ^Node, s: string) {
    c := strings.clone(s, context.allocator)
    n.name = c if len(s) > 0 else ""
}

pointed :: proc(out: ^[dynamic]^Node, s: string) {
    c := strings.clone(s, context.allocator)
    append(out, &Node{name = c})
}

cast_over :: proc(out: ^cstring, s: string) {
    c := strings.clone(s, context.allocator)
    out^ = cast(cstring)raw_data(c)
}

looked_up :: proc(seen: map[string]bool, s: string) {
    c := strings.clone(s, context.allocator)
    _ = seen[c]
}
