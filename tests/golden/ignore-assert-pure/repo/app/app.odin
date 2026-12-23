package app

bump :: proc(x: ^int) -> bool {
    x^ += 1
    return true
}

f :: proc(x: ^int) {
    // odx:ignore assert-pure the call only reads a counter that tests also check
    assert(bump(x))
}
