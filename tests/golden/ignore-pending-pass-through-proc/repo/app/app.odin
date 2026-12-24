package app

add :: proc(a: i64, b: i64) -> i64 {
    return a + b
}

plain_forward :: proc(a: i64, b: i64) {
    add(a, b)
}
