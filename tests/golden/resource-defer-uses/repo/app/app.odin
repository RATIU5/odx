package app

import "core:bytes"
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

copied_to_upper :: proc() -> string {
    name := strings.clone("abc", context.allocator)
    return strings.to_upper(name, context.temp_allocator)
}

copied_reversed :: proc() {
    data := make([]u8, 8, context.allocator)
    back := bytes.reverse(data, context.temp_allocator)
    _ = len(back)
}

split_into_views :: proc() -> []string {
    name := strings.clone("a,b", context.allocator)
    parts := strings.split(name, ",", context.temp_allocator)
    return parts
}

replaced_may_be_the_same :: proc() -> string {
    name := strings.clone("abc", context.allocator)
    out, _ := strings.replace(name, "x", "y", 1, context.temp_allocator)
    return out
}
