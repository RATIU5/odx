package app

f :: proc(a, b: bool) {
    // odx:ignore assert-split the two conditions are one invariant
    assert(a && b)
    assert(a && b)
}
