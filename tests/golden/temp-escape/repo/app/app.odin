package app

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
