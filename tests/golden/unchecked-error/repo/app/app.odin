package app

import "base:runtime"
import "core:os"
import o "core:os"
import "core:strings"

Error :: enum {
    None,
    Bad,
}

Holder :: struct {
    go: proc() -> Error,
}

f :: proc() -> Error {
    return nil
}

g :: proc() -> (i64, Error) {
    return 0, nil
}

h :: proc() -> bool {
    return len(os.args) > 0
}

forwarded :: proc() -> Error {
    f() or_return
    return nil
}

drops :: proc(path: string) {
    f()
    g()
    os.remove(path)
    o.remove(path)
    if h() {
        g()
    }
}

alloc_ok :: proc() -> (i64, runtime.Allocator_Error) #optional_allocator_error {
    return 0, nil
}

alloc_bad :: proc() -> (i64, runtime.Allocator_Error) {
    return 0, nil
}

optional_drops :: proc() {
    sb: strings.Builder
    alloc_ok()
    alloc_bad()
    strings.write_string(&sb, "x")
    strings.builder_init(&sb, context.allocator)
}

handles :: proc(path: string, holder: Holder) {
    err := f()
    _ = err
    _ = f()
    _, _ = g()
    _ = forwarded()
    h()
    holder.go()
    defer f()
    defer os.remove(path)
    defer {
        g()
    }
    defer {
        _ = os.remove(path)
    }
    _ = os.remove(path)
    n := i64(len(path))
    _ = n
    items: [dynamic]i64
    append(&items, 1)
    delete(items)
}
