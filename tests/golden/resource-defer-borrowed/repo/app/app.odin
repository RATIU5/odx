package app

import "core:os"
import "core:strings"

written :: proc(path, s: string) -> os.Error {
    c := strings.clone(s, context.allocator)
    return os.write_entire_file(path, c)
}

bound :: proc(path, s: string) -> bool {
    c := strings.clone(s, context.allocator)
    err := os.write_entire_file(path, c)
    return err == nil
}

answered :: proc(s: string) -> bool {
    c := strings.clone(s, context.allocator)
    return strings.contains(c, "x")
}

trimmed :: proc(s: string) {
    c := strings.clone(s, context.allocator)
    t := strings.trim_space(c)
    _ = len(t)
}

trimmed_and_returned :: proc(s: string) -> string {
    c := strings.clone(s, context.allocator)
    t := strings.trim_space(c)
    return t
}

temp_in_a_block :: proc(s: string, quick: bool) {
    if quick {
        context.allocator = context.temp_allocator
    }
    c := strings.clone(s, context.allocator)
    _ = len(c)
}

freed_late :: proc(names: []string) {
    for name in names {
        upper := strings.to_upper(name, context.allocator)
        _, _ = os.write_string(os.stdout, upper)
        delete(upper, context.allocator)
    }
}
