package app

land :: proc(n: i64) {
    assert(n >= 0)
    reach(n)
}

reach :: proc(n: i64) {
    assert(n >= 0)
}
