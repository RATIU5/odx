package app

Thing :: struct {
    assert: proc(ok: bool),
}

is_ok :: proc(ok: bool) -> bool {
    return ok
}

f :: proc(a, b, c: bool, t: Thing) {
    assert(a && b)
    ensure(a && b)
    assert(a && b && c)
    assert((a && b), "message")
    assert(a)
    assert(a || b)
    assert(is_ok(a && b))
    t.assert(a && b)
}
