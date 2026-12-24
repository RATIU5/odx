package other

Unit :: distinct i32

ping :: proc(node: i32, loud: bool = false) {
    assert(node >= 0)
    assert(!loud)
}

shout :: proc(node: i32) {
    ping(node)
}
