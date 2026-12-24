package app

import "base:runtime"
import "core:strings"

Error :: enum {
    None,
}

alloc :: proc() -> (i32, runtime.Allocator_Error) #optional_allocator_error {
    return 0, nil
}

both :: proc() -> (Error, runtime.Allocator_Error) #optional_allocator_error {
    return nil, nil
}

drops :: proc(sb: ^strings.Builder, list: ^[dynamic]i32) {
    append(list, 1)
    append(list, 2, 3)
    inject_at(list, 0, 4)
    strings.write_string(sb, "x")
    alloc()
    both()
    if len(list) > 0 {
        append(list, 5)
    }
    defer append(list, 6)
}

handles :: proc(list: ^[dynamic]i32) -> runtime.Allocator_Error {
    _ = append(list, 1)
    _, err := append(list, 2)
    n := alloc()
    words := make([]i32, 1, context.temp_allocator)
    append(list, n, words[0]) or_return
    return err
}

releases :: proc(list: ^[dynamic]i32, words: []i32, one: ^i32) {
    reserve(list, 4)
    resize(list, 2)
    delete(words, context.allocator)
    free(one, context.allocator)
    delete(list^)
    defer reserve(list, 4)
    defer delete(words, context.allocator)
    defer {
        _ = append(list, 1)
    }
}

rune_default :: proc(r := '"') -> (i32, runtime.Allocator_Error) {
    return 0, nil // #optional_allocator_error
}

drops_rune_default :: proc() {
    rune_default()
}
