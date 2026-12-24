package app

enter :: proc(n: i64) -> i64 {
    return step(n) + 1
}

@(private = "file")
step :: proc(n: i64) -> i64 {
    return n + 1
}
