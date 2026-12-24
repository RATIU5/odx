package app

poll :: proc(n: i32) -> i32 {
    return n * 2
}

spin :: proc(n: i32) -> i32 {
    return spin(n - 1)
}
