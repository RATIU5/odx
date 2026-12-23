package app

import "core:container/queue"
import "core:mem"
import "core:strings"
import "core:thread"

Registry :: struct {
    names: [dynamic]string,
}

register :: proc(r: ^Registry, name: string) {
    append(&r.names, name)
}

release :: proc(p: rawptr) {
    free(p, context.allocator)
}

registered :: proc(r: ^Registry, s: string) {
    c := strings.clone(s, context.allocator)
    register(r, c)
}

queued :: proc(q: ^queue.Queue(string), s: string) {
    c := strings.clone(s, context.allocator)
    _, _ = queue.push_back(q, c)
}

backed :: proc(arena: ^mem.Arena) {
    backing := make([]byte, 1024, context.allocator)
    mem.arena_init(arena, backing)
}

threaded :: proc() {
    data := new(int, context.allocator)
    thread.run_with_data(data, release)
}

written :: proc(b: ^strings.Builder, s: string) {
    c := strings.clone(s, context.allocator)
    strings.write_string(b, c)
}
