package app

add :: proc(a: int, b: int) -> int {
    return a + b
}

plain_forward :: proc(a: int, b: int) {
    add(a, b)
}
