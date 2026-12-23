package app

import "core:os"

Error :: enum {
    None,
    Bad,
}

Outcome :: struct {
    err: Error,
    n:   i64,
}

f :: proc() -> Error {
    return nil
}

param :: proc(e: Error) {
    assert(e == nil)
}

locals :: proc() {
    err := f()
    e2: os.Error
    r: Outcome
    n: i64
    assert(err == nil)
    assert(e2 != nil, "message")
    assert(f() == nil)
    assert(r.err == .None)
    assert(n > 0)
    ensure(err == nil)
    ensure(f() == nil)
}
