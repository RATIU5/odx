package app

import "core:fmt"
import "core:strings"

Holder :: struct {
    data:  []u8,
    head:  ^u8,
    items: [dynamic]string,
}

drop_items :: proc(h: ^Holder) {
    delete(h.items)
}

look :: proc(b: []u8) {
    _ = len(b)
}

printed_length :: proc() {
    data := make([]u8, 8, context.allocator)
    defer fmt.println(len(data))
}

only_read :: proc() {
    data := make([]u8, 8, context.allocator)
    defer look(data)
}

field_name_only :: proc() -> Holder {
    data := make([]u8, 8, context.allocator)
    _ = data
    return Holder{data = nil}
}

element_returned :: proc() -> u8 {
    data := make([]u8, 8, context.allocator)
    return data[0]
}

comparison_returned :: proc() -> bool {
    data := make([]u8, 8, context.allocator)
    return data != nil
}

assigned_later :: proc(a: string) {
    text: string
    text = strings.clone(a, context.allocator)
    _ = len(text)
}

overwritten :: proc() {
    data := make([]u8, 8, context.allocator)
    data = make([]u8, 16, context.allocator)
    defer delete(data, context.allocator)
}

or_else_bound :: proc() {
    data := make([]u8, 8, context.allocator) or_else nil
    _ = len(data)
}

freed_by_a_callee :: proc() {
    h := new(Holder, context.allocator)
    defer drop_items(h)
}

freed_through_a_view :: proc() {
    data := make([]u8, 8, context.allocator)
    defer delete(data[:], context.allocator)
}

stored_by_element_address :: proc(h: ^Holder) {
    data := make([]u8, 8, context.allocator)
    h.head = &data[0]
}

assigned_after_the_defer :: proc(a: string) {
    text: string
    defer delete(text, context.allocator)
    text = strings.clone(a, context.allocator)
}

assigned_to_a_result :: proc(a: string) -> (result: string) {
    result = strings.clone(a, context.allocator)
    return
}
