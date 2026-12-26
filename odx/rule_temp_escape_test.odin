package odx

import "core:fmt"
import "core:testing"

@(private = "file")
TEMP_SOURCE :: `package fx

import "core:fmt"
import "core:strings"

Ui :: struct {
    focused: string,
    label:   string,
}

ui: Ui

sub_id :: proc(id, part: string) -> string {
    return strings.concatenate({id, ":", part}, context.temp_allocator)
}

formatted :: proc(n: i32) -> string {
    return fmt.tprintf("n%d", n)
}

owned :: proc(id: string) -> string {
    return strings.clone(id)
}

focus :: proc(u: ^Ui, id: string) {
    u.focused = id
}

relay :: proc(u: ^Ui, id: string) {
    focus(u, id)
}

show :: proc(text: string) {
    fmt.println(text)
}

use :: proc(u: ^Ui, n: i32) {
    a := sub_id("x", "y")
    focus(u, a)
    focus(u, formatted(n))
    relay(u, sub_id("a", "b"))
    u.label = formatted(n)
    ui.label = sub_id("q", "r")
    focus(u, owned(a))
    focus(u, strings.clone(a))
    focus(u, fmt.tprintf("direct %d", n))
    local := formatted(n)
    show(local)
    scratch := Ui{}
    scratch.label = formatted(n)
    show(scratch.label)
}

main :: proc() {
    use(&ui, 1)
}

cloned_inside :: proc(id, part: string) -> string {
    return strings.clone(strings.concatenate({id, ":", part}, context.temp_allocator))
}

quiet :: proc(u: ^Ui) {
    a := sub_id("x", "y")
    a = strings.clone(a)
    focus(u, a)
    focus(u, cloned_inside("a", "b"))
    scratch: [dynamic]string
    scratch[0] = sub_id("q", "r")
    table := make(map[string]string, context.temp_allocator)
    table["k"] = sub_id("q", "r")
}

stash :: proc(out: []string) {
    out[0] = sub_id("q", "r")
}
`

@(test)
temp_memory_from_a_proc_is_flagged_where_it_is_kept_and_not_where_it_is_copied_or_used :: proc(
    t: ^testing.T,
) {
    context.allocator = context.temp_allocator
    fx, _ := checked_fixture(t, {{path = "main.odin", text = TEMP_SOURCE}})
    for p in fx.packages {
        testing.expectf(t, !p.muted, "%s doesn't compile", p.dir)
    }
    result: Result
    add_semantic_findings(fx.packages[:], &result, fx.root)
    sort_and_dedupe_findings(&result.findings)
    got := make([dynamic]string, context.allocator)
    for f in result.findings {
        if f.rule == .Temp_Escape {
            _, _ = append(&got, fmt.tprintf("%d:%d %s", f.line, f.col, f.message))
        }
    }
    want := []string {
        "39:14 `sub_id` returns temp-allocator memory that `focus` keeps",
        "40:14 `formatted` returns temp-allocator memory that `focus` keeps",
        "41:14 `sub_id` returns temp-allocator memory that `relay` keeps",
        "42:5 `formatted` returns temp-allocator memory that this store keeps",
        "43:5 `sub_id` returns temp-allocator memory that this store keeps",
        "74:5 `sub_id` returns temp-allocator memory that this store keeps",
    }
    testing.expectf(t, len(got) == len(want), "got %v", got)
    for line, i in want {
        if i < len(got) {
            testing.expect_value(t, got[i], line)
        }
    }
}
