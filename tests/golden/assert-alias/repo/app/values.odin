package app

import rt "base:runtime"

Check :: proc(_: bool, _: string, _: rt.Source_Code_Location)

Holder :: struct {
    assert: Check,
    ensure: i32,
}

Kind :: enum {
    assert,
    ensure = 3,
}

only :: proc {
    assert,
}

pass :: proc(_: Check) {}

give :: proc() -> Check {
    return assert
}

pick :: proc(ok: bool, maybe: Maybe(Check)) {
    pass(assert)
    named := Holder {
        assert = ensure,
        ensure = 1,
    }
    positional := Holder{assert, 1}
    list := [2]Check{assert, ensure}
    chosen := assert if ok else ensure
    fallback := maybe.? or_else assert
    wrapped := rawptr((rt.assert))
    kind: Kind = .assert
    named.assert = ensure
    assert: for kind == .ensure {
        break assert
    }
    for assert in 0 ..< 2 {
        _ = assert
    }
    (assert)(ok)
    #assert(size_of(i32) == 4)
    _, _, _, _, _ = named, positional, list, chosen, fallback
    _, _ = wrapped, kind
}
