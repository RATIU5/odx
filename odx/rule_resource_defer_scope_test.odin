package odx

import "core:slice"
import "core:testing"

@(private = "file")
NESTED_SOURCE :: `package fx

import "core:strings"

Holder :: struct {
    items: [dynamic]string,
}

drop_bytes :: proc(b: []u8) {
    delete(b, context.allocator)
}

drop_items :: proc(h: ^Holder) {
    delete(h.items)
}

in_an_if :: proc(flag: bool) {
    in_if := make([]u8, 8, context.allocator)
    if flag {
        defer delete(in_if, context.allocator)
    }
}

in_an_else :: proc(flag: bool) {
    in_else := make([]u8, 8, context.allocator)
    if flag {
        _ = len(in_else)
    } else {
        defer delete(in_else, context.allocator)
    }
}

in_a_for :: proc() {
    in_for := make([]u8, 8, context.allocator)
    for _ in 0 ..< 2 {
        defer delete(in_for, context.allocator)
    }
}

in_a_range :: proc(names: []string) {
    in_range := new(int, context.allocator)
    for _ in names {
        defer free(in_range, context.allocator)
    }
}

in_a_switch_case :: proc(n: int) {
    in_case := make([]u8, 8, context.allocator)
    switch n {
    case 0:
        defer delete(in_case, context.allocator)
    }
}

in_a_bare_block :: proc() {
    in_block := make([]u8, 8, context.allocator)
    {
        defer delete(in_block, context.allocator)
    }
}

in_a_do_body :: proc(flag: bool) {
    in_do := make([]u8, 8, context.allocator)
    if flag do defer delete(in_do, context.allocator)
}

a_deferred_block_in_an_if :: proc(flag: bool) {
    in_braces := make([]u8, 8, context.allocator)
    if flag {
        defer {
            delete(in_braces, context.allocator)
        }
    }
}

destroyed_in_an_if :: proc(flag: bool) {
    builder := strings.builder_make(context.allocator)
    if flag {
        defer strings.builder_destroy(&builder)
    }
}

freed_by_a_callee_in_an_if :: proc(flag: bool) {
    by_callee := make([]u8, 8, context.allocator)
    if flag {
        defer drop_bytes(by_callee)
    }
    holder := new(Holder, context.allocator)
    if flag {
        defer drop_items(holder)
    }
}

bound_outside_a_when_in_an_if :: proc(flag: bool) {
    in_when_in_if := make([]u8, 8, context.allocator)
    if flag {
        when ODIN_DEBUG {
            _ = len(in_when_in_if)
        } else {
            defer delete(in_when_in_if, context.allocator)
        }
    }
}

rebound_outside_the_defer :: proc(flag: bool) {
    sibling: []u8
    if flag {
        sibling = make([]u8, 8, context.allocator)
    }
    if flag {
        defer delete(sibling, context.allocator)
    }
}

first_value_replaced_in_a_branch :: proc(flag: bool) {
    replaced := make([]u8, 8, context.allocator)
    if flag {
        replaced = make([]u8, 16, context.allocator)
        defer delete(replaced, context.allocator)
    }
}

header_of_a_for :: proc() {
    for of_for := make([]u8, 8, context.allocator); len(of_for) > 0; {
        defer delete(of_for, context.allocator)
        break
    }
}
`

@(private = "file")
SAME_BLOCK_SOURCE :: `package fx

import "core:mem"
import "core:strings"

direct :: proc() {
    a := make([]u8, 8, context.allocator)
    defer delete(a, context.allocator)
}

both_in_an_if :: proc(flag: bool) {
    if flag {
        b := make([]u8, 8, context.allocator)
        defer delete(b, context.allocator)
    }
}

both_in_a_case :: proc(n: int) {
    switch n {
    case 0:
        c := make([]u8, 8, context.allocator)
        defer delete(c, context.allocator)
    }
}

condition_on_the_statement :: proc(ok: bool) {
    d := make([]u8, 8, context.allocator)
    defer if !ok do delete(d, context.allocator)
    e := make([]u8, 8, context.allocator)
    defer {
        if !ok {
            delete(e, context.allocator)
        }
    }
    f := strings.builder_make(context.allocator)
    defer if !ok {
        strings.builder_destroy(&f)
    }
}

defer_in_a_when :: proc() {
    g := make([]u8, 8, context.allocator)
    when ODIN_DEBUG {
        defer delete(g, context.allocator)
    } else {
        defer delete(g, context.allocator)
    }
    h := make([]u8, 8, context.allocator)
    when true do defer delete(h, context.allocator)
}

bound_in_a_when :: proc() {
    when ODIN_DEBUG {
        i := make([]u8, 8, context.allocator)
    } else {
        i := make([]u8, 16, context.allocator)
    }
    defer delete(i, context.allocator)
}

rebound_in_a_when :: proc() {
    j := make([]u8, 8, context.allocator)
    when ODIN_DEBUG {
        j = make([]u8, 16, context.allocator)
    }
    defer delete(j, context.allocator)
}

rebound_and_deferred_in_a_branch :: proc(flag: bool) {
    k: []u8
    if flag {
        k = make([]u8, 8, context.allocator)
        defer delete(k, context.allocator)
    }
}

bound_in_an_if_header :: proc(flag: bool) {
    if l := make([]u8, 8, context.allocator); flag {
        defer delete(l, context.allocator)
    }
    if m, err := strings.clone("x", context.allocator); err == nil {
        defer delete(m, context.allocator)
    } else if flag {
        _ = flag
    }
    if n := make([]u8, 8, context.allocator); flag {
        _ = len(n)
    } else if !flag {
        defer delete(n, context.allocator)
    }
}

bound_in_a_switch_header :: proc(n: int) {
    switch o := make([]u8, 8, context.allocator); n {
    case 0:
        defer delete(o, context.allocator)
    }
}

freed_then_replaced :: proc(flag: bool) {
    p := make([]u8, 8, context.allocator)
    if flag {
        defer delete(p, context.allocator)
    }
    p = make([]u8, 16, context.allocator)
    defer delete(p, context.allocator)
}

scratch_installed_in_a_when :: proc(arena: mem.Allocator) {
    when true {
        context.allocator = arena
    }
    q := make([]u8, 8, context.allocator)
    _ = len(q)
}
`

@(test)
a_defer_in_a_nested_block_does_not_release_an_outer_local :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := held_locals(t, NESTED_SOURCE)
    want := []string {
        "in_if",
        "in_else",
        "in_for",
        "in_range",
        "in_case",
        "in_block",
        "in_do",
        "in_braces",
        "builder",
        "by_callee",
        "holder",
        "in_when_in_if",
        "sibling",
        "replaced",
        "of_for",
    }
    testing.expectf(t, slice.equal(got, want), "got %v\nwant %v", got, want)
}

@(test)
a_defer_in_the_block_that_binds_the_local_releases_it :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    got := held_locals(t, SAME_BLOCK_SOURCE)
    testing.expectf(t, len(got) == 0, "got %v", got)
}
