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

branch :: proc() {
    err := f()
    if err != nil {
        assert(false, "dropped")
    }
    if f() == .None {
    } else {
        assert(false)
    }
    if err != nil {
        ensure(false)
    }
    if err == nil {
        for _ in 0 ..< 3 {
            assert(false)
        }
    }
}
