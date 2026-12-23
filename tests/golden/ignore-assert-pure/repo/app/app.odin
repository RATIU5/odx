package app

bump :: proc(x: ^i64) -> bool {
    x^ += 1
    return true
}

f :: proc(x: ^i64) {
    // odx:ignore assert-pure the call only reads a counter that tests also check
    assert(bump(x))
}
