package app

import "core:strings"

in_an_if :: proc(flag: bool) {
    data := make([]u8, 8, context.allocator)
    if flag {
        defer delete(data, context.allocator)
    }
}

in_a_for :: proc() {
    data := make([]u8, 8, context.allocator)
    for _ in 0 ..< 2 {
        defer delete(data, context.allocator)
    }
}

in_a_switch_case :: proc(n: u32) {
    data := make([]u8, 8, context.allocator)
    switch n {
    case 0:
        defer delete(data, context.allocator)
    }
}

in_a_bare_block :: proc() {
    builder := strings.builder_make(context.allocator)
    {
        defer strings.builder_destroy(&builder)
    }
}

rebound_outside_the_defer :: proc(flag: bool) {
    data: []u8
    if flag {
        data = make([]u8, 8, context.allocator)
    }
    if flag {
        defer delete(data, context.allocator)
    }
}

both_in_an_if :: proc(flag: bool) {
    if flag {
        data := make([]u8, 8, context.allocator)
        defer delete(data, context.allocator)
    }
}

condition_on_the_statement :: proc(ok: bool) {
    data := make([]u8, 8, context.allocator)
    defer if !ok do delete(data, context.allocator)
    more := make([]u8, 8, context.allocator)
    defer {
        if !ok {
            delete(more, context.allocator)
        }
    }
}

bound_in_an_if_header :: proc(flag: bool) {
    if data := make([]u8, 8, context.allocator); flag {
        defer delete(data, context.allocator)
    }
}

defer_in_a_when :: proc() {
    data := make([]u8, 8, context.allocator)
    when ODIN_DEBUG {
        defer delete(data, context.allocator)
    } else {
        defer delete(data, context.allocator)
    }
}

bound_in_a_when :: proc() {
    when ODIN_DEBUG {
        data := make([]u8, 8, context.allocator)
    } else {
        data := make([]u8, 16, context.allocator)
    }
    defer delete(data, context.allocator)
}
